import AppKit
import Metal
import Strata
import StrataCore
import simd

/// Every sort of fight in every age that has it, one after another, each as the saver shows it: eight moments on the map, and of four of them what the aircraft's camera and its thermal
/// sight see. For each a file of what is said, and when.
func tour() {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    try? FileManager.default.createDirectory(atPath: a.file, withIntermediateDirectories: true)
    let out = target(a.size)
    for action in Action.allCases where (a.action ?? action) == action { for era in action.ready where (a.era ?? era) == era {
        guard let t = Theatre(gpu: gpu, seed: a.seed, aspect: Double(a.size.x) / Double(a.size.y), wish: Wish(era: era, action: action, armies: action == .battle ? a.armies : nil), league: a.league, overrides: a.set, curtain: true) else { continue }
        var shots: [Optic: [(String, [UInt8])]] = [:], said: [String] = [], known = Set<String>()
        func listen() {
            for l in t.fight.telling?.lines.sorted(by: { ($0.born, $0.row) < ($1.born, $1.row) }) ?? [] where known.insert("\(l.side) \(l.words) \(l.born)").inserted {
                said.append(String(format: "%6.1f s  side %d  %@%@", l.born, l.side, checked(l.words, l.side, t.fight.labels), l.struck == nil ? "" : "  (struck out)"))
            }
        }
        for (k, s) in moments(action).enumerated() {
            // What is said is wiped off again: it has to be read on the way.
            var way = Double(t.fight.n) / Double(Battle.rate)
            while way < s, t.fight.victor == nil { way = min(way + 1, s); t.run(to: way); listen() }
            let when = String(format: "%.0f s", t.fight.seconds)
            for optic in a.optic == .strategic ? Optic.allCases : [a.optic] where optic == .strategic || k % 2 == 1 {
                t.optic = optic
                t.picture(at: s, into: out, lead: optic == .strategic ? 30 : 2)
                shots[optic, default: []].append((when, pixels(out)))
            }
            if t.fight.victor != nil { break }
        }
        let name = "\(a.file)/\(action.rawValue)_\(era.rawValue)"
        for (optic, all) in shots { for page in 0..<(all.count + 3) / 4 { sheet(Array(all[(page * 4)..<min(page * 4 + 4, all.count)]), "\(name)_\(optic.rawValue)\(optic == .strategic ? "_\(page + 1)" : "").png") } }
        try? (["\(era.title), \(action.title), seed \(a.seed)"] + said).joined(separator: "\n").write(toFile: name + ".txt", atomically: true, encoding: .utf8)
        print("\(action.rawValue) \(era.rawValue): \(shots.values.map(\.count).max() ?? 0) moments, \(said.count) lines said" + (t.fight.victor.map { ", won by side \($0)" } ?? ""))
    } }
}
/// Seconds of the fight at which there is something to see.
private func moments(_ action: Action) -> [Double] {
    switch action {
    case .battle: return [15, 80, 135, 160, 172, 186, 204, 230]
    case .siege: return [25, 80, 108, 112, 118, 128, 142, 160]
    case .trenches: return [4, 14, 24, 32, 40, 50, 62, 78]
    case .streets: return [3, 7, 11, 16, 22, 30, 40, 55]
    case .sea: return [15, 35, 50, 65, 80, 100, 125, 160]
    case .raid, .rescue: return [25, 60, 95, 112, 122, 135, 155, 180]
    }
}
/// Four pictures on one, each with its time.
private func sheet(_ all: [(String, [UInt8])], _ path: String) {
    let w = a.size.x, h = a.size.y, rows = all.count > 2 ? 2 : 1
    var px = [UInt8](repeating: 0, count: w * 2 * h * rows * 4)
    for (k, (_, one)) in all.enumerated() { for y in 0..<h {
        let to = ((k / 2 * h + y) * w * 2 + k % 2 * w) * 4
        px.replaceSubrange(to..<to + w * 4, with: one[y * w * 4..<(y + 1) * w * 4])
    } }
    let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    px.withUnsafeMutableBytes { raw in
        guard let c = CGContext(data: raw.baseAddress, width: w * 2, height: h * rows, bitsPerComponent: 8, bytesPerRow: w * 8, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info.rawValue) else { return }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        for (k, (when, _)) in all.enumerated() {
            let p = NSPoint(x: k % 2 * w + 8, y: h * (rows - k / 2) - 34), look: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 24), .foregroundColor: NSColor.white, .backgroundColor: NSColor.black]
            (" " + when + " " as NSString).draw(at: p, withAttributes: look)
        }
        NSGraphicsContext.current = nil
    }
    png(px, SIMD2(w * 2, h * rows), path)
}
