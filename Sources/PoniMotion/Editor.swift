import AppKit
import MotionCore

/// The open project plus everything about how it's being edited. All changes to `doc` go through `edit`.
@Observable final class Editor {
    private(set) var doc = Project()
    var time = 0.0
    var playing = false
    var selection: UUID? { didSet { if !keepExtras { extraSelection = [] }; if selection != oldValue { selectedPoint = nil } } } // canvas/timeline picks drop ⌘-click extras
    var selectedPoint: Int? // path point being edited on the canvas
    var keepExtras = false // set by the layer list while it updates both
    var fileURL: URL?
    var showingHome = true
    var penMode = false { didSet { if !penMode { penPoints = [] } } }
    var showingWebImages = false
    var showingIcons = false
    var showingStickers = false
    var showingRecorder = false
    var penPoints: [PathPoint] = [] // canvas space, while drawing a path

    /// Ends the pen: ≥2 points become a path layer (closed when the last click hit the first point).
    func finishPen(closed: Bool = false) {
        if penPoints.count >= 2 {
            let l = Project.pathLayer(penPoints, closed: closed, in: doc)
            edit { $0.layers.append(l) }
            selection = l.id
        }
        penMode = false
    }
    var autosaveURL: URL? // where an untitled project is autosaved
    var mediaRoot = MediaStore.newRoot() // where this project's video/audio files live
    private var history = History<Project>()
    private var saved = Project()

    private var recovered = false
    var isDirty: Bool { recovered || doc != saved }
    func markSaved(url: URL) { saved = doc; fileURL = url; recovered = false; mediaRoot = mediaFolder(of: url) }

    /// A crash-recovered autosave: unsaved by definition, and it keeps autosaving to the same file.
    func markRecovered(from url: URL) { recovered = true; autosaveURL = url; mediaRoot = mediaFolder(of: url) }

    /// One drag (canvas, slider, timeline) = one undo step.
    func beginGesture() { if gestureDepth == 0 { history.beginGroup() }; gestureDepth += 1 }
    func endGesture() { gestureDepth = max(gestureDepth - 1, 0); if gestureDepth == 0 { history.endGroup() } }
    private var gestureDepth = 0 // nested groups (delete parent → re-parent children) stay one step

    var selectedIndex: Int? { doc.layers.firstIndex { $0.id == selection } }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func edit(_ coalesce: String? = nil, _ change: (inout Project) -> Void) {
        let before = doc
        change(&doc)
        if doc != before { history.record(before, coalesce: coalesce) }
    }

    /// Replaces the whole project (new / open); not undoable.
    func load(_ p: Project, url: URL?) {
        doc = p; saved = p; fileURL = url; history = History(); time = 0; playing = false
        recovered = false; autosaveURL = nil
        mediaRoot = url.map(mediaFolder(of:)) ?? MediaStore.newRoot()
        selection = p.layers.last?.id
    }

    func undo() { if let p = history.undo(doc) { doc = p; fixSelection() } }
    func redo() { if let p = history.redo(doc) { doc = p; fixSelection() } }

    func add(_ kind: LayerKind, imageData: Data? = nil) {
        var l = Project.newLayer(kind, in: doc)
        if let imageData, let rep = NSBitmapImageRep(data: imageData) {
            let fit = min(600 / Double(max(rep.pixelsWide, rep.pixelsHigh)), 1)
            l.imageData = imageData
            l.width = Double(rep.pixelsWide) * fit; l.height = Double(rep.pixelsHigh) * fit
        }
        if kind == .three { l.code = WebFrames.sample; l.width = 800; l.height = 800 }
        if kind == .html { l.code = WebFrames.htmlSample; l.width = 900; l.height = 620 }
        edit { $0.layers.append(l) }
        selection = l.id
    }

    func addIcon(_ name: String) {
        var l = Project.newLayer(.image, in: doc)
        l.name = tr("Ikon") + ": " + name
        l.symbol = name; l.width = 300; l.height = 300
        l.color = RGBA(0.92, 0.81, 0.58)
        edit { $0.layers.append(l) }
        selection = l.id
    }

    /// A character or object from the sticker library, as an image layer.
    func addSticker(_ png: Data, name: String) {
        var l = Project.newLayer(.image, in: doc)
        l.name = name; l.imageData = png; l.width = 400; l.height = 400
        edit { $0.layers.append(l) }
        selection = l.id
    }

    /// Replaces an image layer's picture with its cut-out foreground, keeping the layer's height.
    func cutOut(_ id: UUID, _ data: Data) {
        guard let png = Cutout.removeBackground(data), let rep = NSBitmapImageRep(data: png) else { NSSound.beep(); return }
        edit { d in
            guard let i = d.layers.firstIndex(where: { $0.id == id }) else { return }
            d.layers[i].imageData = png
            d.layers[i].width = d.layers[i].height * Double(rep.pixelsWide) / Double(max(rep.pixelsHigh, 1))
        }
    }

    /// Extra layers picked with ⌘-click in the layer list (for grouping and deleting several).
    var extraSelection: Set<UUID> = []
    var selectedIDs: Set<UUID> { extraSelection.union(selection.map { [$0] } ?? []) }

    /// Duplicates the selected layer; a group comes with copies of all its members.
    /// A video/audio layer for imported media: fitted inside the canvas, clamped to the project's length.
    /// CapCut-style: a video goes after the last video clip and the project grows to fit it. Music starts at 0;
    /// it only sets the length of an empty project (otherwise a long song is cut at the project's end).
    /// `at` places it at that time instead (a voice recording at the playhead), growing the project to fit.
    func addMedia(_ m: MediaInfo, name: String? = nil, at: Double? = nil) {
        var l = Project.newLayer(m.isVideo ? .video : .audio, in: doc)
        l.name = name ?? (m.isVideo ? tr("Video") : tr("Audio")) + " \(doc.layers.count + 1)"
        l.media = m.name; l.mediaDuration = m.duration; l.hasAudio = m.hasAudio
        let videos = doc.layers.filter { $0.kind == .video }
        let start = at ?? (m.isVideo ? videos.map(\.outPoint).max() ?? 0 : 0)
        let length = max(m.duration, 1 / doc.fps)
        if m.isVideo || doc.layers.isEmpty || at != nil { edit { $0.duration = min(max($0.duration, start + length), 3600) } }
        l.inPoint = doc.snap(start)
        l.outPoint = min(doc.duration, max(doc.snap(start + length), l.inPoint + 1 / doc.fps))
        if m.isVideo, m.size.width > 0, m.size.height > 0 {
            let k = min(doc.width / m.size.width, doc.height / m.size.height)
            l.width = m.size.width * k; l.height = m.size.height * k
        } else { l.width = 1; l.height = 1 }
        edit { $0.layers.append(l) }
        selection = l.id
    }

    /// CapCut-style speed: the clip keeps showing the same part of the media, so it gets shorter or longer.
    func setSpeed(_ v: Double, layer id: UUID) {
        edit("\(id)speed") { d in
            guard let i = d.layers.firstIndex(where: { $0.id == id }) else { return }
            var l = d.layers[i]
            let old = l.speed, s = min(max(v, 0.1), 10)
            l.speed = s
            let length = (l.outPoint - l.inPoint) * old / s
            l.outPoint = max(min(l.inPoint + length, l.maxOutPoint, d.duration), l.inPoint + 1 / d.fps)
            d.layers[i] = l
        }
    }

    /// Puts the selected video's sound on its own audio layer and mutes the video.
    func extractAudio() {
        guard let i = selectedIndex, doc.layers[i].kind == .video, doc.layers[i].hasAudio else { return }
        let v = doc.layers[i]
        var a = Project.newLayer(.audio, in: doc)
        a.name = v.name + " " + tr("audio")
        a.media = v.media; a.mediaDuration = v.mediaDuration; a.hasAudio = true
        a.sourceIn = v.sourceIn; a.speed = v.speed; a.reversed = v.reversed
        a.inPoint = v.inPoint; a.outPoint = v.outPoint; a.width = 1; a.height = 1
        if let vol = v.tracks[.volume] { a.tracks[.volume] = vol }
        edit { d in d.layers[i].muted = true; d.layers.append(a) }
    }

    /// CapCut "freeze": the current video frame holds for 2 s; the rest of the clip moves later.
    @MainActor func freezeFrame(hold: Double = 2) {
        guard let i = selectedIndex, doc.layers[i].kind == .video, let name = doc.layers[i].media else { return }
        let t = doc.snap(time), v = doc.layers[i]
        guard let (first, second) = v.split(at: t),
              let cg = VideoFrames.frame(mediaRoot.appendingPathComponent(name), at: v.sourceTime(at: t), exact: true),
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return }
        var still = first
        still.id = UUID(); still.kind = .image; still.imageData = png; still.media = nil
        still.name = v.name + " " + tr("beku"); still.inPoint = t; still.outPoint = t + hold; still.transitionIn = nil; still.transitionOut = nil
        var rest = second
        rest.shift(by: hold)
        var head = first
        head.transitionOut = nil
        edit { d in
            d.duration = min(max(d.duration, rest.outPoint), 60)
            d.layers[i] = head
            d.layers.insert(contentsOf: [still, rest], at: i + 1)
        }
        selection = still.id
    }

    func rippleDeleteSelected() {
        guard let id = selection else { return }
        edit { $0.rippleDelete(id) }
        selection = doc.layers.last?.id
    }

    /// Puts layer `id` where `target` is in the stack (same group only; other drops are ignored).
    func reorder(_ id: UUID, to target: UUID) {
        guard id != target, let moving = doc.layers.first(where: { $0.id == id }),
              let t = doc.layers.first(where: { $0.id == target }), t.group == moving.group else { return }
        var order = doc.layers.filter { $0.group == moving.group }.map(\.id) // bottom first
        let new = order.firstIndex(of: target)!
        order.remove(at: order.firstIndex(of: id)!)
        order.insert(id, at: new)
        edit { d in // rewrite the siblings' slots in the flat array, keeping other layers where they are
            let byID = Dictionary(uniqueKeysWithValues: d.layers.map { ($0.id, $0) })
            let slots = d.layers.indices.filter { order.contains(d.layers[$0].id) }
            for (slot, id) in zip(slots, order) { d.layers[slot] = byID[id]! }
        }
    }

    /// Moves the selected layer up (+) or down (−) among its siblings; a big step goes all the way to the front/back.
    func moveSelected(by step: Int) {
        guard let i = selectedIndex else { return }
        let l = doc.layers[i], order = doc.layers.filter { $0.group == l.group }.map(\.id)
        let at = order.firstIndex(of: l.id)!, to = min(max(at + step, 0), order.count - 1)
        if to != at { reorder(l.id, to: order[to]) }
    }

    func addEffect(_ k: EffectKind) {
        guard let i = selectedIndex else { return }
        edit { $0.layers[i].effects.append(Effect.showcase(k)) }
    }

    func applyFilter(_ f: FilterPreset) {
        guard let i = selectedIndex else { return }
        edit { $0.layers[i].effects += f.effects }
    }

    func duplicateSelected() {
        guard let i = selectedIndex else { return }
        let src = doc.layers[i]
        var copies = Self.cloned([src] + (src.kind == .group ? doc.descendants(of: src.id) : []))
        copies[0].name += " " + tr("salinan")
        let top = copies[0]
        edit { d in d.layers.insert(top, at: i + 1); d.layers.append(contentsOf: copies.dropFirst()) }
        selection = top.id; extraSelection = []
    }

    /// Fresh ids for a set of layers, with group/parent links inside the set moved to the copies.
    private static func cloned(_ family: [Layer]) -> [Layer] {
        let ids = Dictionary(uniqueKeysWithValues: family.map { ($0.id, UUID()) })
        return family.map { l in
            var c = l
            c.id = ids[l.id]!
            if let g = l.group, let ng = ids[g] { c.group = ng }
            if let p = l.parent, let np = ids[p] { c.parent = np }
            return c
        }
    }

    // MARK: Clipboard (Figma-style edit menu)

    /// Copied layers (groups with their members), in stacking order.
    /// shortcut: in-memory only, so layers don't travel to another app or survive a restart; use NSPasteboard if that's needed.
    private(set) var layerClipboard: [Layer] = []
    private var styleClipboard: Layer?

    func copySelected() {
        var ids = selectedIDs
        for id in selectedIDs { ids.formUnion(doc.descendants(of: id).map(\.id)) }
        let family = doc.layers.filter { ids.contains($0.id) }
        if !family.isEmpty { layerClipboard = family }
    }

    func cutSelected() { copySelected(); deleteSelected() }

    /// Pastes above the selection (or on top), in place. Links to layers that aren't in this project are dropped.
    func paste() {
        guard !layerClipboard.isEmpty else { return }
        var copies = Self.cloned(layerClipboard)
        let known = Set(doc.layers.map(\.id)).union(copies.map(\.id))
        for i in copies.indices {
            if let g = copies[i].group, !known.contains(g) { copies[i].group = nil }
            if let p = copies[i].parent, !known.contains(p) { copies[i].parent = nil }
        }
        let at = selectedIndex.map { $0 + 1 } ?? doc.layers.count
        edit { d in d.layers.insert(contentsOf: copies, at: min(at, d.layers.count)) }
        let tops = copies.filter { c in !copies.contains { $0.id == c.group } }.map(\.id)
        selection = tops.last; extraSelection = Set(tops.dropLast()) // after `selection`, whose didSet clears extras
    }

    /// Selects every top-level layer, or (inverse) every top-level layer that isn't selected.
    func selectAll(inverse: Bool = false) {
        let picked = selectedIDs
        let ids = doc.layers.filter { $0.group == nil && (!inverse || !picked.contains($0.id)) }.map(\.id)
        selection = ids.last; extraSelection = Set(ids.dropLast()) // after `selection`, whose didSet clears extras
    }

    /// Copies the look (fill, stroke, depth, effects, blend, font, text box) of the selected layer.
    func copyStyle() { styleClipboard = selectedIndex.map { doc.layers[$0] } }
    var hasStyle: Bool { styleClipboard != nil }

    func pasteStyle() {
        guard let src = styleClipboard else { return }
        let ids = selectedIDs
        edit { d in
            for i in d.layers.indices where ids.contains(d.layers[i].id) {
                d.layers[i].color = src.color; d.layers[i].fill = src.fill; d.layers[i].stroke = src.stroke; d.layers[i].depth = src.depth
                d.layers[i].effects = src.effects; d.layers[i].blend = src.blend; d.layers[i].textBox = src.textBox
                if d.layers[i].kind == .text && src.kind == .text {
                    d.layers[i].fontName = src.fontName; d.layers[i].fontSize = src.fontSize; d.layers[i].tracking = src.tracking
                }
            }
        }
    }

    enum Align: String, CaseIterable { case left, centerX, right, top, centerY, bottom }

    /// Figma's align: one layer lines up with the canvas, several with the box around them. One undo step.
    func align(_ a: Align) {
        let t = time, ids = doc.layers.filter { selectedIDs.contains($0.id) }.map(\.id)
        let boxes = ids.compactMap { id in doc.worldBounds(of: id, at: t).map { (id, $0) } }
        guard !boxes.isEmpty else { return }
        let ref = boxes.count == 1 ? CGRect(x: 0, y: 0, width: doc.width, height: doc.height) : boxes.map(\.1).reduce(boxes[0].1) { $0.union($1) }
        beginGesture()
        for (id, b) in boxes {
            let d: CGSize = switch a {
            case .left: CGSize(width: ref.minX - b.minX, height: 0)
            case .centerX: CGSize(width: ref.midX - b.midX, height: 0)
            case .right: CGSize(width: ref.maxX - b.maxX, height: 0)
            case .top: CGSize(width: 0, height: ref.minY - b.minY)
            case .centerY: CGSize(width: 0, height: ref.midY - b.midY)
            case .bottom: CGSize(width: 0, height: ref.maxY - b.maxY)
            }
            guard let l = doc.layers.first(where: { $0.id == id }) else { continue }
            let local = localDelta(id, d) // parent space, like a canvas drag
            setValue(.x, l.v(.x, t) + local.width, layer: id)
            setValue(.y, l.v(.y, t) + local.height, layer: id)
        }
        endGesture()
    }

    /// Flips or toggles a switch on every selected layer as one undo step (all on if any is off, like Figma).
    func setOnSelected(_ kp: WritableKeyPath<Layer, Bool>) {
        let ids = selectedIDs
        let on = doc.layers.contains { ids.contains($0.id) && !$0[keyPath: kp] }
        edit { d in for i in d.layers.indices where ids.contains(d.layers[i].id) { d.layers[i][keyPath: kp] = on } }
    }

    // MARK: Transitions on cuts (CapCut-style)

    /// Cuts between back-to-back clips (top-level video and image layers): for each incoming clip, the one ending at its start,
    /// plus the transition on that cut. A clip already crossfading ends up to 2 s past the cut, so it still counts.
    func junctions() -> [UUID: (from: UUID, kind: TransitionKind?)] {
        let clips = doc.layers.filter { ($0.kind == .video || $0.kind == .image) && $0.group == nil }
        let frame = 1 / doc.fps
        var out: [UUID: (from: UUID, kind: TransitionKind?)] = [:]
        for b in clips {
            let near = clips.filter { $0.id != b.id && $0.inPoint < b.inPoint - frame / 2 && $0.outPoint >= b.inPoint - frame / 2 && $0.outPoint <= b.inPoint + 2 + frame }
            guard let a = near.min(by: { abs($0.outPoint - b.inPoint) < abs($1.outPoint - b.inPoint) }) else { continue }
            let applied = b.transitionIn != nil || a.transitionOut != nil
            guard abs(a.outPoint - b.inPoint) < frame || applied else { continue } // an overlap nobody made a transition for isn't a cut
            out[b.id] = (a.id, b.transitionIn?.kind ?? a.transitionOut?.kind)
        }
        return out
    }

    /// Puts a transition on the cut from `from` to `to` (nil removes it). The outgoing clip plays on for `seconds` under or over
    /// the incoming one, so it's a real crossfade and nothing later moves. Media without footage to spare: half out, half in.
    func setTransition(_ kind: TransitionKind?, from aID: UUID, to bID: UUID, seconds: Double = 0.5) {
        edit { d in
            guard let ia = d.layers.firstIndex(where: { $0.id == aID }), let ib = d.layers.firstIndex(where: { $0.id == bID }) else { return }
            let cut = d.layers[ib].inPoint
            d.layers[ia].outPoint = min(d.layers[ia].outPoint, cut) // undo an earlier crossfade first
            d.layers[ia].transitionOut = nil; d.layers[ib].transitionIn = nil
            guard let kind else { return }
            let a = d.layers[ia]
            let spare = (a.media != nil ? a.maxOutPoint : .infinity) - cut
            if spare >= seconds - 1e-6 {
                d.layers[ia].outPoint = cut + seconds
                // the clip drawn on top does the transition over the other one
                if ib > ia { d.layers[ib].transitionIn = Transition(kind: kind, duration: seconds) }
                else { d.layers[ia].transitionOut = Transition(kind: kind, duration: seconds) }
            } else {
                d.layers[ia].transitionOut = Transition(kind: kind, duration: seconds / 2)
                d.layers[ib].transitionIn = Transition(kind: kind, duration: seconds / 2)
            }
        }
    }

    /// Deletes every selected layer (groups with their members). Layers parented to a deleted one stay put.
    func deleteSelected() {
        guard let i = selectedIndex else { return }
        var gone = Set<UUID>()
        for id in selectedIDs { gone.insert(id); gone.formUnion(doc.descendants(of: id).map(\.id)) }
        beginGesture()
        for child in doc.layers where !gone.contains(child.id) {
            if let p = child.parent, gone.contains(p) { setParent(child.id, to: doc.layers.first { $0.id == p }?.parent) }
        }
        edit { d in d.layers.removeAll { gone.contains($0.id) } }
        endGesture()
        extraSelection = []
        selection = doc.layers.isEmpty ? nil : doc.layers[min(max(i - 1, 0), doc.layers.count - 1)].id
    }

    /// Puts the selected layers (same container as the primary one) into a new group, keeping their look.
    func groupSelected() {
        guard let i = selectedIndex else { return }
        let container = doc.layers[i].group
        let ids = doc.layers.filter { selectedIDs.contains($0.id) && $0.group == container }.map(\.id)
        var g = Project.newLayer(.group, in: doc)
        g.group = container
        // pivot at the members' centre (anchor and position move together, so the transform stays identity)
        if let box = ids.compactMap({ doc.worldBounds(of: $0, at: doc.snap(time)) }).reduce(nil as CGRect?, { $0?.union($1) ?? $1 }) {
            let inv = (container.map { doc.transform(of: $0, at: doc.snap(time)) } ?? .identity).inverted()
            let c = CGPoint(x: box.midX, y: box.midY).applying(inv)
            g.tracks[.anchorX] = Track(c.x / g.width); g.tracks[.anchorY] = Track(c.y / g.height)
            g.tracks[.x] = Track(c.x); g.tracks[.y] = Track(c.y)
        }
        let top = doc.layers.lastIndex { ids.contains($0.id) }!
        beginGesture()
        edit { $0.layers.insert(g, at: top + 1) }
        for id in ids { rebase(id, parent: doc.layers.first { $0.id == id }?.parent, group: g.id) }
        endGesture()
        selection = g.id; extraSelection = []
    }

    /// Dissolves the selected group: members move up to its container, at its place in the stack.
    func ungroupSelected() {
        guard let i = selectedIndex, doc.layers[i].kind == .group else { return }
        let g = doc.layers[i]
        let members = doc.members(of: g.id).map(\.id)
        beginGesture()
        for child in doc.layers where child.parent == g.id { setParent(child.id, to: g.parent) } // parented to the group: stay put
        for id in members { rebase(id, parent: doc.layers.first { $0.id == id }?.parent, group: g.group) }
        edit { d in
            let moving = d.layers.filter { members.contains($0.id) }
            d.layers.removeAll { members.contains($0.id) }
            let at = d.layers.firstIndex { $0.id == g.id }!
            d.layers.replaceSubrange(at...at, with: moving)
        }
        endGesture()
        selection = members.last; extraSelection = Set(members.dropLast())
    }

    /// Auto-keys at the current frame once the curve is animated.
    func setValue(_ ch: Channel, _ v: Double, layer: UUID) {
        let t = doc.snap(time)
        edit("\(layer)") { d in // per layer, not per prop: a canvas drag alternates x and y
            guard let i = d.layers.firstIndex(where: { $0.id == layer }) else { return }
            d.layers[i].updateTrack(ch) { $0.set(v, at: t) }
        }
    }

    func setValue(_ p: Prop, _ v: Double, layer: UUID) { setValue(.prop(p), v, layer: layer) }

    /// Layers `id` may be parented to: not itself and not anything parented (directly or not) under it.
    func parentChoices(for id: UUID) -> [Layer] {
        func descends(_ l: Layer) -> Bool {
            var seen = Set<UUID>(), cur: Layer? = l
            while let c = cur, seen.insert(c.id).inserted {
                if c.id == id { return true }
                cur = c.parent.flatMap { p in doc.layers.first { $0.id == p } }
            }
            return false
        }
        return doc.layers.filter { !descends($0) }
    }

    /// Changes a layer's parent without moving it on screen. Every keyframe of position, rotation and
    /// scale is converted, so an animated layer keeps its path.
    func setParent(_ id: UUID, to parent: UUID?) {
        rebase(id, parent: parent, group: doc.layers.first { $0.id == id }?.group)
    }

    /// Moves a layer to a new parent and/or group (its transform chain is `parent ?? group`), converting
    /// its position/rotation/scale keys so it stays where it is on screen.
    func rebase(_ id: UUID, parent: UUID?, group: UUID?) {
        guard let i = selectedIndexOf(id) else { return }
        let old = doc
        var l = old.layers[i]
        let newChain = parent ?? group, oldChain = l.parent ?? l.group
        let s = l.naturalSize
        func chain(_ p: UUID?, _ t: Double) -> CGAffineTransform { p.map { old.transform(of: $0, at: t) } ?? .identity }
        func rot(_ m: CGAffineTransform) -> Double { atan2(m.b, m.a) * 180 / .pi }
        func scale(_ m: CGAffineTransform) -> Double { max(sqrt(m.a * m.a + m.b * m.b), 1e-9) }
        func anchorIn(_ t: Double) -> CGAffineTransform { // where the anchor lands, in the new parent's space
            CGAffineTransform(translationX: l.v(.anchorX, t) * s.width, y: l.v(.anchorY, t) * s.height)
                .concatenating(old.transform(of: id, at: t)).concatenating(chain(newChain, t).inverted())
        }
        let now = doc.snap(time)

        // position: x and y convert together, so both get keys wherever either has one
        let posTimes = Set((l.tracks[.x]?.keys.keys.map { $0 } ?? []) + (l.tracks[.y]?.keys.keys.map { $0 } ?? [])).sorted()
        if posTimes.isEmpty {
            let m = anchorIn(now)
            l.tracks[.x]!.base = m.tx; l.tracks[.y]!.base = m.ty
        } else {
            var nx = l.tracks[.x]!, ny = l.tracks[.y]!
            for t in posTimes {
                let m = anchorIn(t), easing = nx.keys[t]?.easing ?? ny.keys[t]?.easing ?? .easeInOut
                nx.keys[t] = Key(value: m.tx, easing: nx.keys[t]?.easing ?? easing, bezier: nx.keys[t]?.bezier)
                ny.keys[t] = Key(value: m.ty, easing: ny.keys[t]?.easing ?? easing, bezier: ny.keys[t]?.bezier)
            }
            l.tracks[.x] = nx; l.tracks[.y] = ny
        }
        // rotation and scale: shift by the change in the parent chain (keeps 0→360 spins intact)
        func convert(_ p: Prop, _ f: (Double, Double) -> Double) {
            guard var tr = l.tracks[p] else { return }
            if tr.keys.isEmpty { tr.base = f(tr.base, now) } else { for t in tr.keys.keys { tr.keys[t]!.value = f(tr.keys[t]!.value, t) } }
            l.tracks[p] = tr
        }
        convert(.rotation) { v, t in
            var d = rot(chain(oldChain, t)) - rot(chain(newChain, t))
            d -= 360 * (d / 360).rounded()
            return v + d
        }
        convert(.scale) { v, t in v * scale(chain(oldChain, t)) / scale(chain(newChain, t)) }
        l.parent = parent; l.group = group
        edit { $0.layers[i] = l }
    }

    /// A screen-space drag distance expressed in the layer's parent space (rotation and scale only).
    func localDelta(_ id: UUID, _ d: CGSize) -> CGSize {
        guard let p = doc.layers.first(where: { $0.id == id })?.parent, doc.layers.contains(where: { $0.id == p }) else { return d }
        var m = doc.transform(of: p, at: time).inverted()
        m.tx = 0; m.ty = 0
        let v = CGPoint(x: d.width, y: d.height).applying(m)
        return CGSize(width: v.x, height: v.y)
    }

    // MARK: Bezier editing

    /// Changes the selected path's points (one undo step per drag via coalesce/gesture), keeping it in place.
    func editPoints(_ coalesce: String? = nil, normalize: Bool = true, _ f: (inout [PathPoint]) -> Void) {
        guard let i = selectedIndex, doc.layers[i].kind == .path else { return }
        edit(coalesce) { d in f(&d.layers[i].points); if normalize { d.layers[i].normalizePath() } }
    }

    func deleteSelectedPoint() {
        guard let i = selectedIndex, let p = selectedPoint, doc.layers[i].points.count > 2, p < doc.layers[i].points.count else { return }
        editPoints { $0.remove(at: p) }
        selectedPoint = nil
    }

    /// Splits the segment after the selected point (or the last one) in half, keeping the curve's shape.
    func insertPointAfterSelected() {
        guard let i = selectedIndex, doc.layers[i].kind == .path, !doc.layers[i].points.isEmpty else { return }
        let l = doc.layers[i], pts = l.points, a = selectedPoint ?? pts.count - 1
        guard l.closed || a < pts.count - 1 else { return } // an open path has no segment after its last point
        let b = (a + 1) % pts.count
        // de Casteljau at t = ½: p0…p3 are the segment's points and handles
        func mid(_ u: CGPoint, _ v: CGPoint) -> CGPoint { CGPoint(x: (u.x + v.x) / 2, y: (u.y + v.y) / 2) }
        let p0 = CGPoint(x: pts[a].x, y: pts[a].y), p1 = CGPoint(x: pts[a].x + pts[a].outX, y: pts[a].y + pts[a].outY)
        let p2 = CGPoint(x: pts[b].x + pts[b].inX, y: pts[b].y + pts[b].inY), p3 = CGPoint(x: pts[b].x, y: pts[b].y)
        let q0 = mid(p0, p1), q1 = mid(p1, p2), q2 = mid(p2, p3), r0 = mid(q0, q1), r1 = mid(q1, q2), m = mid(r0, r1)
        editPoints { ps in
            ps[a].outX = q0.x - p0.x; ps[a].outY = q0.y - p0.y
            ps[b].inX = q2.x - p3.x; ps[b].inY = q2.y - p3.y
            var n = PathPoint(x: m.x, y: m.y)
            n.inX = r0.x - m.x; n.inY = r0.y - m.y; n.outX = r1.x - m.x; n.outY = r1.y - m.y
            ps.insert(n, at: a + 1)
        }
        selectedPoint = a + 1
    }

    /// Smooth ↔ corner: a corner gets handles along its neighbours' direction, a smooth point loses them.
    func toggleSmooth(_ p: Int) {
        guard let i = selectedIndex, doc.layers[i].kind == .path, p < doc.layers[i].points.count else { return }
        let pts = doc.layers[i].points, n = pts.count
        editPoints { ps in
            if ps[p].inX != 0 || ps[p].inY != 0 || ps[p].outX != 0 || ps[p].outY != 0 {
                ps[p].inX = 0; ps[p].inY = 0; ps[p].outX = 0; ps[p].outY = 0
            } else {
                let prev = pts[(p - 1 + n) % n], next = pts[(p + 1) % n]
                let dx = (next.x - prev.x) / 4, dy = (next.y - prev.y) / 4
                ps[p].outX = dx; ps[p].outY = dy; ps[p].inX = -dx; ps[p].inY = -dy
            }
        }
    }

    func convertSelectedToPath() {
        guard let i = selectedIndex, doc.layers[i].pathPoints() != nil else { return }
        edit { $0.layers[i].convertToPath() }
    }

    /// Moves a layer's pivot (0…1 of its box) while it stays where it is on screen.
    func setAnchor(_ x: Double, _ y: Double, layer id: UUID) {
        guard let i = selectedIndexOf(id) else { return }
        let t = time
        edit("anchor") { $0.layers[i].setAnchor(x: x, y: y, at: t) }
    }

    func step(frames n: Int) {
        // while playing a frame is too small to notice: jump 1 s (⇧ 5 s) and keep playing
        if playing { time = max(time + Double(n.signum()) * (abs(n) >= 10 ? 5 : 1), 0); return }
        time = doc.snap(doc.snap(time) + Double(n) / doc.fps)
    }

    /// Adds a marker at the playhead, or removes the one already there.
    func toggleMarker() {
        let t = doc.snap(time)
        edit { d in if let i = d.markers.firstIndex(of: t) { d.markers.remove(at: i) } else { d.markers.append(t); d.markers.sort() } }
    }

    func shiftLayer(_ id: UUID, by dt: Double) {
        guard dt != 0 else { return }
        edit("\(id)shift") { d in if let i = d.layers.firstIndex(where: { $0.id == id }) { d.layers[i].shift(by: dt) } }
    }

    func applyPreset(_ p: AnimPreset, out: Bool, layer id: UUID) {
        let size = CGSize(width: doc.width, height: doc.height)
        edit { d in if let i = d.layers.firstIndex(where: { $0.id == id }) { d.layers[i].apply(p, out: out, canvas: size) } }
    }

    /// Cuts the selected layer at the playhead; the second half becomes selected.
    func splitSelected() {
        guard let i = selectedIndex, let (a, b) = doc.layers[i].split(at: doc.snap(time)) else { return }
        edit { d in d.layers[i] = a; d.layers.insert(b, at: i + 1) }
        selection = b.id
    }

    /// Keyframes of the selected layer at the playhead, for pasting at another time or layer.
    private(set) var keyClipboard: [Channel: Key] = [:]

    func copyKeys() {
        guard let i = selectedIndex else { return }
        let l = doc.layers[i], t = doc.snap(time)
        let chans = Prop.allCases.map(Channel.prop) + l.effects.flatMap { e in e.kind.params.map { Channel.effect(e.id, $0.id) } }
        keyClipboard = Dictionary(uniqueKeysWithValues: chans.compactMap { c in l.track(c)?.keys[t].map { (c, $0) } })
    }

    func pasteKeys() {
        guard let i = selectedIndex, !keyClipboard.isEmpty else { return }
        let t = doc.snap(time), clip = keyClipboard
        edit { d in for (c, k) in clip { d.layers[i].updateTrack(c) { $0.keys[t] = k } } }
    }

    // MARK: Work area

    /// Sets the work area's start (or end) at the playhead; the other end stays, or defaults to the project's edge.
    func setWorkArea(start: Bool) {
        let t = doc.snap(time), cur = doc.playRange, fps = doc.fps
        let r = start ? min(t, cur.upperBound - 1 / fps)...cur.upperBound : cur.lowerBound...max(t, cur.lowerBound + 1 / fps)
        edit { $0.workArea = r }
    }

    func clearWorkArea() { edit { $0.workArea = nil } }

    // MARK: Keyframe selection (timeline property rows)

    struct KeyRef: Hashable { var layer: UUID; var channel: Channel; var time: Double }
    var selectedKeys: Set<KeyRef> = []

    /// Stopwatch off, like After Effects: removes every key of one property (all of the layer's when `channel` is nil),
    /// each property keeping its value at the playhead.
    func clearKeys(_ channel: Channel?, layer id: UUID) {
        let t = time
        edit { d in
            guard let i = d.layers.firstIndex(where: { $0.id == id }) else { return }
            func freeze(_ tr: inout Track) { if !tr.keys.isEmpty { tr.base = tr.value(at: t); tr.keys = [:] } }
            if let channel { d.layers[i].updateTrack(channel, freeze) } else { d.layers[i].forEachTrack(freeze) }
        }
        selectedKeys = selectedKeys.filter { $0.layer != id || (channel != nil && $0.channel != channel) }
    }

    /// Deletes the keys of every property at one time (the ◆ on a clip row).
    func deleteKeys(at kt: Double, layer id: UUID) {
        edit { d in
            guard let i = d.layers.firstIndex(where: { $0.id == id }) else { return }
            d.layers[i].forEachTrack { if $0.keys[kt] != nil { $0.toggleKey(at: kt) } }
        }
        selectedKeys = selectedKeys.filter { $0.layer != id || $0.time != kt }
    }

    func deleteSelectedKeys() {
        let refs = selectedKeys
        edit { d in
            for r in refs { if let i = d.layers.firstIndex(where: { $0.id == r.layer }) { d.layers[i].updateTrack(r.channel) { if $0.keys[r.time] != nil { $0.toggleKey(at: r.time) } } } }
        }
        selectedKeys = []
    }

    /// Moves every selected key by dt; refuses (false) if one would leave the project or land on an unselected key.
    @discardableResult func moveSelectedKeys(by dt: Double) -> Bool {
        let refs = selectedKeys.filter { r in doc.layers.first { $0.id == r.layer }?.track(r.channel)?.keys[r.time] != nil } // undo may have removed some
        guard dt != 0, !refs.isEmpty else { return false }
        let moved = Dictionary(uniqueKeysWithValues: refs.map { ($0, KeyRef(layer: $0.layer, channel: $0.channel, time: doc.snap($0.time + dt))) })
        for (r, m) in moved {
            guard (0...doc.duration).contains(m.time), let l = doc.layers.first(where: { $0.id == r.layer }) else { return false }
            if l.track(r.channel)?.keys[m.time] != nil && !refs.contains(m) { return false }
        }
        edit("movekeys") { d in
            for i in d.layers.indices {
                let mine = refs.filter { $0.layer == d.layers[i].id }
                var taken: [KeyRef: Key] = [:]
                for r in mine { d.layers[i].updateTrack(r.channel) { taken[r] = $0.keys.removeValue(forKey: r.time) } }
                for (r, k) in taken { d.layers[i].updateTrack(r.channel) { $0.keys[moved[r]!.time] = k } }
            }
        }
        selectedKeys = Set(moved.values)
        return true
    }

    func setEasingOfSelectedKeys(_ e: Easing) {
        let refs = selectedKeys
        edit { d in
            for r in refs { if let i = d.layers.firstIndex(where: { $0.id == r.layer }) { d.layers[i].updateTrack(r.channel) { $0.setEasing(e, at: r.time); $0.keys[r.time]?.bezier = nil } } }
        }
    }

    /// Flips a per-layer switch (eye, lock, solo, mute) as one undo step.
    func toggle(_ kp: WritableKeyPath<Layer, Bool>, layer id: UUID) {
        edit { d in if let i = d.layers.firstIndex(where: { $0.id == id }) { d.layers[i][keyPath: kp].toggle() } }
    }

    private func selectedIndexOf(_ id: UUID) -> Int? { doc.layers.firstIndex { $0.id == id } }

    private func fixSelection() { if selectedIndex == nil { selection = doc.layers.last?.id } }
}

/// Bare-key editor shortcuts (Space, ←/→, ⇧←/⇧→, Home/End, M, ⌫). Skipped while a text field has focus,
/// so typing a name or text content never plays the video or deletes a layer.
@MainActor enum KeyMonitor {
    private static var token: Any?

    static func install(_ e: Editor) {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
            // only in the editor window itself: not in alerts, sheets, panels or text fields
            guard NSApp.modalWindow == nil, let w = NSApp.keyWindow, w.sheetParent == nil, !(w is NSPanel), w.attachedSheet == nil,
                  !(w.firstResponder is NSText), ev.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return ev }
            return handle(keyCode: ev.keyCode, chars: ev.charactersIgnoringModifiers ?? "", shift: ev.modifierFlags.contains(.shift), editor: e) ? nil : ev
        }
    }

    /// true = the key was used (swallowed).
    static func handle(keyCode: UInt16, chars: String, shift: Bool, editor e: Editor) -> Bool {
        guard !e.showingHome else { return false }
        switch keyCode {
        case 49: e.playing.toggle()                                       // space
        case 123: e.step(frames: shift ? -10 : -1)                        // ←
        case 124: e.step(frames: shift ? 10 : 1)                          // →
        case 115: e.time = 0                                              // home (playback clamps it into the work area)
        case 119: e.playing = false; e.time = e.doc.duration              // end
        case 51 where e.selectedPoint != nil, 117 where e.selectedPoint != nil: e.deleteSelectedPoint() // ⌫ on a path point
        case 51 where !e.selectedKeys.isEmpty, 117 where !e.selectedKeys.isEmpty: e.deleteSelectedKeys() // ⌫ on timeline keys
        case 51, 117: e.deleteSelected()                                  // ⌫, ⌦
        case 36 where e.penMode, 76 where e.penMode: e.finishPen()        // return ends the path
        case 53 where e.penMode: e.penMode = false                        // esc cancels
        default:
            switch chars.lowercased() {
            case "m": e.toggleMarker()
            case "i": e.setWorkArea(start: true)
            case "o": e.setWorkArea(start: false)
            case "p": e.penMode.toggle()
            case "h" where shift && e.selection != nil: e.setOnSelected(\.flipX) // Figma: ⇧H / ⇧V flip
            case "v" where shift && e.selection != nil: e.setOnSelected(\.flipY)
            default: return false
            }
        }
        return true
    }
}
