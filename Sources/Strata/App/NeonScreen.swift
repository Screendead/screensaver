import AppKit
import MetalKit
import StrataCore

/// The screen under a view whose numbers read as linear Display P3, so that the neons are the screen's own primaries and go above white where it can.
final class NeonScreen {
    /// The most light anything gives off, in whites: BRIGHTEST in Shaders/Common/Light.metal, and in Shaders/Powder/Develop.metal.
    private static let brightest: CGFloat = 4
    private let bright: Bool
    /// How many times white it could show at the last frame.
    private(set) var last: Float = 1

    /// Makes `view` ready for it: every pixel of `screen`, written to by kernels.
    init(_ view: MTKView, _ screen: NSScreen) {
        bright = screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1
        view.colorPixelFormat = bright ? .rgba16Float : .bgra8Unorm
        view.colorspace = CGColorSpace(name: bright ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.displayP3)
        (view.layer as? CAMetalLayer)?.wantsExtendedDynamicRangeContent = bright
        view.framebufferOnly = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: view.bounds.width * screen.backingScaleFactor, height: view.bounds.height * screen.backingScaleFactor)
    }

    /// How many times white it can show now. The system opens the room over the first second, and closes it when the screen is turned up.
    func headroom(_ view: MTKView) -> Float {
        if bright { last = Float(min(max(view.window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1, 1), NeonScreen.brightest)) }
        return last
    }
}

extension MTLCommandQueue {
    /// Waits for every frame already committed.
    func drain() {
        guard let cb = makeCommandBuffer() else { return }
        cb.commit()
        cb.waitUntilCompleted()
    }
}

extension Snapshot {
    /// A picture kernels write and the CPU reads, in Display P3.
    static func sheet(_ device: MTLDevice, _ size: SIMD2<Int>) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size.x, height: size.y, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite, .renderTarget]
        d.storageMode = .shared
        return device.makeTexture(descriptor: d)!
    }
    /// Saves what the S key asked for, once `cb` has drawn it.
    static func save(_ shot: MTLTexture, after cb: MTLCommandBuffer, to path: String) {
        cb.addCompletedHandler { _ in
            DispatchQueue.global(qos: .utility).async { BugLog.note("screenshot \(save(shot, to: path, space: CGColorSpace.displayP3) ? "saved" : "failed"): \(path)") }
        }
    }
}
