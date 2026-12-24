import AppKit
import Metal
import Strata
import StrataCore
import simd

// Every craft there is, named, by age.

let rows: [(String, [Craft])] = [
    ("Muscle", [.chariot, .elephant, .wagon, .ram, .siegeTower, .ladder, .ballista, .onager, .trebuchet, .bombard, .fieldGun, .mortar]),
    ("Wheels and tracks", [.rhomboid, .lightTank, .mediumTank, .heavyTank, .halftrack, .truck, .howitzer, .flak, .jeep, .car]),
    ("Later ones", [.battleTank, .cagedTank, .selfPropelledGun, .troopCarrier, .fightingVehicle, .rocketTruck, .missileTruck, .robot, .bus]),
    ("Wings", [.balloon, .biplane, .fighter, .diveBomber, .transport, .heavyBomber, .jet, .strikeJet, .strategicBomber]),
    ("Rotors and drones", [.gunship, .liftHelicopter, .spyDrone, .quadcopter, .loiterer, .missile]),
    ("Sail and oar", [.galley, .longship, .cog, .galleon, .frigate, .shipOfTheLine, .dinghy, .landingCraft, .seaDrone, .torpedoBoat]),
    ("Steel", [.dreadnought, .battleship, .cruiser, .destroyer, .submarine]),
    ("Later steel", [.carrier, .supercarrier, .missileDestroyer, .corvette]),
]

/// Where each stands, at what scale; and its name. `t`: seconds, for those that move.
private func plan(_ t: Float, _ width: Float) -> (pieces: [Piece], names: [(String, SIMD2<Float>)], height: Float) {
    let named = a.scene.split(separator: ",").compactMap { s in Craft.allCases.first { "\($0)" == s } }, chosen = named.isEmpty ? rows : [("", named)]
    var pieces: [Piece] = [], names: [(String, SIMD2<Float>)] = [], y: Float = 0, k = 0
    for (_, all) in chosen {
        // As large as the row allows, but small ones not much larger than life beside the large.
        let most = all.map { max($0.size.x, $0.size.y) }.max()!, shown = all.map { pow(max($0.size.x, $0.size.y) / most, a.set["even"] ?? 0.45) }, room = width * 0.97 / shown.reduce(0) { $0 + $1 + 0.12 }
        let size = min(room, a.set["most"] ?? 400)
        var x = (width - size * shown.reduce(0) { $0 + $1 + 0.12 }) / 2
        let tall = zip(all, shown).map { c, s in a.set["turn"] != nil ? size * s : max(size * s * (c.size.y / max(c.size.x, c.size.y)) * 1.25, 12) }.max()!
        for (c, s) in zip(all, shown) {
            let w = size * (s + 0.12), scale = size * s / max(c.size.x, c.size.y), turn = (a.set["turn"] ?? 0) + t * (a.set["spin"] ?? 0), head = SIMD2(cos(turn), sin(turn))
            let swing = turn + (a.set["aim"] ?? 0) + (a.set["sweep"] ?? 0) * sin(t * 0.9)
            var p = Piece(c, side: a.set["side"].map { Int($0) } ?? k % 8, at: [x + w / 2, y + tall / 2], head: head, aim: SIMD2(cos(swing), sin(swing)), lift: (a.set["lift"] ?? 0) * scale, scale: scale)
            (p.heat, p.beat, p.harm, p.flags) = (a.set["heat"] ?? 0.5, (a.set["at"] ?? 0) + t * (a.set["beat"] ?? 1), min(max((a.set["harm"] ?? 0) + t * (a.set["dies"] ?? 0), 0), 1), UInt32(k))
            pieces.append(p)
            names.append(("\(c)", [x + w / 2, y + tall + 7]))
            x += w
            k += 1
        }
        y += tall + 22
    }
    return (pieces, names, y)
}

/// `--scene chariot,jet` picks some of them, large; `--set turn=,aim=,heat=,beat=,harm=,lift=,sun=,side=,names=0` holds them so, and in a clip spin=, sweep= and dies= turn, aim and wreck them.
func craftSheet() {
    guard let device, let gpu = GPU(device: device, library: "Battle") else { print("no GPU, or no Battle.metallib beside me"); exit(1) }
    // In points of a 1728-point screen, from the top left.
    let width: Float = 1728, k = Float(a.size.x) / width, queue = device.makeCommandQueue()!, out = target(a.size)
    func picture(_ t: Float) -> [UInt8] {
        let p = plan(t, width), cb = queue.makeCommandBuffer()!
        CraftSheet.draw(cb, gpu, p.pieces, center: [width / 2, Float(a.size.y) / k / 2 - max(Float(a.size.y) / k - p.height, 0) / 2], span: width, into: out, optic: a.optic, sun: a.set["sun"] ?? 0.62, time: t, headroom: a.headroom)
        cb.commit()
        cb.waitUntilCompleted()
        var px = pixels(out)
        guard a.set["names"] != 0 else { return px }
        px.withUnsafeMutableBytes { b in
            let c = CGContext(data: b.baseAddress, width: a.size.x, height: a.size.y, bitsPerComponent: 8, bytesPerRow: a.size.x * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            let down = max(Float(a.size.y) / k - p.height, 0) / 2
            for (name, at) in p.names {
                let s = NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: CGFloat(9 * k)), .foregroundColor: NSColor(white: 0.62, alpha: 1)])
                s.draw(at: CGPoint(x: CGFloat(at.x * k) - s.size().width / 2, y: CGFloat(a.size.y) - CGFloat((at.y + down) * k) - s.size().height / 2))
            }
        }
        return px
    }
    guard a.file.hasSuffix(".mp4") else { png(picture(a.times == [30] ? 0 : Float(a.times[0])), a.size, a.file); return }
    let film = Film(a.file, a.size, fps: a.fps)
    for f in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool { film.add(picture(Float(f) / Float(a.fps))) } }
    film.end()
}
