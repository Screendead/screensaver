import CryptoKit
import Foundation
import Metal
import simd
import StrataCore

/// A world put away: all that its next tick starts from. Taken up by the same build it grows on exactly as if it had never been away.
package struct Kept: Codable {
    var build: String, slide: Slide, seed: UInt32, tick: Int, grid: SIMD2<Int>
    /// What the culture holds outside the GPU, and each of its `living` parts, compressed.
    var aside: Data, parts: [Data]

    init(build: String, slide: Slide, seed: UInt32, tick: Int, grid: SIMD2<Int>, aside: Data, parts: [Data]) {
        (self.build, self.slide, self.seed, self.tick, self.grid, self.aside, self.parts) = (build, slide, seed, tick, grid, aside, parts)
    }
    package init?(_ data: Data) {
        guard let k = try? PropertyListDecoder().decode(Kept.self, from: data) else { return nil }
        self = k
    }
    package var data: Data? {
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        return try? e.encode(self)
    }
}

extension GPU {
    /// The shaders these are: a world is taken up only under the rules it began with.
    static func build(of library: URL) -> String { ((try? Data(contentsOf: library)).map { SHA256.hash(data: $0) }?.map { String(format: "%02x", $0) }.joined()) ?? "" }
}

extension Lab {
    private func size(_ r: MTLResource) -> (row: Int, all: Int) {
        guard let t = r as? MTLTexture else { return (0, (r as! MTLBuffer).length) }
        let texel: Int
        switch t.pixelFormat {
        case .rgba32Float: texel = 16
        case .rgba16Float: texel = 8
        case .r32Uint, .rg16Float: texel = 4
        default: fatalError("no size known for \(t.pixelFormat)")
        }
        return (t.width * texel, t.width * texel * t.height)
    }
    /// Copies between the parts, end to end, and a buffer the CPU can read.
    private func copy(_ parts: [MTLResource], _ all: MTLBuffer, out: Bool) {
        let cb = queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        var at = 0
        for p in parts {
            let s = size(p)
            if let t = p as? MTLTexture {
                let whole = MTLSize(width: t.width, height: t.height, depth: 1)
                if out {
                    e.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: whole, to: all, destinationOffset: at, destinationBytesPerRow: s.row, destinationBytesPerImage: s.all)
                } else {
                    e.copy(from: all, sourceOffset: at, sourceBytesPerRow: s.row, sourceBytesPerImage: s.all, sourceSize: whole, to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
                }
            } else if let b = p as? MTLBuffer {
                if out { e.copy(from: b, sourceOffset: 0, to: all, destinationOffset: at, size: s.all) } else { e.copy(from: all, sourceOffset: at, to: b, destinationOffset: 0, size: s.all) }
            }
            at += s.all
        }
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
    }

    func pack(_ parts: [MTLResource]) -> [Data]? {
        let sizes = parts.map { size($0).all }, all = buffer(sizes.reduce(0, +), shared: true)
        copy(parts, all, out: true)
        var packed = [Data?](repeating: nil, count: parts.count)
        packed.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: sizes.count) { i in
                let raw = NSData(bytesNoCopy: all.contents() + sizes[..<i].reduce(0, +), length: sizes[i], freeWhenDone: false)
                out[i] = (try? raw.compressed(using: .lz4)) as Data?
            }
        }
        return packed.contains(nil) ? nil : packed.compactMap { $0 }
    }
    /// False, and nothing changed, if they are not these parts.
    func unpack(_ packed: [Data], into parts: [MTLResource]) -> Bool {
        let sizes = parts.map { size($0).all }
        guard packed.count == sizes.count else { return false }
        let all = buffer(sizes.reduce(0, +), shared: true)
        var fits = [Bool](repeating: false, count: sizes.count)
        fits.withUnsafeMutableBufferPointer { fits in
            nonisolated(unsafe) let fits = fits
            DispatchQueue.concurrentPerform(iterations: sizes.count) { i in
                guard let raw = try? (packed[i] as NSData).decompressed(using: .lz4), raw.length == sizes[i] else { return }
                raw.getBytes(all.contents() + sizes[..<i].reduce(0, +), length: sizes[i])
                fits[i] = true
            }
        }
        guard !fits.contains(false) else { return false }
        copy(parts, all, out: false)
        return true
    }
}
