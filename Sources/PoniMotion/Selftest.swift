import SwiftUI
import AVFoundation
import MotionCore

/// `PoniMotion selftest`: app-level checks without a window (run by `make check`).
@MainActor enum Selftest {
    static func run() async -> Bool {
        var failures: [String] = []
        func check(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }

        // deleteSelectedClearsInspector
        let e = Editor()
        e.add(.rectangle); e.add(.ellipse)
        e.deleteSelected()
        check(e.selection == e.doc.layers[0].id && e.selectedIndex == 0, "deleteSelected selects layer below")
        e.deleteSelected()
        check(e.selection == nil && e.selectedIndex == nil, "deleteSelected clears selection")

        // editMenu: copy/paste a group gives fresh ids with links kept; select all / inverse; paste style; flip all
        let em = Editor()
        em.add(.rectangle); em.add(.ellipse); em.add(.text)
        em.selection = em.doc.layers[0].id; em.extraSelection = [em.doc.layers[1].id]
        em.groupSelected()
        let emGroup = em.selection!
        em.copySelected(); em.paste()
        let pastedGroup = em.selection!, members = em.doc.layers.filter { $0.group == pastedGroup }
        check(em.doc.layers.count == 7 && pastedGroup != emGroup && members.count == 2 && !members.contains { $0.group == emGroup }, "paste copies a group with new ids")
        em.selectAll()
        check(em.selectedIDs == Set(em.doc.layers.filter { $0.group == nil }.map(\.id)), "select all picks top-level layers")
        em.selection = emGroup; em.selectAll(inverse: true)
        check(!em.selectedIDs.contains(emGroup) && em.selectedIDs.count == 2, "select inverse")
        let emText = em.doc.layers.first { $0.kind == .text }!.id
        em.edit { d in if let i = d.layers.firstIndex(where: { $0.id == emText }) { d.layers[i].color = RGBA(1, 0, 0); d.layers[i].fontSize = 77 } }
        em.selection = emText; em.copyStyle()
        em.selection = members[0].id; em.pasteStyle()
        let emStyled = em.doc.layers.first { $0.id == members[0].id }!
        check(emStyled.color == RGBA(1, 0, 0) && emStyled.fontSize != 77, "paste style: look only, font size only between text layers")
        em.selection = emText; em.extraSelection = [members[0].id]
        em.setOnSelected(\.flipX)
        check(em.doc.layers.filter { $0.flipX }.count == 2, "flip all selected")

        // smartGuides: a box snaps by its nearest edge or centre; grids give lines; align moves to canvas / to each other
        let sb = snapBox(CGRect(x: 103, y: 500, width: 200, height: 100), xs: [100, 960], ys: [], tol: 6)
        check(sb.dx == -3 && sb.guideX == 100 && sb.dy == 0 && sb.guideY == nil, "box left edge snaps to a line")
        let sb2 = snapBox(CGRect(x: 857, y: 0, width: 200, height: 100), xs: [960], ys: [], tol: 6)
        check(sb2.dx == 3 && sb2.guideX == 960, "box centre snaps to the canvas centre")
        let cols = LayoutGrid.columns.lines(w: 1920, h: 1080)
        check(cols.xs.count == 24 && abs(cols.xs.first! - 115.2) < 0.01 && abs(cols.xs.last! - (1920 - 115.2)) < 0.01, "12 columns sit inside 6% margins")
        let al = Editor()
        al.add(.rectangle); al.add(.ellipse)
        let r1 = al.doc.layers[0].id, r2 = al.doc.layers[1].id
        al.setValue(.x, 300, layer: r1); al.setValue(.x, 900, layer: r2)
        al.selection = r1; al.align(.left)
        check(abs(al.doc.worldBounds(of: r1, at: 0)!.minX) < 0.5, "align one layer to the canvas edge")
        al.selection = r1; al.extraSelection = [r2]; al.align(.right)
        check(abs(al.doc.worldBounds(of: r1, at: 0)!.maxX - al.doc.worldBounds(of: r2, at: 0)!.maxX) < 0.5, "align several to each other")
        al.undo()
        check(abs(al.doc.worldBounds(of: r1, at: 0)!.minX) < 0.5, "align undoes in one step")

        // timelineKeys: delete every property's key at one time; stopwatch off keeps the value at the playhead
        let tk = Editor()
        tk.add(.rectangle)
        let tkID = tk.selection!
        tk.edit { d in
            d.layers[0].tracks[.x] = { var t = Track(0); t.keys = [0: Key(value: 100), 2: Key(value: 300)]; return t }()
            d.layers[0].tracks[.y] = { var t = Track(0); t.keys = [2: Key(value: 50)]; return t }()
        }
        tk.deleteKeys(at: 2, layer: tkID)
        check(tk.doc.layers[0].tracks[.x]!.keys.keys.sorted() == [0] && tk.doc.layers[0].tracks[.y]!.keys.isEmpty, "delete keys at a time")
        tk.undo()
        tk.time = 1
        tk.clearKeys(.prop(.x), layer: tkID)
        check(tk.doc.layers[0].tracks[.x]!.keys.isEmpty && tk.doc.layers[0].tracks[.x]!.base == 200 && !tk.doc.layers[0].tracks[.y]!.keys.isEmpty,
              "stopwatch off one property keeps its value at the playhead")
        tk.clearKeys(nil, layer: tkID)
        check(tk.doc.layers[0].keyTimes.isEmpty, "stopwatch off all properties")

        // cutTransitions: back-to-back clips form a cut; a transition overlaps them (crossfade) and removing restores the cut
        let ct = Editor()
        ct.add(.image); ct.add(.image)
        ct.edit { d in d.layers[0].inPoint = 0; d.layers[0].outPoint = 2; d.layers[1].inPoint = 2; d.layers[1].outPoint = 4 }
        let ctA = ct.doc.layers[0].id, ctB = ct.doc.layers[1].id
        check(ct.junctions()[ctB]?.from == ctA && ct.junctions()[ctA] == nil, "cut found between back-to-back clips")
        ct.setTransition(.fade, from: ctA, to: ctB)
        check(ct.doc.layers[0].outPoint == 2.5 && ct.doc.layers[1].transitionIn == Transition(kind: .fade) && ct.doc.layers[0].transitionOut == nil
              && ct.junctions()[ctB]?.kind == .fade, "crossfade: outgoing plays on, the clip on top fades in")
        ct.setTransition(nil, from: ctA, to: ctB)
        check(ct.doc.layers[0].outPoint == 2 && ct.doc.layers[1].transitionIn == nil && ct.junctions()[ctB]?.kind == nil, "removing restores the cut")
        ct.edit { d in d.layers.swapAt(0, 1) } // outgoing on top: it fades out instead
        ct.setTransition(.slideLeft, from: ctA, to: ctB)
        check(ct.doc.layers.first { $0.id == ctA }?.transitionOut?.kind == .slideLeft && ct.doc.layers.first { $0.id == ctB }?.transitionIn == nil,
              "outgoing clip on top does the transition")
        var ctDoc = Project()
        var v1 = Project.newLayer(.video, in: ctDoc); v1.media = "a.mov"; v1.mediaDuration = 2; v1.inPoint = 0; v1.outPoint = 2
        var v2 = Project.newLayer(.video, in: ctDoc); v2.media = "b.mov"; v2.mediaDuration = 2; v2.inPoint = 2; v2.outPoint = 4
        ctDoc.layers = [v1, v2]
        let cve = Editor(); cve.load(ctDoc, url: nil)
        cve.setTransition(.fade, from: v1.id, to: v2.id)
        check(cve.doc.layers[0].outPoint == 2 && cve.doc.layers[0].transitionOut?.duration == 0.25 && cve.doc.layers[1].transitionIn?.duration == 0.25,
              "no footage to spare: half out, half in")

        // dragUndoIsOneStep: a drag is many setValue calls; one undo returns to the start
        let u = Editor()
        u.add(.rectangle)
        let id = u.selection!
        for dx in 1...30 { u.setValue(.x, 960 + Double(dx), layer: id); u.setValue(.y, 540 + Double(dx), layer: id) } // as CanvasView drags
        u.undo()
        check(u.doc.layers.first?.v(.x, 0) == 960, "drag undoes in one step")
        u.undo()
        check(u.doc.layers.isEmpty && u.selection == nil, "undo add removes layer")

        // layerReorder: drop on a layer takes its place; ⌘] / ⌘[ step; groups stay closed
        let ro = Editor()
        ro.add(.rectangle); ro.add(.ellipse); ro.add(.star)
        let (la, lb, lc) = (ro.doc.layers[0].id, ro.doc.layers[1].id, ro.doc.layers[2].id)
        ro.reorder(lc, to: la)
        check(ro.doc.layers.map(\.id) == [lc, la, lb], "drop moves layer to the bottom (\(ro.doc.layers.map(\.name)))")
        ro.reorder(lc, to: lb)
        check(ro.doc.layers.map(\.id) == [la, lb, lc], "drop moves layer back to the top")
        ro.selection = la; ro.moveSelected(by: 1)
        check(ro.doc.layers.map(\.id) == [lb, la, lc], "move up one step")
        ro.moveSelected(by: -10_000)
        check(ro.doc.layers.map(\.id) == [la, lb, lc], "send to back")
        ro.undo()
        check(ro.doc.layers.map(\.id) == [lb, la, lc], "reorder undoes in one step")
        ro.selection = lb; ro.extraSelection = [lc]; ro.groupSelected()
        let grouped = ro.doc.layers.map(\.id)
        ro.reorder(lb, to: la) // member of a group onto a top-level layer: ignored
        check(ro.doc.layers.map(\.id) == grouped, "reorder stays inside a group")

        // dirtyTracking: unsaved changes are noticed so New/Open/Quit can ask first
        let dt = Editor()
        check(!dt.isDirty, "fresh editor is clean")
        dt.add(.text)
        check(dt.isDirty, "edit makes dirty")
        dt.markSaved(url: URL(fileURLWithPath: "/tmp/x.ponimotion"))
        check(!dt.isDirty, "save makes clean")
        dt.undo()
        check(dt.isDirty, "undo past save is dirty")

        // sceneRendersSize
        var tall = Project()
        tall.aspect = .tall
        let r = ImageRenderer(content: SceneView(doc: tall, time: 0))
        r.scale = 1
        check(r.cgImage?.width == 1080 && r.cgImage?.height == 1920, "scene renders at project size")

        // scenePlacesLayers: x/y is where the anchor lands
        var px = Project()
        var red = Project.newLayer(.rectangle, in: px)
        red.color = RGBA(1, 0, 0)
        red.tracks[.x] = Track(300); red.tracks[.y] = Track(300)
        px.layers = [red]
        check(isRed(px, 300, 300) && isRed(px, 440, 300) && !isRed(px, 460, 300) && !isRed(px, 100, 100), "centered anchor placement")
        px.layers[0].tracks[.anchorX] = Track(0)
        check(isRed(px, 310, 300) && isRed(px, 590, 300) && !isRed(px, 290, 300), "left anchor placement")

        // effects: blur spreads past the edge, a disabled effect does nothing, chroma key removes green,
        // a drop shadow lands outside the layer's frame (not clipped)
        var fx = Project()
        var fr = Project.newLayer(.rectangle, in: fx) // 300×300 centred at 960,540 → right edge at x 1110
        fr.color = RGBA(1, 0, 0)
        fr.effects = [Effect(kind: .gaussianBlur)]
        fr.effects[0].params["radius"] = Track(20)
        fx.layers = [fr]
        check(pixel(fx, 1120, 540).r > 30, "blur spreads past the edge")
        fx.layers[0].effects[0].enabled = false
        check(pixel(fx, 1120, 540).r < 5, "disabled effect is a no-op")
        fx.layers[0].effects = [Effect(kind: .chromaKey)]
        fx.layers[0].color = RGBA(0, 1, 0)
        check(pixel(fx, 960, 540).g < 20, "chroma key removes green")
        fx.layers[0].color = RGBA(1, 0, 0)
        check(pixel(fx, 960, 540).r > 200, "chroma key keeps red")
        fx.background = RGBA(1, 1, 1)
        var shadow = Effect(kind: .dropShadow)
        shadow.params["angle"] = Track(0); shadow.params["distance"] = Track(60); shadow.params["blur"] = Track(0); shadow.params["opacity"] = Track(1)
        fx.layers[0].effects = [shadow]
        check(pixel(fx, 1140, 540).g < 60, "shadow lands outside the frame")
        check(pixel(fx, 960, 380).g > 240, "shadow not above")

        // everyEffectRenders: each of the 24 effects produces an image at default and keyed-max settings
        for kind in EffectKind.allCases where !kind.isTransform {
            var l = Project.newLayer(.star, in: Project())
            var e = Effect(kind: kind)
            for p in kind.params { e.params[p.id]!.keys = [0: Key(value: p.range.upperBound)] }
            l.effects = [Effect(kind: kind), e]
            check(EffectRenderer.render(l, at: 0) != nil, "effect \(kind) renders")
        }

        // effectsAreFast: 10 layers × 3 effects, second frame (rasters cached)
        var heavy = Project()
        for i in 0..<10 {
            var l = Project.newLayer(.ellipse, in: heavy)
            l.tracks[.x] = Track(Double(150 + i * 170))
            l.effects = [Effect(kind: .glow), Effect(kind: .dropShadow), Effect(kind: .hueSaturation)]
            heavy.layers.append(l)
        }
        _ = render(heavy, time: 0)
        let start = Date.now
        _ = render(heavy, time: 0.5)
        let ms = Date.now.timeIntervalSince(start) * 1000
        print("effects frame: \(Int(ms)) ms")
        check(ms < 400, "10×3 effects frame in \(Int(ms)) ms")

        // styleTools: linear gradient runs left→right at angle 0, stroke sits inside the shape, star is drawn
        var st = Project()
        var g = Project.newLayer(.rectangle, in: st) // x 810…1110
        g.color = RGBA(1, 0, 0)
        g.fill = Fill(kind: .linear, color2: RGBA(0, 0, 1), angle: 0)
        st.layers = [g]
        let left = pixel(st, 815, 540), right = pixel(st, 1105, 540)
        check(left.r > 200 && left.b < 60 && right.b > 200 && right.r < 60, "linear gradient left→right")
        st.layers[0].fill = Fill()
        st.layers[0].stroke = Stroke(color: RGBA(1, 1, 1), width: 20)
        let edge = pixel(st, 815, 540)
        check(edge.r > 240 && edge.g > 240, "stroke drawn inside the edge")
        check(pixel(st, 1115, 540).g < 10, "stroke not outside the frame")
        var star = Project.newLayer(.star, in: st)
        star.color = RGBA(0, 1, 0)
        st.layers = [star]
        check(pixel(st, 960, 540).g > 200 && pixel(st, 815, 395).g < 10, "star: filled centre, empty corner")

        // compositing: multiply blend, clipping mask, re-parenting keeps the layer in place
        var cp = Project()
        var base = Project.newLayer(.rectangle, in: cp)
        base.color = RGBA(0, 0, 1)
        var top = Project.newLayer(.rectangle, in: cp)
        top.color = RGBA(1, 0, 0)
        top.blend = .multiply
        cp.layers = [base, top]
        let mul = pixel(cp, 960, 540)
        check(mul.r < 20 && mul.b < 20, "multiply red×blue is black")
        cp.layers[1].blend = .normal
        cp.layers[1].width = 600; cp.layers[1].mask = true // bigger than the base, clipped to it
        check(pixel(cp, 960, 540).r > 200, "clipped layer shows inside base")
        check(pixel(cp, 1200, 540).r < 10, "clipped layer hidden outside base")

        let pe = Editor()
        pe.add(.rectangle); pe.add(.ellipse)
        let parentID = pe.doc.layers[0].id, childID = pe.doc.layers[1].id
        pe.edit { d in d.layers[0].tracks[.x] = Track(100); d.layers[0].tracks[.y] = Track(100); d.layers[0].tracks[.rotation] = Track(90)
                       d.layers[0].tracks[.scale] = Track(2)
                       d.layers[1].tracks[.x] = Track(500); d.layers[1].tracks[.y] = Track(300) }
        pe.setParent(childID, to: parentID)
        var w = pe.doc.anchorPoint(of: childID, at: 0)
        check(abs(w.x - 500) < 0.01 && abs(w.y - 300) < 0.01 && pe.doc.layers[1].parent == parentID, "parenting keeps place")
        pe.setParent(childID, to: nil)
        w = pe.doc.anchorPoint(of: childID, at: 0)
        check(abs(w.x - 500) < 0.01 && abs(w.y - 300) < 0.01 && abs(pe.doc.layers[1].v(.rotation, 0)) < 0.01, "unparenting keeps place")
        check(!pe.parentChoices(for: parentID).contains { $0.id == parentID }, "can't parent to itself")
        pe.setParent(childID, to: parentID)
        check(!pe.parentChoices(for: parentID).contains { $0.id == childID }, "can't parent to own child")

        // animTools: split at playhead, copy/paste keys to another time
        let at = Editor()
        at.add(.rectangle)
        at.edit { d in d.layers[0].tracks[.x]!.keys = [0: Key(value: 0), 2: Key(value: 200)] }
        at.time = 1
        at.splitSelected()
        check(at.doc.layers.count == 2 && at.doc.layers[0].outPoint == 1 && at.doc.layers[1].inPoint == 1 && at.selection == at.doc.layers[1].id, "split")
        at.time = 2
        at.copyKeys()
        at.time = 3
        at.pasteKeys()
        check(at.doc.layers[1].tracks[.x]!.keys[3]?.value == 200, "paste keys at another time")

        // review phase 2 ----------------------------------------------------------------
        // I-2: typewriter keeps letters in place (centered text doesn't slide as it types)
        var tw = Project()
        var txt = Project.newLayer(.text, in: tw)
        txt.text = "MMMM"; txt.fontSize = 200
        tw.layers = [txt]
        let full = rowWhite(tw, y: 540)
        tw.layers[0].tracks[.reveal] = Track(0.5)
        let half = rowWhite(tw, y: 540)
        check(!full.isEmpty && half.first == full.first && (half.last ?? 0) < full.last!, "typewriter reveals left→right in place")

        // I-4: deleting a parent keeps its child where it was
        let dp = Editor()
        dp.add(.rectangle); dp.add(.ellipse)
        let par = dp.doc.layers[0].id, kid = dp.doc.layers[1].id
        dp.edit { d in d.layers[0].tracks[.x] = Track(300); d.layers[0].tracks[.rotation] = Track(30); d.layers[1].tracks[.x] = Track(700) }
        dp.setParent(kid, to: par)
        let before = dp.doc.anchorPoint(of: kid, at: 0)
        dp.selection = par
        dp.deleteSelected()
        let after = dp.doc.anchorPoint(of: kid, at: 0)
        check(abs(before.x - after.x) < 0.01 && abs(before.y - after.y) < 0.01 && dp.doc.layers[0].parent == nil, "delete parent keeps child")

        // I-5: a canvas drag moves a parented layer along the screen, not the parent's axes
        let dg = Editor()
        dg.add(.rectangle); dg.add(.ellipse)
        let dgp = dg.doc.layers[0].id, dgc = dg.doc.layers[1].id
        dg.edit { d in d.layers[0].tracks[.rotation] = Track(90); d.layers[0].tracks[.scale] = Track(0.5) }
        dg.setParent(dgc, to: dgp)
        let a0 = dg.doc.anchorPoint(of: dgc, at: 0)
        let local = dg.localDelta(dgc, CGSize(width: 100, height: 0))
        dg.setValue(.x, dg.doc.layers[1].v(.x, 0) + local.width, layer: dgc)
        dg.setValue(.y, dg.doc.layers[1].v(.y, 0) + local.height, layer: dgc)
        let a1 = dg.doc.anchorPoint(of: dgc, at: 0)
        check(abs(a1.x - a0.x - 100) < 0.01 && abs(a1.y - a0.y) < 0.01, "drag follows the screen under a rotated parent")

        // I-6: parenting an animated layer keeps every keyframe where it was
        let an = Editor()
        an.add(.rectangle); an.add(.ellipse)
        let anp = an.doc.layers[0].id, anc = an.doc.layers[1].id
        an.edit { d in d.layers[0].tracks[.rotation] = Track(90); d.layers[0].tracks[.scale] = Track(2)
                       d.layers[1].tracks[.x]!.keys = [0: Key(value: 500), 1: Key(value: 800)] }
        let w0 = an.doc.anchorPoint(of: anc, at: 0), w1 = an.doc.anchorPoint(of: anc, at: 1)
        an.setParent(anc, to: anp)
        let n0 = an.doc.anchorPoint(of: anc, at: 0), n1 = an.doc.anchorPoint(of: anc, at: 1)
        check(hypot(n0.x - w0.x, n0.y - w0.y) < 0.01 && hypot(n1.x - w1.x, n1.y - w1.y) < 0.01, "parenting keeps animated path")

        // I-7: a clipped layer is hidden when the layer below isn't showing
        var cl = Project()
        var clBase = Project.newLayer(.rectangle, in: cl)
        clBase.hidden = true
        var clTop = Project.newLayer(.rectangle, in: cl)
        clTop.color = RGBA(1, 0, 0); clTop.mask = true
        cl.layers = [clBase, clTop]
        check(pixel(cl, 960, 540).r < 10, "clip with hidden base shows nothing")

        // I-8: old text layers without a reveal track can still be typed in
        let rv = Editor()
        rv.add(.text)
        rv.edit { d in d.layers[0].tracks[.reveal] = nil }
        rv.setValue(.reveal, 0.5, layer: rv.doc.layers[0].id)
        check(rv.doc.layers[0].tracks[.reveal]?.base == 0.5, "reveal track created on first edit")

        // autosaveRecovers: untitled work is written to the autosave folder and can be reopened
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ponimotion-home-\(UUID())")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let asDir = tmp.appendingPathComponent("autosave")
        let ae = Editor()
        ae.add(.star)
        Autosave.write(ae, in: asDir)
        let found = Autosave.list(in: asDir)
        check(found.count == 1 && (try? open(found[0])) == ae.doc, "autosave written and readable")
        Autosave.write(ae, in: asDir) // same session reuses its file
        check(Autosave.list(in: asDir).count == 1, "autosave reuses one file")
        Autosave.discard(ae)
        check(Autosave.list(in: asDir).isEmpty, "autosave removed after save/close")

        // recents keep newest first, no duplicates, only existing files
        var rec: [Recent] = []
        let f1 = tmp.appendingPathComponent("a.ponimotion"), f2 = tmp.appendingPathComponent("b.ponimotion")
        try? save(Project(), to: f1); try? save(Project(), to: f2)
        rec = Recents.adding(f1, to: rec); rec = Recents.adding(f2, to: rec); rec = Recents.adding(f1, to: rec)
        check(rec.map(\.path) == [f1.path, f2.path], "recents order")
        try? FileManager.default.removeItem(at: f2)
        check(Recents.existing(rec).map(\.path) == [f1.path], "recents drop missing files")

        // canvasSnap: nearest guide within tolerance per axis; locked layers can't be hit
        let sn = snapBox(CGRect(x: 957, y: 300, width: 0, height: 0), xs: [0, 960, 1920], ys: [0, 540, 1080], tol: 6)
        check(sn.dx == 3 && sn.dy == 0 && sn.guideX == 960 && sn.guideY == nil, "snap x only")
        var lk = Project()
        lk.layers = [Project.newLayer(.rectangle, in: lk)]
        lk.layers[0].locked = true
        check(layerAt(CGPoint(x: 960, y: 540), in: lk, time: 0) == nil, "locked layer not hit")
        lk.layers[0].locked = false; lk.layers[0].hidden = true
        check(layerAt(CGPoint(x: 960, y: 540), in: lk, time: 0) == nil, "hidden layer not hit")

        // timeline: step frames, markers toggle, clip shift is one undo step and snaps
        let tl = Editor()
        tl.add(.rectangle)
        tl.step(frames: 3)
        check(abs(tl.time - 0.1) < 1e-9, "step 3 frames at 30fps")
        tl.step(frames: -100)
        check(tl.time == 0, "step clamps at 0")
        tl.time = 1; tl.toggleMarker()
        check(tl.doc.markers == [1], "marker added")
        tl.toggleMarker()
        check(tl.doc.markers.isEmpty, "marker removed")
        tl.edit { d in d.layers[0].inPoint = 0.5 }
        tl.shiftLayer(tl.doc.layers[0].id, by: 1.0)
        check(tl.doc.layers[0].inPoint == 1.5, "shift layer")
        tl.undo()
        check(tl.doc.layers[0].inPoint == 0.5, "shift undoes")

        // groups: group/ungroup keep positions (1 undo each), moving the group moves members, delete/duplicate whole groups
        let ge = Editor()
        ge.add(.rectangle); ge.add(.ellipse); ge.add(.star)
        let ga = ge.doc.layers[0].id, gb = ge.doc.layers[1].id
        ge.edit { d in d.layers[0].tracks[.x] = Track(400); d.layers[1].tracks[.rotation] = Track(20) }
        let pa = ge.doc.anchorPoint(of: ga, at: 0)
        ge.selection = ga; ge.extraSelection = [gb]
        ge.groupSelected()
        let gid = ge.selection!
        check(ge.doc.layers.first { $0.id == gid }?.kind == .group && ge.doc.members(of: gid).map(\.id) == [ga, gb], "group made")
        check(ge.doc.anchorPoint(of: ga, at: 0) == pa, "grouping keeps place")
        ge.edit { d in let i = d.layers.firstIndex { $0.id == gid }!; d.layers[i].tracks[.x]!.base += 100 }
        check(abs(ge.doc.anchorPoint(of: ga, at: 0).x - pa.x - 100) < 0.01, "group moves members")
        ge.ungroupSelected()
        check(abs(ge.doc.anchorPoint(of: ga, at: 0).x - pa.x - 100) < 0.01 && !ge.doc.layers.contains { $0.kind == .group }
              && ge.doc.layers.map(\.id).prefix(2) == [ga, gb], "ungroup keeps place and order")
        ge.undo()
        check(ge.doc.layers.contains { $0.id == gid }, "ungroup is one undo step")
        ge.selection = gid
        ge.duplicateSelected()
        check(ge.doc.layers.filter { $0.kind == .group }.count == 2 && ge.doc.layers.count == 7, "duplicate group copies members")
        let copyID = ge.selection!
        check(Set(ge.doc.members(of: copyID).map(\.id)).isDisjoint(with: [ga, gb]), "copies get new ids")
        ge.deleteSelected()
        check(ge.doc.layers.count == 4, "delete group deletes members")

        // group effect works on the composite; repeater draws copies; path fills
        var gp = Project()
        var grp = Project.newLayer(.group, in: gp)
        var gm = Project.newLayer(.rectangle, in: gp)
        gm.color = RGBA(1, 0, 0); gm.group = grp.id
        grp.effects = [Effect(kind: .gaussianBlur)]; grp.effects[0].params["radius"] = Track(20)
        gp.layers = [gm, grp]
        check(pixel(gp, 1120, 540).r > 30, "group blur spreads")
        var rp = Project()
        var rr = Project.newLayer(.rectangle, in: rp)
        rr.color = RGBA(1, 0, 0)
        var rep = Effect(kind: .repeater)
        rep.params["copies"] = Track(3); rep.params["offsetX"] = Track(400)
        rr.effects = [rep]
        rp.layers = [rr]
        check(pixel(rp, 1760, 540).r > 200 && pixel(rp, 1180, 540).r < 10, "repeater draws offset copies")
        var pp = Project()
        var tri = Project.pathLayer([PathPoint(x: 860, y: 640), PathPoint(x: 1060, y: 640), PathPoint(x: 960, y: 440)], closed: true, in: pp)
        tri.color = RGBA(0, 1, 0)
        pp.layers = [tri]
        check(pixel(pp, 960, 600).g > 200 && pixel(pp, 870, 450).g < 10, "path fills inside only")

        // review phase 3 -----------------------------------------------------------------
        // C1: a recovered autosave counts as unsaved; loading something else forgets the old autosave file
        let rc = Editor()
        var rcDoc = Project(); rcDoc.layers = [Project.newLayer(.star, in: rcDoc)]
        let rcURL = URL(fileURLWithPath: "/tmp/recovered.ponimotion")
        rc.load(rcDoc, url: nil)
        rc.markRecovered(from: rcURL)
        check(rc.isDirty && rc.autosaveURL == rcURL, "recovered project is dirty")
        rc.load(Project(), url: nil)
        check(rc.autosaveURL == nil && !rc.isDirty, "load forgets the old autosave")

        // I1: Return/Space only act in the editor; Return without the pen isn't swallowed
        let km = Editor()
        km.showingHome = false
        check(!KeyMonitor.handle(keyCode: 36, chars: "\r", shift: false, editor: km), "return passes through without pen")
        km.penMode = true
        check(KeyMonitor.handle(keyCode: 36, chars: "\r", shift: false, editor: km) && !km.penMode, "return ends pen")

        // I2: selecting outside the list drops the ⌘-click extras
        let msel = Editor()
        msel.add(.rectangle); msel.add(.ellipse); msel.add(.star)
        msel.selection = msel.doc.layers[0].id; msel.extraSelection = [msel.doc.layers[1].id]
        msel.selection = msel.doc.layers[2].id
        check(msel.extraSelection.isEmpty, "canvas/timeline selection clears extras")

        // I3: layers that move with the dragged one aren't snap targets
        var st3 = Project()
        var g3 = Project.newLayer(.group, in: st3)
        var m3 = Project.newLayer(.rectangle, in: st3)
        m3.group = g3.id
        var c3 = Project.newLayer(.ellipse, in: st3)
        c3.parent = m3.id
        let free3 = Project.newLayer(.star, in: st3)
        g3.name = "g"
        st3.layers = [m3, c3, g3, free3]
        let targets = snapTargets(st3, excluding: g3.id, at: 0)
        check(targets.count == 1, "snap ignores own members and their children (\(targets.count))")

        // phase 3.5 -----------------------------------------------------------------------
        // group pivot sits at the members' centre
        let gp35 = Editor()
        gp35.add(.rectangle); gp35.add(.rectangle)
        gp35.edit { d in d.layers[0].tracks[.x] = Track(400); d.layers[1].tracks[.x] = Track(1000) }
        gp35.selection = gp35.doc.layers[0].id; gp35.extraSelection = [gp35.doc.layers[1].id]
        gp35.groupSelected()
        let pivot = gp35.doc.anchorPoint(of: gp35.selection!, at: 0)
        check(abs(pivot.x - 700) < 0.01 && abs(pivot.y - 540) < 0.01, "group pivot at members' centre (\(pivot))")
        check(abs(gp35.doc.anchorPoint(of: gp35.doc.layers[0].id, at: 0).x - 400) < 0.01, "grouping still keeps place")

        // convert to path keeps bounds; point edits are one undo step each; deleting a point
        let cv = Editor()
        cv.add(.ellipse)
        let before35 = cv.doc.worldBounds(of: cv.selection!, at: 0)!
        cv.convertSelectedToPath()
        let after35 = cv.doc.worldBounds(of: cv.selection!, at: 0)!
        check(cv.doc.layers[0].kind == .path && abs(before35.minX - after35.minX) < 0.5 && abs(before35.width - after35.width) < 0.5, "convert keeps bounds")
        cv.selectedPoint = 0
        cv.deleteSelectedPoint()
        check(cv.doc.layers[0].points.count == 3 && cv.selectedPoint == nil, "delete point")
        cv.selectedPoint = 0
        cv.insertPointAfterSelected()
        check(cv.doc.layers[0].points.count == 4 && cv.selectedPoint == 1, "insert point")
        cv.undo()
        check(cv.doc.layers[0].points.count == 3, "insert undoes")

        // aiSpecApplies: a model reply becomes layers/keys/effects, clamped, as one undo step
        let aiJSON = """
        {"summary":"Logo pop","duration":3,"background":"#101018","layers":[
         {"name":"Bola","kind":"ellipse","text":"","color":"#34D399","color2":"#38BDF8","fill":"radial","width":9999,"height":200,
          "cornerRadius":0,"fontSize":100,"x":960,"y":540,"rotation":0,"scale":1,"opacity":1,"inPoint":0,"outPoint":9,
          "keyframes":[{"property":"scale","time":0,"value":0,"easing":"back"},{"property":"scale","time":0.5,"value":1,"easing":"easyEase"},
                       {"property":"opacity","time":7,"value":5,"easing":"linear"}],
          "effects":[{"kind":"glow","params":[{"name":"radius","value":500},{"name":"bogus","value":1}]}]},
         {"name":"Judul","kind":"text","text":"Halo","color":"#FFFFFF","color2":"#FFFFFF","fill":"solid","width":10,"height":10,
          "cornerRadius":0,"fontSize":90,"x":960,"y":800,"rotation":0,"scale":1,"opacity":1,"inPoint":0.5,"outPoint":3,
          "keyframes":[{"property":"reveal","time":0.5,"value":0,"easing":"linear"},{"property":"reveal","time":1.5,"value":1,"easing":"linear"}],
          "effects":[]}]}
        """
        let ae2 = Editor()
        ae2.add(.star)
        do {
            let spec = try JSONDecoder().decode(AISpec.self, from: Data(aiJSON.utf8))
            spec.apply(to: ae2, replace: true)
            let d = ae2.doc
            check(d.layers.count == 2 && d.duration == 3 && d.layers[0].kind == .ellipse && d.layers[1].text == "Halo", "ai layers")
            check(d.layers[0].width == 4000 && d.layers[0].outPoint == 3 && d.layers[0].fill.kind == .radial, "ai clamps sizes/ranges")
            check(d.layers[0].tracks[.scale]!.keys[0]?.easing == .back && d.layers[0].tracks[.scale]!.keys[0.5]?.value == 1, "ai keyframes")
            check(d.layers[0].tracks[.opacity]!.keys[3]?.value == 1, "ai key time/value clamped")
            check(d.layers[0].effects.first?.v("radius", 0) == 100, "ai effect param clamped")
            check(abs(d.background.g - 16.0 / 255) < 1e-9, "ai hex colour")
            ae2.undo()
            check(ae2.doc.layers.count == 1 && ae2.doc.layers[0].kind == .star, "ai apply is one undo step")
        } catch { check(false, "ai spec decode \(error)") }
        check((try? JSONDecoder().decode(AISpec.self, from: Data(#"{"summary":"x"}"#.utf8))) == nil, "ai rejects incomplete spec")

        // review 3.5 ---------------------------------------------------------------------
        // I1: ungrouping keeps layers that were parented to the group in place
        let ug = Editor()
        ug.add(.rectangle); ug.add(.ellipse)
        let ugIn = ug.doc.layers[0].id, ugOut = ug.doc.layers[1].id
        ug.selection = ugIn; ug.groupSelected()
        let ugGroup = ug.selection!
        ug.edit { d in let i = d.layers.firstIndex { $0.id == ugGroup }!; d.layers[i].tracks[.rotation] = Track(30) }
        ug.setParent(ugOut, to: ugGroup)
        let ugBefore = ug.doc.anchorPoint(of: ugOut, at: 0)
        ug.selection = ugGroup; ug.ungroupSelected()
        let ugAfter = ug.doc.anchorPoint(of: ugOut, at: 0)
        check(hypot(ugBefore.x - ugAfter.x, ugBefore.y - ugAfter.y) < 0.01 && ug.doc.layers.first { $0.id == ugOut }?.parent == nil,
              "ungroup keeps outside children in place")

        // I2: inserting a point on a curve keeps the outline (de Casteljau split); open paths don't wrap
        let ip = Editor()
        ip.add(.ellipse); ip.convertSelectedToPath()
        let ipL = ip.doc.layers[0], pa0 = ipL.points[0], pb0 = ipL.points[1]
        func cubic(_ t: Double) -> CGPoint {
            let p0 = CGPoint(x: pa0.x, y: pa0.y), p1 = CGPoint(x: pa0.x + pa0.outX, y: pa0.y + pa0.outY)
            let p2 = CGPoint(x: pb0.x + pb0.inX, y: pb0.y + pb0.inY), p3 = CGPoint(x: pb0.x, y: pb0.y)
            let u = 1 - t
            return CGPoint(x: u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x, y: u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y)
        }
        let mid = cubic(0.5).applying(ip.doc.transform(of: ipL.id, at: 0))
        ip.selectedPoint = 0; ip.insertPointAfterSelected()
        let np = ip.doc.layers[0].points[1]
        let npWorld = CGPoint(x: np.x, y: np.y).applying(ip.doc.transform(of: ipL.id, at: 0))
        check(hypot(npWorld.x - mid.x, npWorld.y - mid.y) < 0.01 && np.outX != 0, "insert splits the curve")
        ip.edit { d in d.layers[0].closed = false }
        let openCount = ip.doc.layers[0].points.count
        ip.selectedPoint = openCount - 1; ip.insertPointAfterSelected()
        check(ip.doc.layers[0].points.count == openCount, "open path: no insert after the last point")

        // I3: a converted shape's stroke stays inside its outline
        var sp = Project()
        var sqr = Project.newLayer(.rectangle, in: sp)
        sqr.color = RGBA(1, 0, 0); sqr.stroke = Stroke(color: RGBA(1, 1, 1), width: 20); sqr.convertToPath()
        sp.layers = [sqr]
        check(pixel(sp, 815, 540).g > 240 && pixel(sp, 1115, 540).g < 10, "path stroke inside the edge")

        // AI via Claude Code: reply parsing
        let ccReply = ##"{"type":"result","subtype":"success","is_error":false,"structured_output":{"summary":"s","duration":2,"background":"#000000","layers":[]}}"##
        check((try? ClaudeCodeAI.parse(Data(ccReply.utf8)))?.duration == 2, "claude code reply parsed")
        let ccErr = #"{"type":"result","subtype":"error_during_execution","is_error":true,"result":"Not logged in"}"#
        check((try? ClaudeCodeAI.parse(Data(ccErr.utf8))) == nil, "claude code error surfaces")

        // phase 4: package format — project.json + media/, old single-file projects still open, packages can move
        let pk = FileManager.default.temporaryDirectory.appendingPathComponent("ponimotion-pkg-\(UUID())")
        try? FileManager.default.createDirectory(at: pk, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pk) }
        let mediaSrc = pk.appendingPathComponent("src"); try? FileManager.default.createDirectory(at: mediaSrc, withIntermediateDirectories: true)
        try? Data("clip".utf8).write(to: mediaSrc.appendingPathComponent("a.mov"))
        var pdoc = Project()
        var vid = Project.newLayer(.video, in: pdoc); vid.media = "a.mov"
        pdoc.layers = [vid]
        let pURL = pk.appendingPathComponent("P.ponimotion")
        do {
            try save(pdoc, to: pURL, mediaFrom: mediaSrc)
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: pURL.path, isDirectory: &isDir)
            check(isDir.boolValue && FileManager.default.fileExists(atPath: pURL.appendingPathComponent("media/a.mov").path), "package with media")
            try? Data("x".utf8).write(to: mediaSrc.appendingPathComponent("unused.mov")) // a deleted layer's media: undo may bring it back
            try save(pdoc, to: pURL, mediaFrom: mediaSrc)
            check(FileManager.default.fileExists(atPath: pURL.appendingPathComponent("media/unused.mov").path), "save keeps media of deleted layers")
            let moved = pk.appendingPathComponent("moved/P.ponimotion")
            try FileManager.default.createDirectory(at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: pURL, to: moved)
            check(try open(moved) == pdoc && FileManager.default.fileExists(atPath: mediaFolder(of: moved).appendingPathComponent("a.mov").path), "moved package opens")
            let old = pk.appendingPathComponent("old.ponimotion")
            try pdoc.encoded().write(to: old)
            check(try open(old) == pdoc, "old single-file project opens")
            try save(pdoc, to: old, mediaFrom: mediaSrc) // re-saving converts it to a package
            check(try open(old) == pdoc && FileManager.default.fileExists(atPath: old.appendingPathComponent("project.json").path), "old file upgraded to package")
        } catch { check(false, "package round trip \(error)") }

        // video layers: import sizes/clamps the clip, frames follow source time, missing media doesn't crash
        let vidDir = FileManager.default.temporaryDirectory.appendingPathComponent("ponimotion-vid-\(UUID())")
        try? FileManager.default.createDirectory(at: vidDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vidDir) }
        let clipURL = vidDir.appendingPathComponent("clip.mov")
        do {
            try await makeTestVideo(clipURL, seconds: 1, size: CGSize(width: 320, height: 180))
            let ve = Editor()
            ve.edit { $0.duration = 0.5 } // shorter than the clip: the project grows to fit it
            let info = try await MediaStore.importMedia(clipURL, into: ve.mediaRoot)
            ve.addMedia(info)
            let vl = ve.doc.layers[0]
            check(vl.kind == .video && abs(vl.mediaDuration - 1) < 0.05 && vl.outPoint == 1 && ve.doc.duration == 1, "video imported, project grows")
            ve.addMedia(info) // second clip goes after the first
            check(ve.doc.layers[1].inPoint == 1 && ve.doc.layers[1].outPoint == 2 && ve.doc.duration == 2, "second video appended")
            var song = info; song.isVideo = false; song.duration = 10
            ve.addMedia(song) // music under existing video: starts at 0, cut at the project's end
            check(ve.doc.layers[2].inPoint == 0 && ve.doc.layers[2].outPoint == 2 && ve.doc.duration == 2, "music fits the video")
            ve.undo(); ve.undo()
            check(abs(vl.width / vl.height - 16.0 / 9) < 0.01 && vl.width == ve.doc.width, "video fitted to canvas")
            var full = ve.doc
            full.duration = 1; full.layers[0].outPoint = 1
            let early = pixel(full, 960, 540, time: 0.2, media: ve.mediaRoot), late = pixel(full, 960, 540, time: 0.8, media: ve.mediaRoot)
            check(early.r > 200 && early.b < 60 && late.b > 200 && late.r < 60, "video frame follows time (\(early), \(late))")
            full.layers[0].effects = [Effect(kind: .brightnessContrast)] // effects must follow the frame, not cache the first
            _ = pixel(full, 960, 540, time: 0.2, media: ve.mediaRoot)
            check(pixel(full, 960, 540, time: 0.8, media: ve.mediaRoot).b > 200, "effects on video follow the frame")
            full.layers[0].effects = []
            full.layers[0].reversed = true
            check(pixel(full, 960, 540, time: 0.2, media: ve.mediaRoot).b > 200, "reversed video")
            full.layers[0].media = "gone.mov"
            _ = pixel(full, 960, 540, time: 0.2, media: ve.mediaRoot) // must not crash
        } catch { check(false, "video test \(error)") }

        // media tools: speed clamps the clip, extract audio, waveform peaks
        do {
            let toneURL = vidDir.appendingPathComponent("tone.caf")
            try makeTone(toneURL, seconds: 1)
            let me = Editor()
            let tone = try await MediaStore.importMedia(toneURL, into: me.mediaRoot)
            me.addMedia(tone)
            check(me.doc.layers[0].kind == .audio && me.doc.layers[0].hasAudio, "audio layer")
            me.setSpeed(2, layer: me.doc.layers[0].id)
            check(abs(me.doc.layers[0].outPoint - 0.5) < 0.04, "speed 2× shortens the clip (\(me.doc.layers[0].outPoint))")
            let peaks = Waveform.peaks(me.mediaRoot.appendingPathComponent(tone.name), bins: 50)
            check(peaks.count == 50 && (peaks.max() ?? 0) > 0.3, "waveform peaks")

            let clip2 = try await MediaStore.importMedia(clipURL, into: me.mediaRoot)
            var withAudio = clip2; withAudio.hasAudio = true // pretend the clip has sound
            me.addMedia(withAudio)
            let vid2 = me.selection!
            me.extractAudio()
            let audioLayer = me.doc.layers.last!
            check(audioLayer.kind == .audio && audioLayer.media == withAudio.name && me.doc.layers.first { $0.id == vid2 }!.muted, "extract audio")
            me.undo()
            check(me.doc.layers.count == 2 && !me.doc.layers[1].muted, "extract audio is one undo step")
        } catch { check(false, "media tools \(error)") }

        // export formats: audio mix in MP4, GIF frames, PNG sequence, single frame, transparent ProRes, M4A
        do {
            let ex = Editor()
            ex.edit { $0.duration = 1; $0.fps = 24 }
            let toneURL2 = vidDir.appendingPathComponent("tone2.caf")
            try makeTone(toneURL2, seconds: 2)
            ex.add(.star) // not empty: the 2 s tone is cut at the project's 1 s end
            ex.addMedia(try await MediaStore.importMedia(toneURL2, into: ex.mediaRoot))
            let mp4 = vidDir.appendingPathComponent("a.mp4")
            try await exportProject(ex.doc, to: mp4, options: ExportOptions(format: .mp4), mediaRoot: ex.mediaRoot)
            let a = AVURLAsset(url: mp4)
            let at = try await a.loadTracks(withMediaType: .audio), vt = try await a.loadTracks(withMediaType: .video)
            let ad = try await at.first?.load(.timeRange).duration.seconds ?? 0
            check(at.count == 1 && vt.count == 1 && abs(ad - 1) < 0.1, "mp4 with mixed audio (audio \(ad)s)")

            // a voice recording lands at the playhead and the project grows to fit it
            let rec = Editor()
            rec.add(.star); rec.edit { $0.duration = 3 }
            rec.addMedia(try await MediaStore.importMedia(toneURL2, into: rec.mediaRoot), name: "Rekaman", at: 2.5)
            let take = rec.doc.layers.last
            check(take?.kind == .audio && take?.inPoint == 2.5 && abs((take?.outPoint ?? 0) - 4.5) < 0.05 && rec.doc.duration >= 4.5, "recording at playhead")

            let gif = vidDir.appendingPathComponent("a.gif")
            try await exportProject(ex.doc, to: gif, options: ExportOptions(format: .gif), mediaRoot: ex.mediaRoot)
            let gsrc = CGImageSourceCreateWithURL(gif as CFURL, nil)
            check(gsrc.map(CGImageSourceGetCount) == 15, "gif frames at 15 fps (\(gsrc.map(CGImageSourceGetCount) ?? 0))")

            let seq = vidDir.appendingPathComponent("seq")
            try await exportProject(ex.doc, to: seq, options: ExportOptions(format: .png, scale: 0.5), mediaRoot: ex.mediaRoot)
            let files = (try? FileManager.default.contentsOfDirectory(atPath: seq.path).filter { $0.hasSuffix(".png") }) ?? []
            let first = NSBitmapImageRep(data: (try? Data(contentsOf: seq.appendingPathComponent("frame_00001.png"))) ?? Data())
            check(files.count == 24 && first?.pixelsWide == 960, "png sequence (\(files.count) files, \(first?.pixelsWide ?? 0) px)")

            let still = vidDir.appendingPathComponent("still.png")
            try await exportProject(ex.doc, to: still, options: ExportOptions(format: .frame, scale: 2), mediaRoot: ex.mediaRoot)
            check(NSBitmapImageRep(data: (try? Data(contentsOf: still)) ?? Data())?.pixelsWide == 3840, "single frame at 200%")

            let mov = vidDir.appendingPathComponent("alpha.mov")
            try await exportProject(ex.doc, to: mov, options: ExportOptions(format: .prores, transparent: true), mediaRoot: ex.mediaRoot)
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: mov))
            let f0 = try await gen.image(at: .zero).image
            let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(f0, in: CGRect(x: 0, y: -f0.height + 1, width: f0.width, height: f0.height)) // top-left pixel
            check(ctx.data!.assumingMemoryBound(to: UInt8.self)[3] < 10, "prores keeps transparency")

            let m4a = vidDir.appendingPathComponent("a.m4a")
            try await exportProject(ex.doc, to: m4a, options: ExportOptions(format: .m4a), mediaRoot: ex.mediaRoot)
            let md = try await AVURLAsset(url: m4a).load(.duration).seconds
            check(abs(md - 1) < 0.1, "m4a audio only (\(md)s)")
        } catch { check(false, "export formats \(error)") }

        // capcut editing: transitions, crop, blur fill, freeze frame, ripple delete, filters
        var tp = Project()
        var tr1 = Project.newLayer(.rectangle, in: tp)
        tr1.color = RGBA(1, 0, 0); tr1.transitionIn = MotionCore.Transition(kind: .fade, duration: 1)
        tp.layers = [tr1]
        check(pixel(tp, 960, 540, time: 0).r < 10 && pixel(tp, 960, 540, time: 1).r > 200, "fade-in transition")
        tp.layers[0].transitionIn = MotionCore.Transition(kind: .wipeRight, duration: 1)
        check(pixel(tp, 850, 540, time: 0.5).r > 200 && pixel(tp, 1070, 540, time: 0.5).r < 10, "wipe reveals left to right")
        tp.layers[0].transitionIn = nil
        tp.layers[0].tracks[.cropLeft] = Track(0.5)
        check(pixel(tp, 850, 540).r < 10 && pixel(tp, 1070, 540).r > 200, "crop hides the left half")
        do {
            let ce = Editor()
            ce.edit { $0.aspect = .tall; $0.duration = 1 }
            ce.addMedia(try await MediaStore.importMedia(clipURL, into: ce.mediaRoot)) // 16:9 clip in a 9:16 canvas
            ce.edit { d in d.layers[0].blurFill = true }
            check(pixel(ce.doc, 540, 100, time: 0.2, media: ce.mediaRoot).r > 100, "blur fill covers the canvas")
            ce.time = 0.5
            ce.freezeFrame()
            let kinds = ce.doc.layers.map(\.kind)
            check(kinds == [.video, .image, .video] && ce.doc.layers[0].outPoint == 0.5 && ce.doc.layers[1].inPoint == 0.5
                  && abs(ce.doc.layers[2].inPoint - 2.5) < 1e-9 && ce.doc.duration >= 3, "freeze frame (\(kinds))")
            ce.undo()
            check(ce.doc.layers.count == 1, "freeze frame is one undo step")
        } catch { check(false, "capcut media \(error)") }
        let rd = Editor()
        rd.add(.rectangle); rd.add(.ellipse)
        rd.edit { d in d.layers[0].outPoint = 1; d.layers[1].inPoint = 1 }
        rd.selection = rd.doc.layers[0].id
        rd.rippleDeleteSelected()
        check(rd.doc.layers.count == 1 && rd.doc.layers[0].inPoint == 0, "ripple delete closes the gap")
        rd.applyFilter(.vintage)
        check(rd.doc.layers[0].effects.count >= 3, "filter preset adds effects")

        // hitTest: topmost visible layer under the point wins; rotation is respected
        var hit = Project()
        hit.layers = [Project.newLayer(.rectangle, in: hit), Project.newLayer(.ellipse, in: hit)]
        check(layerAt(CGPoint(x: 960, y: 540), in: hit, time: 0) == hit.layers[1].id, "hit picks topmost")
        check(layerAt(CGPoint(x: 10, y: 10), in: hit, time: 0) == nil, "hit misses empty area")
        hit.layers[1].hidden = true
        hit.layers[0].tracks[.rotation] = Track(45)
        check(layerAt(CGPoint(x: 960 + 140, y: 540 + 140), in: hit, time: 0) == nil, "hit respects rotation")
        check(layerAt(CGPoint(x: 960 + 200, y: 540), in: hit, time: 0) == hit.layers[0].id, "hit inside rotated layer")

        // importDownscale
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ponimotion-selftest-\(UUID())")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func png(_ w: Int, _ h: Int) -> URL {
            let url = dir.appendingPathComponent("\(w)x\(h).png")
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            return url
        }
        let big = (try? importImage(png(6000, 4000))).flatMap(NSBitmapImageRep.init(data:))
        check(big?.pixelsWide == 2048 && abs((big?.pixelsHigh ?? 0) - 1365) <= 1, "big image downscaled to 2048")
        let small = (try? importImage(png(500, 500))).flatMap(NSBitmapImageRep.init(data:))
        check(small?.pixelsWide == 500, "small image kept")

        // webImageBytes: any image bytes become PNG; non-images are rejected
        check(imagePNG(NSBitmapImageRep(data: try! Data(contentsOf: png(300, 200)))!.representation(using: .jpeg, properties: [:])!)
              .flatMap(NSBitmapImageRep.init(data:))?.pixelsWide == 300, "jpeg bytes → png")
        check(imagePNG(Data("<html>nope</html>".utf8)) == nil, "html is not an image")
        let page = try? JSONDecoder().decode(WebImage.Page.self, from: Data(#"{"results":[{"id":"a","title":"Kopi","url":"https://x.test/a.jpg","thumbnail":null,"attribution":"by X","license":"by"}]}"#.utf8))
        check(page?.results.first?.url.absoluteString == "https://x.test/a.jpg", "openverse page decodes")

        // aiImageLayers: photo sized to the box (cover for backgrounds, fit otherwise); no photo → rectangle
        let photoJSON = ##"{"summary":"s","duration":3,"background":"#000000","layers":["## +
            ##"{"name":"bg","kind":"image","text":"city night","color":"#ffffff","color2":"#ffffff","fill":"solid","width":1080,"height":1920,"cornerRadius":0,"fontSize":0,"x":540,"y":960,"rotation":0,"scale":1,"opacity":1,"inPoint":0,"outPoint":3,"keyframes":[],"effects":[]},"## +
            ##"{"name":"cup","kind":"image","text":"cup","color":"#ffffff","color2":"#ffffff","fill":"solid","width":400,"height":400,"cornerRadius":0,"fontSize":0,"x":540,"y":960,"rotation":0,"scale":1,"opacity":1,"inPoint":0,"outPoint":3,"keyframes":[],"effects":[]},"## +
            ##"{"name":"gone","kind":"image","text":"x","color":"#ff0000","color2":"#ffffff","fill":"solid","width":200,"height":100,"cornerRadius":0,"fontSize":0,"x":540,"y":960,"rotation":0,"scale":1,"opacity":1,"inPoint":0,"outPoint":3,"keyframes":[],"effects":[]}]}"##
        if let spec = try? JSONDecoder().decode(AISpec.self, from: Data(photoJSON.utf8)) {
            let ai = Editor()
            var tallDoc = Project(); tallDoc.aspect = .tall
            ai.load(tallDoc, url: nil)
            let wide = try! Data(contentsOf: png(300, 200))
            spec.apply(to: ai, replace: true, images: [0: wide, 1: wide])
            let ls = ai.doc.layers
            check(ls.count == 3 && ls[0].kind == .image && ls[0].height == 1920 && ls[0].width == 2880, "ai background photo covers canvas")
            check(ls[1].kind == .image && ls[1].width == 400 && abs(ls[1].height - 266.67) < 0.1, "ai photo fits its box")
            check(ls[2].kind == .rectangle && ls[2].imageData == nil && ls[2].width == 200, "ai photo missing → rectangle")
        } else { check(false, "ai spec with images decodes") }

        // icons: every catalogue name exists; AI icons become vector symbol layers, unknown names a rectangle
        let missing = IconCatalog.sections.flatMap(\.1).filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        check(missing.isEmpty, "icon catalogue names exist: \(missing)")
        if let icons = try? JSONDecoder().decode(AISpec.self, from: Data(##"{"summary":"","duration":3,"background":"#000000","scenes":[],"layers":[{"name":"a","kind":"icon","text":"water.waves","fontSize":0,"x":100,"y":100,"width":200,"height":200,"rotation":0,"scale":1,"opacity":1,"color":"#FF0000","fill":"solid","color2":"#000000","cornerRadius":0,"inPoint":0,"outPoint":3,"keyframes":[],"effects":[]},{"name":"b","kind":"icon","text":"no.such.symbol.xyz","fontSize":0,"x":100,"y":100,"width":200,"height":200,"rotation":0,"scale":1,"opacity":1,"color":"#FF0000","fill":"solid","color2":"#000000","cornerRadius":0,"inPoint":0,"outPoint":3,"keyframes":[],"effects":[]}]}"##.utf8)) {
            let e = Editor()
            icons.apply(to: e, replace: true)
            check(e.doc.layers.map(\.kind) == [.image, .rectangle] && e.doc.layers[0].symbol == "water.waves", "ai icons are symbol layers")
            var d = Project(); d.aspect = .square; d.layers = [e.doc.layers[0]]
            let red = render(d, time: 0)
            d.layers[0].color = RGBA(0, 0, 1)
            check(red.flatMap { r in render(d, time: 0).map { differingPixels(r, $0) } } ?? 0 > 500, "icon colour changes")
        } else { check(false, "icon spec decodes") }

        // storyVoice: macOS speech writes a narration clip offline
        let voiceURL = dir.appendingPathComponent("v.caf")
        do {
            try await Narrator.speak("Pada pagi hari, gempa besar mengguncang Aceh.", to: voiceURL)
            let secs = try await AVURLAsset(url: voiceURL).load(.duration).seconds
            check(secs > 1 && secs < 10, "narration spoken (\(secs)s)")
        } catch { check(false, "narration spoken \(error)") }
        do { // ←/→ and Home while playing jump and keep playing; paused they still step one frame
            let e = Editor()
            e.edit { $0.duration = 20 }; e.showingHome = false; e.time = 5; e.playing = true
            e.step(frames: 1); let a = e.time
            e.step(frames: -10); let b = e.time
            _ = KeyMonitor.handle(keyCode: 115, chars: "", shift: false, editor: e)
            check(a == 6 && b == 1 && e.time == 0 && e.playing, "seek while playing (\(a), \(b), \(e.time), \(e.playing))")
            e.playing = false; e.time = 2; e.step(frames: 1)
            check(abs(e.time - (2 + 1 / e.doc.fps)) < 1e-9, "paused step is one frame")
        }
        // fragmented (DASH) audio, as YouTube downloaders save it: detected, and imported as a seekable file
        let boxes: [(String, Int)] = [("ftyp", 24), ("moov", 40), ("moof", 16)]
        let frag = dir.appendingPathComponent("boxes.mp4"), flat = dir.appendingPathComponent("flat.mp4")
        try? Data(boxes.flatMap { b in withUnsafeBytes(of: UInt32(b.1).bigEndian, Array.init) + Array(b.0.utf8) + Array(repeating: 0, count: b.1 - 8) }).write(to: frag)
        try? Data(boxes.dropLast().flatMap { b in withUnsafeBytes(of: UInt32(b.1).bigEndian, Array.init) + Array(b.0.utf8) + Array(repeating: 0, count: b.1 - 8) }).write(to: flat)
        check(MediaStore.isFragmented(frag) && !MediaStore.isFragmented(flat), "fragmented mp4 detected")
        if let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first(where: FileManager.default.fileExists) { // dev machines only
            let dash = dir.appendingPathComponent("dash.mp3")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: ffmpeg)
            p.arguments = ["-loglevel", "error", "-y", "-f", "lavfi", "-i", "sine=frequency=440:duration=30", "-c:a", "aac", "-f", "mp4",
                           "-movflags", "dash+global_sidx", "-frag_duration", "10000000", dash.path] // 10 s fragments, like the real downloads
            try? p.run(); p.waitUntilExit()
            check(MediaStore.isFragmented(dash), "dash download detected")
            if let m = try? await MediaStore.importMedia(dash, into: dir) {
                let pos = await resumedPosition(m, root: dir)
            print("music resume: played \(pos) s of 0.5")
                check(pos > 0.3 && m.name.hasSuffix(".m4a") && !MediaStore.isFragmented(dir.appendingPathComponent(m.name)),
                      "music resumes past the first fragment (played \(pos)s)")
            } else { check(false, "dash download imports") }
        }
        check(Narrator.voice(for: "Pada pagi hari gempa besar mengguncang Aceh dan sekitarnya")?.language.hasPrefix("id") == true, "indonesian voice picked")

        // geminiVoice: 429 delay and sample rate parse; raw PCM wrapped as WAV imports with the right length
        check(GeminiVoice.retryDelay(#"{"details":[{"retryDelay": "41s"}]}"#) == 41 && GeminiVoice.retryDelay("{}") == nil, "gemini retry delay parsed")
        check(GeminiVoice.rate("audio/L16;codec=pcm;rate=24000") == 24000 && GeminiVoice.rate("audio/L16; rate=16000") == 16000, "gemini sample rate parsed")
        do {
            let wavURL = dir.appendingPathComponent("gemini.wav")
            try GeminiVoice.wav(Data(count: 24000 * 2), rate: 24000).write(to: wavURL) // 1 s of silence
            let m = try await MediaStore.importMedia(wavURL, into: dir)
            check(m.hasAudio && abs(m.duration - 1) < 0.05, "gemini wav imports (\(m.duration)s)")
        } catch { check(false, "gemini wav imports: \(error)") }

        // storyTiming: scene times follow the voiced lengths; captions split the narration
        let voiced = MediaInfo(name: "n.caf", isVideo: false, hasAudio: true, duration: 5.4, size: .zero)
        let lines = [StoryLine(text: "satu dua tiga empat lima enam tujuh delapan", start: 0, length: 6, voice: voiced),
                     StoryLine(text: "sembilan sepuluh", start: 6, length: 2, voice: nil)]
        var storySpec = AISpec(summary: "", duration: 8, background: "#000000", layers: [], scenes: [.init(narration: "a", duration: 4), .init(narration: "b", duration: 4)])
        storySpec.layers = [AISpec.L(name: "x", kind: "icon", text: "heart.fill", color: "#ff0000", color2: "#ffffff", fill: "solid", width: 200, height: 200,
                              cornerRadius: 0, fontSize: 0, x: 500, y: 500, rotation: 0, scale: 1, opacity: 1, inPoint: 4, outPoint: 8,
                              keyframes: [.init(property: "scale", time: 2, value: 1, easing: "linear"), .init(property: "scale", time: 6, value: 2, easing: "linear")],
                              effects: [])]
        let rt = storySpec.retimed(to: lines)
        check(rt.duration == 8 && rt.layers[0].inPoint == 6 && rt.layers[0].outPoint == 8, "story layer moved to its voiced scene")
        check(rt.layers[0].keyframes.map(\.time) == [3, 7], "story keyframes stretched per scene (\(rt.layers[0].keyframes.map(\.time)))")
        let caps = Captions.chunks(lines[0], maxChars: 30)
        check(caps.map(\.text) == ["satu dua tiga empat lima enam", "tujuh delapan"] && caps.first?.start == 0 && caps.last?.end == 6, "captions chunked")
        do { // 3D tilt and extrude really draw (also in export, which uses the same SceneView)
            var d = Project(); d.aspect = .square; d.background = RGBA(0, 0, 0, 1)
            var t = Project.newLayer(.text, in: d); t.text = "3D"; t.fontSize = 300; t.color = RGBA(1, 1, 1)
            d.layers = [t]
            let flat = render(d, time: 0)
            d.layers[0].tracks[.rotationY] = Track(50)
            let tilted = render(d, time: 0)
            d.layers[0].tracks[.rotationY] = nil
            d.layers[0].depth = Depth(amount: 40, angle: 45, color: RGBA(1, 0, 0))
            let extruded = render(d, time: 0)
            check(flat != nil && tilted.map { differingPixels(flat!, $0) } ?? 0 > 500, "3D rotation draws")
            check(flat != nil && extruded.map { differingPixels(flat!, $0) } ?? 0 > 500, "extrude draws")
            check(d.layers[0].depthSteps.count == 40 && Depth(amount: 10, fade: true).amount == 10, "depth steps")
            var fading = d.layers[0]; fading.depth.fade = true
            check(fading.depthSteps.last!.color.a < fading.depthSteps.first!.color.a, "long shadow fades")
        }
        do { // style presets replace the look and never stack glows
            var l = Project.newLayer(.text, in: Project())
            StylePreset.neon.apply(to: &l); StylePreset.neon.apply(to: &l)
            check(l.effects.filter { $0.kind == .glow }.count == 1, "neon preset adds one glow")
            StylePreset.gold3D.apply(to: &l)
            check(l.effects.isEmpty && l.depth.amount > 0 && l.fill.kind == .linear, "gold 3D preset")
            StylePreset.plain.apply(to: &l)
            check(l.depth == Depth() && l.fill == Fill() && !l.textBox.on, "plain resets")
        }
        do { // timeline: selected property keys move together, refuse collisions, re-ease, delete; work area loops
            let e = Editor()
            var d = Project(); d.duration = 5
            var l = Project.newLayer(.rectangle, in: d)
            l.tracks[.x] = Track(0); l.tracks[.x]!.keys[1] = Key(value: 10); l.tracks[.x]!.keys[2] = Key(value: 20)
            l.tracks[.y] = Track(0); l.tracks[.y]!.keys[1] = Key(value: 5)
            d.layers = [l]; e.load(d, url: nil)
            let x1 = Editor.KeyRef(layer: l.id, channel: .prop(.x), time: 1), y1 = Editor.KeyRef(layer: l.id, channel: .prop(.y), time: 1)
            e.selectedKeys = [x1, y1]
            check(!e.moveSelectedKeys(by: 1), "keys never land on an unselected key")
            check(e.moveSelectedKeys(by: 0.5) && e.doc.layers[0].tracks[.x]!.keys[1.5]?.value == 10 && e.doc.layers[0].tracks[.y]!.keys[1.5]?.value == 5
                  && e.doc.layers[0].tracks[.x]!.keys[2] != nil, "selected keys move together")
            e.setEasingOfSelectedKeys(.bounce)
            check(e.doc.layers[0].tracks[.x]!.keys[1.5]?.easing == .bounce && e.doc.layers[0].tracks[.x]!.keys[2]?.easing != .bounce, "easing on selected keys only")
            e.deleteSelectedKeys()
            check(e.doc.layers[0].tracks[.x]!.keys.keys.sorted() == [2] && e.doc.layers[0].tracks[.y]!.keys.isEmpty && e.doc.layers[0].v(.y, 0) == 5,
                  "delete selected keys keeps the value")
            e.undo(); check(e.doc.layers[0].tracks[.y]!.keys[1.5] != nil, "key delete undoes")
            e.selectedKeys = [Editor.KeyRef(layer: l.id, channel: .prop(.x), time: 4)] // stale ref
            check(!e.moveSelectedKeys(by: 0.5), "stale key selection is ignored")
            e.time = 1; e.setWorkArea(start: true); e.time = 3; e.setWorkArea(start: false)
            check(e.doc.workArea == 1...3 && e.doc.playRange == 1...3, "work area from playhead")
            e.toggle(\.solo, layer: l.id); check(e.doc.layers[0].solo, "solo switch")
        }
        do { // AI edit mode: cut a middle part out of a video, close the gap, retitle, speed up, re-animate — one undo step
            let e = Editor()
            var d = Project(); d.duration = 20
            var v = Project.newLayer(.video, in: d); v.media = "clip.mov"; v.mediaDuration = 20; v.inPoint = 0; v.outPoint = 20; v.hasAudio = true
            var t = Project.newLayer(.text, in: d); t.text = "Lama"; t.inPoint = 0; t.outPoint = 20
            d.layers = [v, t]; e.load(d, url: nil)
            let vid = AISpec.shortID(v.id), tid = AISpec.shortID(t.id)
            func ed(_ id: String, _ action: String, at: Double = 0, _ ch: [AISpec.Change] = [], kf: [AISpec.KF] = []) -> AISpec.Edit {
                AISpec.Edit(layer: id, action: action, at: at, changes: ch, keyframes: kf, effects: [])
            }
            let spec = AISpec(summary: "", duration: 17, background: "#000000", layers: [], scenes: [], edits: [
                ed(vid, "split", at: 5), ed(vid + "b", "split", at: 8), ed(vid + "b", "delete"),
                ed(vid.lowercased() + "bb", "update", [AISpec.Change(field: "start", number: 5, text: "")]),
                ed(tid, "update", [AISpec.Change(field: "text", number: 0, text: "Baru"), AISpec.Change(field: "color", number: 0, text: "#FF0000"),
                                   AISpec.Change(field: "transitionIn", number: 0.4, text: "fade")],
                   kf: [AISpec.KF(property: "opacity", time: 0, value: 0, easing: "linear"), AISpec.KF(property: "opacity", time: 1, value: 1, easing: "linear")]),
                ed(vid, "update", [AISpec.Change(field: "speed", number: 2, text: ""), AISpec.Change(field: "bogus", number: 1, text: "")]),
                ed("ZZZZZZ", "delete"),
            ])
            spec.apply(to: e, replace: false, editing: true)
            let vids = e.doc.layers.filter { $0.kind == .video }.sorted { $0.inPoint < $1.inPoint }
            check(vids.count == 2 && vids[0].outPoint == 2.5 && vids[0].speed == 2 && vids[1].inPoint == 5 && vids[1].outPoint == 17
                  && vids[1].sourceIn == 8, "ai edit cuts out 5–8 s and closes the gap (\(vids.map { ($0.inPoint, $0.outPoint, $0.sourceIn) }))")
            let tx = e.doc.layers.first { $0.kind == .text }
            check(tx?.text == "Baru" && tx?.color == RGBA(1, 0, 0) && tx?.transitionIn?.kind == .fade && tx?.tracks[.opacity]?.keys.count == 2,
                  "ai edit updates text, colour, transition, keyframes")
            check(e.doc.duration == 17 && e.doc.layers.count == 3, "ai edit sets duration, skips unknown ids")
            e.undo(); check(e.doc.layers.count == 2 && e.doc.layers[1].text == "Lama" && e.doc.duration == 20, "ai edit is one undo step")
            check(AIClient.userMessage("x", doc: d, replace: false, editing: true).contains("id \(vid)")
                  && AIClient.system(for: d, editing: true).contains("EDIT MODE") && AIClient.system(for: d).contains("Leave `edits` empty"),
                  "edit mode prompt lists layer ids")
        }
        do { // letter animation: draws letters apart mid-way, and lands where plain text sits
            var d = Project(); d.aspect = .square; d.background = RGBA(0, 0, 0, 1)
            var t = Project.newLayer(.text, in: d); t.text = "Halo Dunia"; t.fontSize = 160; t.color = RGBA(1, 1, 1); t.inPoint = 0; t.outPoint = 5
            d.layers = [t]
            let plain = render(d, time: 3)
            d.layers[0].letterAnim = LetterAnimation(kind: .rise, stagger: 0.08, duration: 0.5)
            let mid = render(d, time: 0.3), end = render(d, time: 3)
            let moving = plain.flatMap { p in mid.map { differingPixels(p, $0) } } ?? 0, landed = plain.flatMap { p in end.map { differingPixels(p, $0) } } ?? -1
            check(moving > 2000, "letter animation moves letters (\(moving) px)")
            // edges differ by sub-pixel anti-aliasing only; a real misplacement would differ about as much as mid-animation
            check(landed >= 0 && landed * 4 < moving, "animated letters land on the plain layout (\(landed) vs \(moving) px)")
        }
        check(AIClient.system(for: Project(), story: true).contains("Skill: infographic") &&
              !AIClient.system(for: Project()).contains("Skill: infographic"), "infographic skill only in story mode")
        check(AIClient.system(for: Project()).contains("Skill: motion design"), "motion skill in animation mode")
        if Skills.override(story: true) == nil { // a user's copy of the built-in replaces it (skipped if the user already has one)
            let u = Skills.folder.appendingPathComponent("infografis.md")
            try? FileManager.default.createDirectory(at: Skills.folder, withIntermediateDirectories: true)
            try? "MY-INFOGRAPHIC-RULES".write(to: u, atomically: true, encoding: .utf8)
            let p = Skills.prompt(story: true)
            check(p.contains("MY-INFOGRAPHIC-RULES") && !p.contains("Skill: infographic") && !Skills.prompt(story: false).contains("MY-INFOGRAPHIC")
                  && !Skills.files().contains(u), "infografis.md overrides the built-in skill in story mode only")
            try? FileManager.default.removeItem(at: u)
        }
        do { // new look fields reach the layer; old replies without them still decode
            let json = ##"{"summary":"","duration":3,"background":"#000000","scenes":[],"edits":[],"layers":[{"name":"t","kind":"text","text":"Halo","fontSize":120,"x":500,"y":500,"width":0,"height":0,"rotation":0,"scale":1,"opacity":1,"color":"#FFFFFF","fill":"solid","color2":"#000000","cornerRadius":0,"inPoint":0,"outPoint":3,"keyframes":[{"property":"volume","time":0,"value":5,"easing":"linear"}],"effects":[],"style":"gold3D","font":"Futura","strokeColor":"#000000","depthColor":"#FF0000","blend":"screen","transitionIn":"fade","transitionOut":"none","strokeWidth":3,"depth":25,"gradientAngle":0,"sides":5,"letterSpacing":4,"transitionDuration":0.8,"textBox":true,"letterAnimation":"pop","letterOrder":"center"}]}"##
            if let spec = try? JSONDecoder().decode(AISpec.self, from: Data(json.utf8)) {
                let e = Editor(); spec.apply(to: e, replace: true)
                let l = e.doc.layers.first
                check(l?.fill.kind == .linear && l?.depth.amount == 25 && l?.depth.color == RGBA(1, 0, 0) && l?.stroke.width == 3
                      && l?.fontName == (AISpec.fonts.contains("Futura") ? "Futura" : nil) && l?.textBox.on == true && l?.tracking == 4
                      && l?.blend == .screen && l?.letterAnim.kind == .pop && l?.letterAnim.order == .center && l?.transitionIn?.duration == 0.8 && l?.transitionOut == nil && l?.v(.volume, 0) == 1,
                      "ai look fields applied and clamped")
            } else { check(false, "ai spec with look fields decodes") }
            let schemaKeys = ((AISpec.schema["properties"] as? [String: Any])?["layers"] as? [String: Any]).flatMap { ($0["items"] as? [String: Any])?["required"] as? [String] } ?? []
            check(schemaKeys.contains("style") && schemaKeys.contains("depth") && schemaKeys.contains("font") && schemaKeys.contains("stickerStyle") && schemaKeys.contains("cutout"), "schema asks for the look fields")
        }
        do { // importing a skill copies only .md files into the Skills folder, and it then reaches the prompt
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("skill-\(UUID())")
            try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            let md = tmp.appendingPathComponent("selftest-\(UUID()).md"), txt = tmp.appendingPathComponent("x.txt")
            try? "ZEBRA-RULE".write(to: md, atomically: true, encoding: .utf8)
            try? "no".write(to: txt, atomically: true, encoding: .utf8)
            let n = Skills.add([md, txt])
            check(n == 1 && Skills.prompt(story: false).contains("ZEBRA-RULE"), "skill import")
            try? FileManager.default.removeItem(at: Skills.folder.appendingPathComponent(md.lastPathComponent))
            try? FileManager.default.removeItem(at: tmp)
        }
        let se = Editor()
        var seDoc = Project(); seDoc.aspect = .tall
        se.load(seDoc, url: nil)
        rt.apply(to: se, replace: true, story: lines)
        let widest = se.doc.layers.filter { $0.kind == .text }.map(\.naturalSize.width).max() ?? 0
        check(widest < se.doc.width * 0.95, "captions fit a tall canvas (\(widest))")
        let kinds = se.doc.layers.map(\.kind)
        check(kinds == [.image, .audio, .text, .text, .text] && se.doc.layers[1].media == "n.caf" && se.doc.layers[4].inPoint == 6,
              "story adds icon, narration, captions (\(kinds))")
        se.undo(); check(se.doc.layers.isEmpty, "story is one undoable step")

        // effectShowcaseVisible: every effect's preview visibly changes the sample
        if let plain = render(EffectPreviews.sample(nil), time: 0.4) {
            for k in EffectKind.allCases where k != .wiggle {
                let changed = render(EffectPreviews.sample(k), time: 0.4).map { differingPixels(plain, $0) } ?? 0
                check(changed > 150, "effect preview shows \(k.rawValue) (\(changed) px changed)")
            }
        }
        // effectIsolate: only the layer (and its group) is shown in the live preview
        var iso = Project()
        let ia = Project.newLayer(.rectangle, in: iso), ib = Project.newLayer(.ellipse, in: iso)
        iso.layers = [ia, ib]; iso.layers[1].solo = true
        let isolated = EffectPreviews.isolate(iso, ia.id, adding: .glow)
        check(isolated.visibleLayers(at: 0).map(\.id) == [ia.id] && isolated.layers[0].effects.map(\.kind) == [.glow], "effect preview isolates layer")

        // exportEmpty: 2.5 s at 24 fps, no layers
        var empty = Project()
        empty.aspect = .square; empty.fps = 24; empty.duration = 2.5
        let emptyURL = dir.appendingPathComponent("empty.mp4")
        do {
            try await exportMP4(empty, to: emptyURL)
            let asset = AVURLAsset(url: emptyURL)
            let dur = try await asset.load(.duration).seconds
            let size = try await asset.loadTracks(withMediaType: .video).first?.load(.naturalSize)
            check(abs(dur - 2.5) <= 1 / 24 + 0.001, "empty export duration \(dur)")
            check(size == CGSize(width: 1080, height: 1080), "empty export size")
        } catch { check(false, "empty export threw \(error)") }

        // exportOneLayer: progress reaches 1
        var one = Project()
        one.fps = 24; one.duration = 1
        one.layers = [Project.newLayer(.rectangle, in: one)]
        one.layers[0].tracks[.x]!.keys = [0: Key(value: 0), 1: Key(value: 1920)]
        var last = 0.0
        let oneURL = dir.appendingPathComponent("one.mp4")
        do {
            try await exportMP4(one, to: oneURL) { last = $0 }
            let bytes = (try? FileManager.default.attributesOfItem(atPath: oneURL.path)[.size] as? Int) ?? 0
            check(bytes > 0 && last == 1, "one-layer export (\(bytes) bytes, progress \(last))")
        } catch { check(false, "one-layer export threw \(error)") }

        // exportUpright: a red square in the top-left corner stays top-left in the video
        var corner = Project()
        corner.fps = 24; corner.duration = 0.5
        var sq = Project.newLayer(.rectangle, in: corner)
        sq.color = RGBA(1, 0, 0)
        sq.tracks[.x] = Track(150); sq.tracks[.y] = Track(150)
        corner.layers = [sq]
        let cornerURL = dir.appendingPathComponent("corner.mp4")
        do {
            try await exportMP4(corner, to: cornerURL)
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: cornerURL))
            let frame = try await gen.image(at: .zero).image
            let ctx = CGContext(data: nil, width: frame.width, height: frame.height, bitsPerComponent: 8, bytesPerRow: frame.width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(frame, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
            let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
            func red(_ x: Int, _ y: Int) -> Bool { let o = (y * frame.width + x) * 4; return px[o] > 180 && px[o + 1] < 80 }
            check(red(150, 150) && !red(150, frame.height - 150), "export is upright")
        } catch { check(false, "corner export threw \(error)") }

        // saveOpenRoundTrip
        let fileURL = dir.appendingPathComponent("p.ponimotion")
        do {
            try save(one, to: fileURL)
            check(try open(fileURL) == one, "save/open round trip")
        } catch { check(false, "save/open threw \(error)") }
        let garbage = dir.appendingPathComponent("garbage.ponimotion")
        try? Data("bukan project".utf8).write(to: garbage)
        check((try? open(garbage)) == nil, "open garbage throws")

        // stickers: catalogue parses, lookups find people and objects, URLs point at the right files; AI stickers become pictures
        check(Stickers.items.count > 1500 && Stickers.items.allSatisfy { !$0.name.isEmpty && !$0.base.contains(" ") }, "sticker catalogue parses")
        check(Stickers.find("MAN FIREFIGHTER")?.name == "Man firefighter" && Stickers.find("firefighter") != nil && Stickers.find("zzqx") == nil, "sticker lookup")
        if let ff = Stickers.find("Man firefighter"), let house = Stickers.find("House") {
            check(Stickers.url(ff, .clay).absoluteString.hasSuffix("/assets/Man%20firefighter/Default/3D/man_firefighter_3d_default.png")
                  && Stickers.url(house, .line).absoluteString.hasSuffix("/assets/House/High%20Contrast/house_high_contrast.svg"), "sticker urls")
        }
        do {
            let json = ##"{"summary":"","duration":3,"background":"#000000","scenes":[],"edits":[],"layers":[{"name":"s","kind":"sticker","stickerStyle":"cartoon","cutout":false,"text":"Cat","fontSize":0,"x":500,"y":500,"width":300,"height":300,"rotation":0,"scale":1,"opacity":1,"color":"#FFFFFF","fill":"solid","color2":"#000000","cornerRadius":0,"inPoint":0,"outPoint":3,"keyframes":[],"effects":[{"kind":"hop","params":[]}]}]}"##
            if let spec = try? JSONDecoder().decode(AISpec.self, from: Data(json.utf8)) {
                let e = Editor(); spec.apply(to: e, replace: true, images: [0: try! Data(contentsOf: png(200, 100))])
                let l = e.doc.layers.first
                check(l?.kind == .image && l?.imageData != nil && l?.width == 300 && l?.effects.first?.kind == .hop, "ai sticker becomes a picture with idle motion")
            } else { check(false, "ai sticker spec decodes") }
        }

        // trend styles: clay inflates, isometric leaves animation alone
        var styled = Project.newLayer(.rectangle, in: Project())
        styled.tracks[.rotation] = Track(0); styled.tracks[.rotation]!.keys = [0: Key(value: 0), 1: Key(value: 90)]
        StylePreset.isometric.apply(to: &styled)
        check(styled.v(.rotation, 1) == 90 && styled.v(.skewX, 0) == 30 && styled.depth.amount > 0, "isometric keeps rotation keys")
        StylePreset.clay.apply(to: &styled)
        check(styled.effects.map(\.kind) == [.puffy, .dropShadow] && styled.depth.amount == 0, "clay replaces the previous look")

        // puffyIsLitFromTopLeft: the inflated look is brighter on the top-left slope than the bottom-right one
        var puff = Project()
        puff.background = RGBA(0, 0, 0)
        var blob = Project.newLayer(.ellipse, in: puff)
        blob.width = 600; blob.height = 600; blob.color = RGBA(0.5, 0.5, 0.5)
        blob.effects = [Effect(kind: .puffy)]
        puff.layers = [blob]
        let lit = pixel(puff, 960 - 260, 540), shade = pixel(puff, 960 + 260, 540)
        check(lit.r > shade.r + 40 && pixel(puff, 960, 540).r > 100, "puffy shades a slope (\(lit.r) vs \(shade.r))")

        // three: the sample character renders through three.js, moves over time, reaches the canvas and exports; bad code reports
        var stage = Project()
        var guy = Project.newLayer(.three, in: stage)
        guy.code = WebFrames.sample; guy.width = 800; guy.height = 800
        stage.layers = [guy]
        let t0 = Date()
        await WebFrames.prepare(stage, at: 0); await WebFrames.prepare(stage, at: 0.5)
        print("three frame: \(Int(Date().timeIntervalSince(t0) * 500)) ms", WebFrames.error(guy.id) ?? "")
        let cx = Int(stage.width / 2), cy = Int(stage.height / 2)
        let shirt = pixel(stage, cx, cy), outside = pixel(stage, cx - 390, cy - 390)
        check(WebFrames.error(guy.id) == nil && shirt.b > 150 && shirt.b > shirt.r + 40 && outside == (0, 0, 0), "3D character on the canvas \(shirt) \(outside)")
        if let a = render(stage, time: 0), let b = render(stage, time: 0.5) { check(differingPixels(a, b) > 500, "3D character moves") }
        let still = FileManager.default.temporaryDirectory.appendingPathComponent("ponimotion-three-\(UUID()).png")
        var shot = ExportOptions(); shot.format = .frame; shot.frameTime = 1.3
        do {
            try await exportProject(stage, to: still, options: shot, mediaRoot: nil)
            let cg = NSImage(contentsOf: still)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            var stageAt = stage; stageAt.layers[0].hidden = true
            check(cg.map { differingPixels($0, render(stageAt, time: 1.3)!) > 5000 } ?? false, "exported frame has the 3D layer")
        } catch { check(false, "3D frame export: \(error)") }
        try? FileManager.default.removeItem(at: still)
        stage.layers[0].code = "return t => { nothing.x = t }"
        await WebFrames.prepare(stage, at: 0)
        check(WebFrames.error(guy.id)?.contains("nothing") == true, "3D code errors are reported")
        do {
            let json = ##"{"summary":"","duration":3,"background":"#000000","scenes":[],"edits":[],"layers":[{"name":"b","kind":"three","text":"const m = new THREE.Mesh(new THREE.BoxGeometry(1,1,1), mat(0xff0000)); scene.add(m); return t => { m.rotation.y = t; };","fontSize":0,"x":500,"y":500,"width":600,"height":500,"rotation":0,"scale":1,"opacity":1,"color":"#FFFFFF","fill":"solid","color2":"#000000","cornerRadius":0,"inPoint":0,"outPoint":3,"keyframes":[],"effects":[]},{"name":"e","kind":"three","text":" ","fontSize":0,"x":500,"y":500,"width":600,"height":500,"rotation":0,"scale":1,"opacity":1,"color":"#FFFFFF","fill":"solid","color2":"#000000","cornerRadius":0,"inPoint":0,"outPoint":3,"keyframes":[],"effects":[]}]}"##
            if let spec = try? JSONDecoder().decode(AISpec.self, from: Data(json.utf8)) {
                let e = Editor(); spec.apply(to: e, replace: true)
                let ls = e.doc.layers
                check(ls.count == 2 && ls[0].kind == .three && ls[0].code?.contains("BoxGeometry") == true && ls[0].width == 600 && ls[1].kind == .rectangle,
                      "ai 3D layer keeps its code; empty code falls back to a box")
            } else { check(false, "ai 3D spec decodes") }
        }

        // html: CSS keyframes are seeked to the layer's time, update(t) runs, errors report, the sample chart animates, AI keeps the code
        do {
            var page = Project()
            var h = Project.newLayer(.html, in: page)
            h.width = 400; h.height = 200
            h.code = """
                <style>#r { position: absolute; left: 0; top: 0; width: 200px; height: 200px; background: #f00; animation: go 2s linear both; }
                @keyframes go { to { transform: translateX(200px); } } #g { position: absolute; left: 380px; top: 180px; width: 20px; height: 20px; background: #0f0; }</style>
                <div id="r"></div><div id="g"></div><script>function update(t) { document.getElementById('g').style.opacity = t > 1 ? 1 : 0; }</script>
                """
            page.layers = [h]
            let cx = Int(page.width / 2), cy = Int(page.height / 2)
            await WebFrames.prepare(page, at: 0)
            let leftAt0 = pixel(page, cx - 100, cy), rightAt0 = pixel(page, cx + 100, cy), greenAt0 = pixel(page, cx + 190, cy + 90)
            await WebFrames.prepare(page, at: 2)
            let leftAt2 = pixel(page, cx - 100, cy, time: 2), rightAt2 = pixel(page, cx + 100, cy, time: 2), greenAt2 = pixel(page, cx + 190, cy + 90, time: 2)
            check(WebFrames.error(h.id) == nil && leftAt0.r > 200 && rightAt0 == (0, 0, 0) && leftAt2 == (0, 0, 0) && rightAt2.r > 200,
                  "html keyframes follow the timeline \(leftAt0) \(rightAt0) \(leftAt2) \(rightAt2) \(WebFrames.error(h.id) ?? "")")
            check(greenAt0 == (0, 0, 0) && greenAt2.g > 200, "html update(t) runs \(greenAt0) \(greenAt2)")
            page.layers[0].code = "<script>function update(t) { nothing.x = t }</script>"
            await WebFrames.prepare(page, at: 0)
            check(WebFrames.error(h.id)?.contains("nothing") == true, "html errors are reported")
            page.layers[0].code = WebFrames.htmlSample; page.layers[0].width = 900; page.layers[0].height = 620
            let t1 = Date()
            await WebFrames.prepare(page, at: 0); await WebFrames.prepare(page, at: 3)
            print("html frame: \(Int(Date().timeIntervalSince(t1) * 500)) ms")
            if let a = render(page, time: 0), let b = render(page, time: 3) {
                check(WebFrames.error(h.id) == nil && differingPixels(a, b) > 20000, "html sample chart animates \(differingPixels(a, b))")
            }
            let json = ##"{"summary":"","duration":3,"background":"#000000","scenes":[],"edits":[],"layers":[{"name":"c","kind":"html","text":"<div class=bar></div>","fontSize":0,"x":500,"y":500,"width":1000,"height":700,"rotation":0,"scale":1,"opacity":1,"color":"#FFFFFF","fill":"solid","color2":"#000000","cornerRadius":0,"inPoint":0,"outPoint":3,"keyframes":[],"effects":[]}]}"##
            if let spec = try? JSONDecoder().decode(AISpec.self, from: Data(json.utf8)) {
                let e = Editor(); spec.apply(to: e, replace: true)
                check(e.doc.layers.first?.kind == .html && e.doc.layers.first?.code == "<div class=bar></div>" && e.doc.layers.first?.width == 1000, "ai html layer keeps its code")
            } else { check(false, "ai html spec decodes") }
        }

        do { // anchor point: moving it keeps the box in place; rotating then turns it about the new pivot (top-left corner)
            let e = Editor()
            e.edit { d in d.background = RGBA(0, 0, 0, 1); var r = Project.newLayer(.rectangle, in: d); r.color = RGBA(1, 0, 0); d.layers = [r] }
            let id = e.doc.layers[0].id, cx = Int(e.doc.width / 2), cy = Int(e.doc.height / 2)
            e.selection = id
            e.setAnchor(0, 0, layer: id)
            let stays = pixel(e.doc, cx - 100, cy - 100).r > 200 && pixel(e.doc, cx + 200, cy + 200).r == 0 // red only if it did not jump to (cx, cy)
            e.setValue(.rotation, 90, layer: id)
            let swung = pixel(e.doc, cx - 225, cy - 75).r > 200 && pixel(e.doc, cx + 75, cy + 75).r == 0
            check(stays && swung, "anchor point moves the pivot, not the layer (\(stays), \(swung))")
        }

        failures.forEach { print("FAIL: \($0)") }
        print(failures.isEmpty ? "selftest ok" : "selftest failed")
        return failures.isEmpty
    }

    private static func differingPixels(_ a: CGImage, _ b: CGImage) -> Int {
        guard a.width == b.width, a.height == b.height else { return Int.max }
        func bytes(_ i: CGImage) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: i.width * i.height * 4)
            let ctx = CGContext(data: &px, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
            return px
        }
        let x = bytes(a), y = bytes(b)
        return stride(from: 0, to: x.count, by: 4).filter { i in (0..<4).contains { abs(Int(x[i + $0]) - Int(y[i + $0])) > 24 } }.count
    }

    private static func render(_ doc: Project, time: Double) -> CGImage? {
        let r = ImageRenderer(content: SceneView(doc: doc, time: time))
        r.scale = 1
        return r.cgImage
    }

    private static func pixel(_ doc: Project, _ x: Int, _ y: Int, time: Double = 0, media: URL? = nil) -> (r: Int, g: Int, b: Int) {
        let r = ImageRenderer(content: SceneView(doc: doc, time: time, mediaRoot: media))
        r.scale = 1
        guard let cg = r.cgImage, let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return (0, 0, 0) }
        ctx.draw(cg, in: CGRect(x: -x, y: y - cg.height + 1, width: cg.width, height: cg.height))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (Int(p[0]), Int(p[1]), Int(p[2]))
    }

    /// x positions of white pixels along one row.
    private static func rowWhite(_ doc: Project, y: Int) -> [Int] {
        guard let cg = render(doc, time: 0), let ctx = CGContext(data: nil, width: cg.width, height: 1, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return [] }
        ctx.draw(cg, in: CGRect(x: 0, y: y - cg.height + 1, width: cg.width, height: cg.height))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<cg.width).filter { p[$0 * 4] > 200 && p[$0 * 4 + 1] > 200 }
    }

    /// A 440 Hz sine, mono, for audio tests.
    static func makeTone(_ url: URL, seconds: Double) throws {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: fmt.settings)
        let n = AVAudioFrameCount(44100 * seconds)
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n)!
        buf.frameLength = n
        for i in 0..<Int(n) { buf.floatChannelData![0][i] = Float(sin(Double(i) * 2 * .pi * 440 / 44100) * 0.8) }
        try file.write(from: buf)
    }

    /// 1 s test clip: red for the first half, blue for the second, 30 fps H.264.
    static func makeTestVideo(_ url: URL, seconds: Double, size: CGSize) async throws {
        let w = Int(size.width), h = Int(size.height)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        let n = Int(seconds * 30)
        for i in 0..<n {
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32ARGB, nil, &pb)
            CVPixelBufferLockBaseAddress(pb!, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb!), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb!),
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
            ctx.setFillColor(i < n / 2 ? CGColor(red: 1, green: 0, blue: 0, alpha: 1) : CGColor(red: 0, green: 0, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            CVPixelBufferUnlockBaseAddress(pb!, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            ad.append(pb!, withPresentationTime: CMTime(value: Int64(i), timescale: 30))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: Int64(n), timescale: 30))
        await writer.finishWriting()
    }

    private static func isRed(_ doc: Project, _ x: Int, _ y: Int) -> Bool {
        let r = ImageRenderer(content: SceneView(doc: doc, time: 0))
        r.scale = 1
        guard let cg = r.cgImage, let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        ctx.draw(cg, in: CGRect(x: -x, y: y - cg.height + 1, width: cg.width, height: cg.height))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return p[0] > 200 && p[1] < 50
    }
}

extension Selftest {
    /// Plays an audio clip from 14 s, as after a pause, then returns how far it plays on by itself in half a second.
    @MainActor static func resumedPosition(_ m: MediaInfo, root: URL) async -> Double {
        var d = Project()
        var a = Project.newLayer(.audio, in: d)
        a.media = m.name; a.mediaDuration = m.duration; a.hasAudio = true; a.outPoint = 20
        d.layers = [a]
        AudioPreview.stop()
        let start = Date.now
        while Date.now.timeIntervalSince(start) < 1 {
            AudioPreview.tick(d, time: 14 + Date.now.timeIntervalSince(start) * 0.5, root: root)
            try? await Task.sleep(for: .milliseconds(16))
        }
        defer { AudioPreview.stop() }
        let before = AudioPreview.position(a.id) ?? 0 // seeks alone move this, so also check it keeps playing on its own
        try? await Task.sleep(for: .milliseconds(500))
        return (AudioPreview.position(a.id) ?? 0) - before
    }
}
