import SwiftUI
import AppKit
import MetalKit

/// "Accent drift": a slow, 8×8 Bayer-dithered warp in a tint of the accent, drawn behind the toolbar
/// and sidebar. Ported from Paper Shaders' Dithering (warp shape), https://github.com/paper-design/shaders
/// (Apache-2.0, © Paper Design). Animated on the GPU while the window is visible and the app is active;
/// otherwise, or with Reduce Motion / Low Power Mode / animation off, it shows one still frame.
struct DitherBackground: View {
    var accentHex: String
    var animate: Bool
    @Environment(\.colorScheme) private var scheme

    /// How far the ink moves from the chrome colour toward the accent. Sidebar text stays legible up to ~0.12.
    static let strength: CGFloat = 0.12

    var body: some View {
        let colors = DitherRenderer.Colors(scheme: scheme, accentHex: accentHex)
        Group {
            // Debug snapshots render views to bitmaps, which can't see Metal layers: use the still image there.
            if animate && ProcessInfo.processInfo.environment["INKWELL_SNAPSHOT"] == nil {
                DitherMetalView(colors: colors)
            } else {
                DitherStill(colors: colors)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Renderer

final class DitherRenderer {
    struct Colors: Equatable {
        var back: SIMD4<Float>
        var front: SIMD4<Float>

        init(scheme: ColorScheme, accentHex: String) {
            let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!
            let chrome = Self.resolve(Theme.chrome, appearance)
            let accent = Self.resolve(Theme.accent(accentHex), appearance)
            let f = Float(DitherBackground.strength)
            back = chrome
            front = chrome + (accent - chrome) * f
            front.w = 1
        }

        private static func resolve(_ c: Color, _ ap: NSAppearance) -> SIMD4<Float> {
            var out = SIMD4<Float>(0, 0, 0, 1)
            ap.performAsCurrentDrawingAppearance {
                if let s = NSColor(c).usingColorSpace(.sRGB) {
                    out = SIMD4(Float(s.redComponent), Float(s.greenComponent), Float(s.blueComponent), 1)
                }
            }
            return out
        }
    }

    /// Matches the preset: `frame` 4200 ms, `speed` 0.15.
    static let startTime: Float = 4.2
    static let speed: Float = 0.15

    static let shared = DitherRenderer()
    let device: MTLDevice?
    private let queue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?

    private init() {
        let device = MTLCreateSystemDefaultDevice()
        self.device = device
        queue = device?.makeCommandQueue()
        pipeline = device.flatMap { d in
            guard let lib = try? d.makeLibrary(source: Self.source, options: nil) else { return nil }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: "dither_vertex")
            desc.fragmentFunction = lib.makeFunction(name: "dither_fragment")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try? d.makeRenderPipelineState(descriptor: desc)
        }
    }

    private struct Uniforms {
        var a: SIMD4<Float>   // resolution.x, resolution.y, time, pixel size (px)
        var b: SIMD4<Float>   // scale, pixel ratio, -, -
        var back: SIMD4<Float>
        var front: SIMD4<Float>
    }

    func encode(_ enc: MTLRenderCommandEncoder, size: CGSize, pixelRatio: CGFloat, time: Float, colors: Colors) {
        guard let pipeline else { return }
        var u = Uniforms(a: SIMD4(Float(size.width), Float(size.height), time, Float(2 * pixelRatio)),
                         b: SIMD4(0.6, Float(pixelRatio), 0, 0), back: colors.back, front: colors.front)
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    func draw(in view: MTKView, time: Float, colors: Colors) {
        guard let queue, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer(), let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        encode(enc, size: view.drawableSize, pixelRatio: view.window?.backingScaleFactor ?? 2, time: time, colors: colors)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    /// One frame rendered off screen (still mode and snapshots).
    func image(size: CGSize, pixelRatio: CGFloat, time: Float, colors: Colors) -> CGImage? {
        let w = Int(size.width * pixelRatio), h = Int(size.height * pixelRatio)
        guard w > 0, h > 0, let device, let queue else { return nil }
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]
        td.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: td), let cmd = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = tex
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encode(enc, size: CGSize(width: w, height: h), pixelRatio: pixelRatio, time: time, colors: colors)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct VOut { float4 pos [[position]]; };

    vertex VOut dither_vertex(uint vid [[vertex_id]]) {
        float2 p[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
        VOut o; o.pos = float4(p[vid], 0.0, 1.0); return o;
    }

    struct Uniforms { float4 a; float4 b; float4 back; float4 front; };

    constant int bayer8[64] = {
        0, 32, 8, 40, 2, 34, 10, 42,   48, 16, 56, 24, 50, 18, 58, 26,
        12, 44, 4, 36, 14, 46, 6, 38,  60, 28, 52, 20, 62, 30, 54, 22,
        3, 35, 11, 43, 1, 33, 9, 41,   51, 19, 59, 27, 49, 17, 57, 25,
        15, 47, 7, 39, 13, 45, 5, 37,  63, 31, 55, 23, 61, 29, 53, 21
    };

    fragment float4 dither_fragment(VOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 res = u.a.xy;
        float t = 0.5 * u.a.z;
        float pxSize = u.a.w;
        float scale = u.b.x, ratio = u.b.y;

        // Same grid as the original: cells of pxSize device pixels, centred on the canvas, y up.
        float2 frag = float2(in.pos.x, res.y - in.pos.y);
        float2 pxUV = (frag - 0.5 * res) / pxSize;
        float2 cell = (floor(pxUV) + 0.5) * pxSize;

        // Warp shape in points, as Paper's pattern sizing does with fit "none".
        float2 uv = (cell / ratio / scale + 0.5) * 0.003;
        for (float i = 1.0; i < 6.0; i += 1.0) {
            uv.x += 0.6 / i * cos(i * 2.5 * uv.y + t);
            uv.y += 0.6 / i * cos(i * 1.5 * uv.x + t);
        }
        float shape = 0.15 / max(0.001, abs(sin(t - uv.y - uv.x)));
        shape = smoothstep(0.02, 1.0, shape);

        int2 pos = int2(fract(pxUV / 8.0) * 8.0);
        float d = float(bayer8[pos.y * 8 + pos.x]) / 64.0 - 0.5;
        float ink = step(0.5, shape + d);
        return float4(mix(u.back.rgb, u.front.rgb, ink), 1.0);
    }
    """
}

// MARK: - Animated

private struct DitherMetalView: NSViewRepresentable {
    var colors: DitherRenderer.Colors
    func makeNSView(context: Context) -> DitherMTKView { DitherMTKView(colors: colors) }
    func updateNSView(_ v: DitherMTKView, context: Context) {
        if v.colors != colors { v.colors = colors; v.needsDisplay = true }
    }
}

final class DitherMTKView: MTKView, MTKViewDelegate {
    var colors: DitherRenderer.Colors
    /// Animation time advances only while running, so pausing and resuming doesn't jump.
    private var time = DitherRenderer.startTime
    private var lastTick: CFTimeInterval?
    private var observers: [NSObjectProtocol] = []

    init(colors: DitherRenderer.Colors) {
        self.colors = colors
        super.init(frame: .zero, device: DitherRenderer.shared.device)
        colorPixelFormat = .bgra8Unorm
        (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        // The pattern drifts slowly; 20 fps is smooth for it and keeps the GPU mostly idle.
        preferredFramesPerSecond = 20
        enableSetNeedsDisplay = true
        isPaused = true
        delegate = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var mouseDownCanMoveWindow: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        guard let window else { isPaused = true; return }
        let nc = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     Notification.Name.NSProcessInfoPowerStateDidChange] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateRunning() }
            })
        }
        observers.append(nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateRunning() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateRunning() }
        })
        updateRunning()
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) } }

    private func updateRunning() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        let run = visible && NSApp.isActive
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
        lastTick = nil
        isPaused = !run
        enableSetNeedsDisplay = !run
        needsDisplay = true
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsDisplay = true }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        if !isPaused, let last = lastTick { time += Float(now - last) * DitherRenderer.speed }
        lastTick = isPaused ? nil : now
        DitherRenderer.shared.draw(in: self, time: time, colors: colors)
    }
}

// MARK: - Still

private struct DitherStill: View {
    var colors: DitherRenderer.Colors
    @State private var image: CGImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let image { Image(decorative: image, scale: displayScale).resizable().interpolation(.none) }
            }
            .task(id: Key(size: geo.size, colors: colors, scale: displayScale)) {
                // Re-render after a live resize settles rather than on every frame of it.
                if image != nil { try? await Task.sleep(for: .milliseconds(120)) }
                guard !Task.isCancelled else { return }
                image = DitherRenderer.shared.image(size: geo.size, pixelRatio: displayScale, time: DitherRenderer.startTime, colors: colors)
            }
        }
    }

    private struct Key: Equatable { var size: CGSize; var colors: DitherRenderer.Colors; var scale: CGFloat }
}
