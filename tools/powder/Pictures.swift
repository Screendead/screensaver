import CoreGraphics
import Darkroom
import Metal
import Strata
import StrataCore
import simd

/// What a picture has to show: how much of it is black, and which balls the rest is of.
func account(_ s: Studio, _ t: MTLTexture) -> String {
    let l = Light(t), all = Double(a.size.x * a.size.y), air = s.tell(a.size)
    let balls = air.filter { Double($0.pixels) > 0.002 * all }.sorted { $0.pixels > $1.pixels }.map { String(format: "%@ %.1f", "\($0.hue)", 100 * Double($0.pixels) / all) }
    return String(format: "%8.2f s  %@  %4.1fM grains  ", s.time, l.words, Double(air.reduce(0) { $0 + $1.grains }) / 1e6) + balls.joined(separator: " ")
}

func pictures() {
    let out = Light.target(device, a.size), times = a.times.sorted()
    var s = studio(times[0]), sheet: [(Double, CGImage)] = []
    for t in times { autoreleasepool {
        if tick(t) - s.n > Studio.memory { s = studio(t) }
        s.picture(at: tick(t), into: out, headroom: 4, pace: a.pace)
        print(account(s, out))
        let image = Light(out).image(a.crop)
        if a.verb == "sheet" { sheet.append((t, image)) } else { save(image, times.count == 1 ? a.file : a.file.replacingOccurrences(of: ".png", with: String(format: "_%g.png", t))) }
    } }
    if a.verb == "sheet" { contact(sheet, columns: a.columns, a.file) }
}

func clip() {
    let out = Light.target(device, a.size), s = studio(a.from), first = tick(a.from), film = Film(a.file, a.size, fps: a.fps, hdr: a.headroom > 1)
    for f in 0..<Int(a.secs * Double(a.fps)) { autoreleasepool {
        s.picture(at: first + (f + 1) * a.pace, into: out, headroom: a.headroom, pace: a.pace)
        film.add(Light(out))
        if f % 60 == 59 { print(account(s, out)) }
    } }
    film.end()
}
