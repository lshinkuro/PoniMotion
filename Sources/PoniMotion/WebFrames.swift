import AppKit
import WebKit
import MotionCore

/// Layers drawn by code in hidden web views (no network, no files: the pages' content security policy blocks every load):
/// three.js scenes, and HTML/CSS animations seeked frame by frame (the HyperFrames idea). Each frame is a transparent image
/// at the layer's size and a pure function of layer time, so preview, scrubbing and export agree.
@MainActor enum WebFrames {
    /// Bumped when a preview frame arrives, so the canvas draws it.
    @Observable final class Tick { var n = 0 }
    static let tick = Tick()
    private static var errors: [UUID: String] = [:]
    static func error(_ id: UUID) -> String? { _ = tick.n; return errors[id] }

    private struct Key: Hashable { let kind: LayerKind, code: String, w: Int, h: Int, frame: Int }
    private static var cache: [Key: CGImage] = [:], order: [Key] = [], bytes = 0
    private static let budget = 400 << 20
    private static var latest: [UUID: CGImage] = [:] // shown while the wanted frame renders
    private static var wanted: [UUID: (Key, Double)] = [:], busy: Set<UUID> = []

    private static func key(_ l: Layer, _ doc: Project, _ t: Double) -> (Key, Double) {
        let f = Int(((t - l.inPoint) * doc.fps).rounded())
        // shortcut: rendered at 1× layer size even for 2× exports; pass the export scale through if 3D looks soft there
        return (Key(kind: l.kind, code: l.code ?? "", w: max(Int(l.width), 1), h: max(Int(l.height), 1), frame: f), Double(f) / doc.fps)
    }

    /// The frame for `t` if rendered; otherwise starts rendering it and returns the layer's last frame meanwhile.
    static func frame(_ l: Layer, doc: Project, at t: Double) -> CGImage? {
        _ = tick.n
        let (k, lt) = key(l, doc, t)
        if let hit = cache[k] { latest[l.id] = hit; return hit }
        wanted[l.id] = (k, lt)
        pump(l.id)
        return latest[l.id]
    }

    private static func pump(_ id: UUID) {
        guard !busy.contains(id), let (k, lt) = wanted.removeValue(forKey: id) else { return }
        busy.insert(id)
        Task {
            await render(k, lt, id)
            busy.remove(id)
            tick.n += 1
            pump(id)
        }
    }

    /// Renders every code layer visible at `t` before an export frame is drawn.
    static func prepare(_ doc: Project, at t: Double) async {
        for l in doc.layers where (l.kind == .three || l.kind == .html) && l.isVisible(at: t) {
            let (k, lt) = key(l, doc, t)
            if cache[k] == nil { await render(k, lt, l.id) }
        }
    }

    private static func render(_ k: Key, _ t: Double, _ id: UUID) async {
        guard cache[k] == nil else { return }
        do {
            let img: CGImage
            if k.kind == .html {
                guard let i = try await htmlFrame(k, t, id) else { return }
                img = i
            } else {
                let web = try await page()
                let r = try await web.callAsyncJavaScript("return draw(code, w, h, t)", arguments: ["code": k.code, "w": k.w, "h": k.h, "t": t], contentWorld: .page)
                guard let s = r as? String, s.hasPrefix("data:"), let d = Data(base64Encoded: String(s.drop { $0 != "," }.dropFirst())),
                      let src = CGImageSourceCreateWithData(d as CFData, nil), let i = CGImageSourceCreateImageAtIndex(src, 0, nil)
                else { errors[id] = (r as? String) ?? tr("3D gagal dirender."); return }
                img = i
            }
            errors[id] = nil
            cache[k] = img; order.append(k); bytes += img.bytesPerRow * img.height
            while bytes > budget, !order.isEmpty {
                if let old = cache.removeValue(forKey: order.removeFirst()) { bytes -= old.bytesPerRow * old.height }
            }
            latest[id] = img
        } catch { errors[id] = error.localizedDescription }
    }

    // MARK: HTML

    /// One page per HTML layer, reloaded when its code or size changes.
    private static var pages: [UUID: (key: String, web: WKWebView, loader: Loader)] = [:]

    private static func htmlFrame(_ k: Key, _ t: Double, _ id: UUID) async throws -> CGImage? {
        let pk = "\(k.w)x\(k.h)|" + k.code
        if pages[id]?.key != pk {
            let web = pages[id]?.web ?? WKWebView()
            web.setValue(false, forKey: "drawsBackground") // transparent around the content
            web.frame = CGRect(x: 0, y: 0, width: k.w, height: k.h)
            let loader = Loader()
            web.navigationDelegate = loader
            pages[id] = nil
            try await withCheckedThrowingContinuation { c in
                loader.done = c
                web.loadHTMLString(htmlPage.replacingOccurrences(of: "/*SIZE*/", with: "width:\(k.w)px;height:\(k.h)px")
                    .replacingOccurrences(of: "<!--CODE-->", with: k.code), baseURL: nil)
            }
            pages[id] = (pk, web, loader)
        }
        let web = pages[id]!.web
        let err = try await web.callAsyncJavaScript("return __seek(t)", arguments: ["t": t], contentWorld: .page) as? String ?? ""
        if !err.isEmpty { errors[id] = err; return nil }
        let cfg = WKSnapshotConfiguration()
        cfg.afterScreenUpdates = true
        guard let snap = try await web.takeSnapshot(configuration: cfg).cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: k.w, height: k.h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { errors[id] = tr("Animasi gagal dirender."); return nil }
        // the snapshot is at screen scale (2× on Retina); keep 1× like the 3D frames so the cache holds more of them
        ctx.interpolationQuality = .high
        ctx.draw(snap, in: CGRect(x: 0, y: 0, width: k.w, height: k.h))
        return ctx.makeImage()
    }

    /// The layer's HTML goes in the body at its exact pixel size. Every animation is paused and seeked to t, then the
    /// optional global `update(t)` runs (counters, anything computed); real-time things (transitions, timers) are ignored.
    private static let htmlPage = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:; font-src data:">
        <style>html,body{margin:0;padding:0;background:transparent;overflow:hidden;position:relative;/*SIZE*/;
        font-family:-apple-system,'Helvetica Neue',sans-serif;-webkit-font-smoothing:antialiased}</style>
        <script>let __err = ''; addEventListener('error', e => { __err = String(e.message || e) });</script>
        </head><body><!--CODE--><script>
        function __seek(t) {
          try {
            document.getAnimations().forEach(a => { a.pause(); a.currentTime = t * 1000 });
            if (typeof update === 'function') update(t);
          } catch (e) { __err = String(e) }
          return __err;
        }
        </script></body></html>
        """

    /// A bar chart that rises in, grows its bars and counts up: the starting point of a new animation layer.
    nonisolated static let htmlSample = """
        <style>
          .wrap { position: absolute; inset: 0; padding: 48px; color: #fff; }
          h1 { margin: 0 0 8px; font-size: 52px; font-weight: 800; letter-spacing: -1.5px; animation: rise .9s cubic-bezier(.16,1,.3,1) both; }
          p { margin: 0 0 36px; font-size: 22px; opacity: .7; animation: rise .9s .15s cubic-bezier(.16,1,.3,1) both; }
          .row { display: flex; align-items: center; gap: 18px; margin: 22px 0; animation: rise .8s cubic-bezier(.16,1,.3,1) both;
                 animation-delay: calc(.35s + var(--i) * .12s); }
          .label { width: 130px; font-size: 24px; font-weight: 600; }
          .track { flex: 1; height: 46px; border-radius: 23px; background: rgba(255,255,255,.12); overflow: hidden; }
          .bar { height: 100%; border-radius: 23px; background: linear-gradient(90deg, #4f8ef7, #a66bff); transform-origin: left;
                 animation: grow 1.6s cubic-bezier(.16,1,.3,1) both; animation-delay: calc(.6s + var(--i) * .12s); }
          .val { width: 96px; text-align: right; font-size: 32px; font-weight: 800; font-variant-numeric: tabular-nums; }
          @keyframes rise { from { opacity: 0; transform: translateY(36px); } }
          @keyframes grow { from { transform: scaleX(0); } }
        </style>
        <div class="wrap">
          <h1>Pengguna internet</h1>
          <p>Persentase penduduk, 2024</p>
          <div class="row" style="--i:0"><div class="label">Jakarta</div><div class="track"><div class="bar" style="width:92%"></div></div><div class="val" data-v="92">0%</div></div>
          <div class="row" style="--i:1"><div class="label">Bandung</div><div class="track"><div class="bar" style="width:84%"></div></div><div class="val" data-v="84">0%</div></div>
          <div class="row" style="--i:2"><div class="label">Surabaya</div><div class="track"><div class="bar" style="width:79%"></div></div><div class="val" data-v="79">0%</div></div>
          <div class="row" style="--i:3"><div class="label">Makassar</div><div class="track"><div class="bar" style="width:68%"></div></div><div class="val" data-v="68">0%</div></div>
        </div>
        <script>
          const vals = [...document.querySelectorAll('.val')];
          function update(t) { // numbers count up in step with their bars
            vals.forEach((el, i) => {
              const p = Math.min(Math.max((t - .6 - i * .12) / 1.6, 0), 1);
              el.textContent = Math.round((1 - Math.pow(1 - p, 4)) * el.dataset.v) + '%';
            });
          }
        </script>
        """

    // MARK: three.js page

    private static var web: WKWebView?, loading: Task<WKWebView, Error>?
    private final class Loader: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Error>?
        func webView(_ w: WKWebView, didFinish _: WKNavigation!) { done?.resume(); done = nil }
        func webView(_ w: WKWebView, didFail _: WKNavigation!, withError e: Error) { done?.resume(throwing: e); done = nil }
    }
    private static let loader = Loader()

    private static func page() async throws -> WKWebView {
        if let web { return web }
        if let loading { return try await loading.value }
        let t = Task { () throws -> WKWebView in
            guard let url = libraryURL, let lib = try? String(contentsOf: url) else { throw CocoaError(.fileNoSuchFile) }
            let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 16, height: 16))
            w.navigationDelegate = loader
            try await withCheckedThrowingContinuation { c in
                loader.done = c
                w.loadHTMLString(html.replacingOccurrences(of: "/*THREE*/", with: lib), baseURL: nil)
            }
            web = w
            return w
        }
        loading = t
        defer { loading = nil }
        return try await t.value
    }

    /// three.min.js (r159, MIT): in the app's Resources, or the repo's Resources when run from .build/debug.
    private static var libraryURL: URL? {
        Bundle.main.url(forResource: "three.min", withExtension: "js") ?? (1...5).lazy
            .map { n in (0..<n).reduce(Bundle.main.executableURL!) { u, _ in u.deletingLastPathComponent() }.appendingPathComponent("Resources/three.min.js") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The user code runs as `function(THREE, scene, camera, renderer, mat)` and returns `t => { … }`.
    private static let html = """
        <html><head><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'"></head>
        <body style="margin:0"><script>/*THREE*/</script><script>
        const renderer = new THREE.WebGLRenderer({alpha: true, antialias: true, preserveDrawingBuffer: true});
        renderer.setClearColor(0, 0); renderer.setPixelRatio(1);
        renderer.shadowMap.enabled = true; renderer.shadowMap.type = THREE.PCFSoftShadowMap;
        renderer.outputColorSpace = THREE.SRGBColorSpace;
        let key = null, update = null, scene = null, camera = null;
        const mat = (color, o) => new THREE.MeshStandardMaterial(Object.assign({color, roughness: 0.6, metalness: 0}, o || {}));
        function setup(code, w, h) {
          renderer.setSize(w, h, false);
          scene = new THREE.Scene();
          camera = new THREE.PerspectiveCamera(35, w / h, 0.1, 1000);
          camera.position.set(0, 1.6, 6.2); camera.lookAt(0, 1.5, 0);
          scene.add(new THREE.HemisphereLight(0xffffff, 0x8888aa, 1.4));
          const sun = new THREE.DirectionalLight(0xffffff, 2.2);
          sun.position.set(3, 6, 5); sun.castShadow = true; sun.shadow.mapSize.set(2048, 2048);
          Object.assign(sun.shadow.camera, {left: -8, right: 8, top: 8, bottom: -8}); sun.shadow.radius = 6;
          scene.add(sun);
          const ground = new THREE.Mesh(new THREE.PlaneGeometry(40, 40), new THREE.ShadowMaterial({opacity: 0.18}));
          ground.rotation.x = -Math.PI / 2; ground.receiveShadow = true; ground.name = 'ground'; scene.add(ground);
          update = new Function('THREE', 'scene', 'camera', 'renderer', 'mat', code)(THREE, scene, camera, renderer, mat);
          if (typeof update !== 'function') update = () => {};
          scene.traverse(o => { if (o.isMesh && o.name !== 'ground') o.castShadow = true; });
        }
        function draw(code, w, h, t) {
          try {
            const k = code + '|' + w + 'x' + h;
            if (k !== key) { key = null; setup(code, w, h); key = k; }
            update(t);
            renderer.render(scene, camera);
            return renderer.domElement.toDataURL('image/png');
          } catch (e) { key = null; return String(e); }
        }
        </script></body></html>
        """

    /// A clay character that breathes, blinks, looks around and waves: the starting point of a new 3D layer.
    nonisolated static let sample = """
        const skin = mat(0xffcfa8), shirt = mat(0x4f8ef7), dark = mat(0x2b2b33);
        const body = new THREE.Mesh(new THREE.CapsuleGeometry(0.62, 0.7, 12, 32), shirt);
        body.position.y = 1.15; scene.add(body);
        const head = new THREE.Group(); head.position.y = 2.35; scene.add(head);
        head.add(new THREE.Mesh(new THREE.SphereGeometry(0.58, 48, 32), skin));
        const eyes = [-0.2, 0.2].map(x => { const e = new THREE.Mesh(new THREE.SphereGeometry(0.075, 20, 16), dark); e.position.set(x, 0.08, 0.53); head.add(e); return e; });
        const smile = new THREE.Mesh(new THREE.TorusGeometry(0.16, 0.03, 12, 32, Math.PI), dark);
        smile.position.set(0, -0.14, 0.53); smile.rotation.z = Math.PI; head.add(smile);
        const arm = side => {
          const pivot = new THREE.Group(); pivot.position.set(side * 0.7, 1.75, 0); scene.add(pivot);
          const a = new THREE.Mesh(new THREE.CapsuleGeometry(0.17, 0.6, 8, 16), shirt); a.position.y = -0.45; pivot.add(a);
          const hand = new THREE.Mesh(new THREE.SphereGeometry(0.19, 24, 16), skin); hand.position.y = -0.9; pivot.add(hand);
          return pivot;
        };
        const left = arm(-1), right = arm(1);
        [-0.28, 0.28].forEach(x => { const l = new THREE.Mesh(new THREE.CapsuleGeometry(0.2, 0.35, 8, 16), dark); l.position.set(x, 0.38, 0); scene.add(l); });
        return t => {
          const breathe = Math.sin(t * 2.2) * 0.03;
          body.scale.set(1 + breathe, 1 - breathe, 1 + breathe);
          head.position.y = 2.35 + breathe * 2;
          head.rotation.y = Math.sin(t * 0.8) * 0.35; head.rotation.z = Math.sin(t * 1.3) * 0.06;
          eyes.forEach(e => e.scale.y = (t % 3.2) < 0.12 ? 0.15 : 1);
          right.rotation.z = 2.5 + Math.sin(t * 7) * 0.35;
          left.rotation.z = -0.15 + Math.sin(t * 2.2) * 0.05;
        };
        """
}
