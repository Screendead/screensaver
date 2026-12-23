import Metal
import simd

// What the microscope tool logs of a culture. Nothing here is read back into one.

extension Lab {
    /// A texture's texels.
    package func read<T>(_ t: MTLTexture, as zero: T) -> [T] {
        let row = t.width * MemoryLayout<T>.stride, b = buffer(row * t.height, shared: true)
        let cb = queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.copy(from: t, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: t.width, height: t.height, depth: 1),
               to: b, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * t.height)
        return finish(cb, e, b, t.width * t.height)
    }
    func read<T>(_ from: MTLBuffer, _ count: Int, as zero: T) -> [T] {
        let b = buffer(count * MemoryLayout<T>.stride, shared: true)
        let cb = queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.copy(from: from, sourceOffset: 0, to: b, destinationOffset: 0, size: b.length)
        return finish(cb, e, b, count)
    }
    func write<T>(_ values: [T], to: MTLBuffer) {
        let b = values.withUnsafeBytes { gpu.device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! }
        let cb = queue.makeCommandBuffer()!, e = cb.makeBlitCommandEncoder()!
        e.copy(from: b, sourceOffset: 0, to: to, destinationOffset: 0, size: b.length)
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
    }
    private func finish<T>(_ cb: MTLCommandBuffer, _ e: MTLBlitCommandEncoder, _ b: MTLBuffer, _ count: Int) -> [T] {
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return Array(UnsafeBufferPointer(start: b.contents().bindMemory(to: T.self, capacity: count), count: count))
    }
}

extension NeuralCulture {
    func census() -> [(String, Double)] {
        lab.now(count)
        let held = lab.read(held, NeuralCulture.slots, as: UInt32()), n = held.dropFirst().filter { $0 > 0 }.map(Double.init), all = n.reduce(0, +)
        if let d = descends { return [("descendants", held.indices.dropFirst().filter { d[$0] }.reduce(0) { $0 + Double(held[$1]) } / max(all, 1))] }
        let table = lab.read(genomes, NeuralCulture.slots * NeuralCulture.genes, as: Float())
        func mean(_ gene: Int) -> Double { held.indices.dropFirst().reduce(0) { $0 + Double(held[$1]) * Double(table[$1 * NeuralCulture.genes + gene]) } / max(all, 1) }
        let m = lab.read(matter[0], as: SIMD4<Float>()), s = lab.read(mind, as: SIMD2<Float16>())
        var firing = 0, inside = 0
        for i in m.indices where m[i].x + m[i].y + m[i].z > 0.35 { inside += 1; if s[i].x > 0.3 { firing += 1 } }
        // How many equally common kinds would be this diverse (Simpson's index).
        func alike(_ v: [Double]) -> Double { let t = v.reduce(0, +); return t > 0 ? 1 / v.map { ($0 / t) * ($0 / t) }.reduce(0, +) : 0 }
        // The colours, twelve round the loop, in the world and in an ordinary view of it (six windows, by the life in each).
        let who = lab.read(ident[0], as: UInt32()), g = lab.grid
        var windows = [[Double]](repeating: [Double](repeating: 0, count: 12), count: 6)
        for i in stride(from: 0, to: who.count, by: 5) where who[i] != 0 {
            windows[i % g.x * 3 / g.x + 3 * (i / g.x * 2 / g.y)][(Int(who[i] >> 13) * 12) >> 19] += 1
        }
        let life = windows.map { $0.reduce(0, +) }, world = (0..<12).map { c in windows.reduce(0) { $0 + $1[c] } }
        let view = zip(windows, life).reduce(0) { $0 + alike($1.0) * $1.1 } / max(life.reduce(0, +), 1)
        return [("strains", Double(n.count)), ("alike", alike(n)), ("colours", alike(world)), ("in view", view),
                ("firing", Double(firing) / Double(max(inside, 1))), ("appetite", exp(mean(NeuralCulture.appetite))),
                ("dense", mean(NeuralCulture.make + 1)), ("hears", mean(NeuralCulture.hears))]
    }

    /// The test that selection is real: evolve for a while, then start the dish again with the commonest strains of the end and
    /// of the first minutes in equal numbers of drops, and mutation off. census() then gives the share the later ones hold.
    func stageDuel(after seconds: Double) {
        let each = 40, genes = NeuralCulture.genes
        var n = 0
        func commonest(at t: Double) -> [ArraySlice<Float>] {
            while n < Int(t * 60) { lab.now { p in for _ in 0..<16 { tick(p, n); n += 1 } } }
            lab.now(count)
            let held = lab.read(held, NeuralCulture.slots, as: UInt32()), table = lab.read(genomes, NeuralCulture.slots * genes, as: Float())
            return held.indices.dropFirst().sorted { held[$0] > held[$1] }.prefix(each).map { table[($0 * genes)..<(($0 + 1) * genes)] }
        }
        let early = commonest(at: 120), late = commonest(at: seconds)
        descends = (0..<NeuralCulture.slots).map { $0 % 2 == 0 }
        lab.write((0..<NeuralCulture.slots).flatMap { ($0 % 2 == 0 ? late : early)[($0 / 2) % each] }, to: genomes)
        rules.mutation = 0
        rules.seed &+= 1000
        lab.now(sow)
    }
}

extension DividingCulture {
    /// Mean and spread of each gene over living matter.
    func census() -> [(String, Double)] {
        let v = lab.read(chem[0], as: SIMD4<Float>()), g = lab.read(gene[0], as: SIMD4<Float>())
        var w = 0.0, m = SIMD4<Double>(), s = SIMD4<Double>()
        for i in v.indices where v[i].y > 0.1 {
            let k = Double(v[i].y), x = SIMD4<Double>(g[i])
            w += k; m += x * k; s += x * x * k
        }
        guard w > 0 else { return [("extinct", 1)] }
        m /= w
        s = s / w - m * m
        func sd(_ i: Int) -> Double { max(s[i], 0).squareRoot() }
        return [("copy", m.x), ("±", sd(0)), ("girth", m.y), ("±", sd(1)), ("flee", m.w), ("±", sd(3))]
    }
}

extension SoupCulture {
    func census() -> [(String, Double)] {
        lab.now(count)
        let held = lab.read(held, SoupCulture.slots, as: UInt32()).map(Double.init), all = max(held.dropFirst().reduce(0, +), 1)
        let table = lab.read(strains, SoupCulture.slots * SoupCulture.genes, as: Float())
        func mean(_ gene: Int) -> Double { held.indices.dropFirst().reduce(0) { held[$1] > 0 ? $0 + held[$1] * Double(table[$1 * SoupCulture.genes + gene]) : $0 } / all }
        var colours = [Double](repeating: 0, count: 12)
        for i in held.indices.dropFirst() where held[i] > 0 { colours[min(Int(table[i * SoupCulture.genes + SoupCulture.badge] * 12), 11)] += held[i] }
        func alike(_ v: [Double]) -> Double { 1 / max(v.map { ($0 / all) * ($0 / all) }.reduce(0, +), 1e-9) }
        // How much thicker than all over free matter lies at its thickest, and molecules in the fullest cell.
        let loose = lab.read(scent[0], as: SIMD4<Float>()).map(\.w), first = lab.read(start, Int(laws.cellsX * laws.cellsY) + 1, as: UInt32())
        let cloud = Double(loose.max()!) * Double(loose.count) / loose.reduce(0) { $0 + Double($1) }, full = zip(first, first.dropFirst()).map { $1 - $0 }.max()!
        return [("free", held[0] / (held[0] + all)), ("cloud", cloud), ("full", Double(full)), ("strains", Double(held.dropFirst().filter { $0 > 0 }.count)), ("alike", alike(Array(held.dropFirst()))),
                ("colours", alike(colours)), ("haste", mean(SoupCulture.haste)), ("bite", mean(SoupCulture.bite))]
    }
}
