import Foundation
import os
import StrataCore

/// Recorded takes, played in place of what the synthesizer makes of a voice wherever there is one: a folder with `bank.pcm` (16-bit mono at 48,000 Hz, take
/// after take) and `bank.json`, which says where each lies. The recordings are nobody's to pass on, so the folder is no part of the repository: without it,
/// with a damaged one, or for a voice it has no take of, the synthesizer plays. The file is mapped, never read whole: only the takes of the age being fought
/// are brought into memory, by `prepare`, and held there so that playing them never waits for the disk.
package final class Bank {
    /// A take: where it lies among the samples and how long it is; whether its end runs into its beginning; how many metres off it was recorded; the ages it
    /// fits, a bit each; and what its samples are to be multiplied by for its loudest stretch to measure 1.
    struct Take { var first = 0, frames = 0, loop = false, near: Float = 3, eras: UInt32 = ~0, scale: Float = 0, voice: Int32 = 0 }
    private struct Listing: Decodable {
        struct Entry: Decodable { var voice: String, first: Int, frames: Int, loop: Bool?, near: Float?, eras: [String]?, gain: Float? }
        var rate: Int, takes: [Entry]
    }

    let samples: UnsafePointer<Int16>
    private let map: UnsafeMutableRawPointer, length: Int
    /// The takes, a voice's single ones before its loops; and for each voice where those begin and how many there are.
    let takes: UnsafeMutablePointer<Take>, count: Int
    private var singles: [Range<Int>], loops: [Range<Int>]
    // The age whose takes are in memory, and how loud the synthesizer's own voice of each kind is in it, which a take is then played as loud as.
    private var lock = os_unfair_lock(), held = -1, wanted = -1, levels = [Float](repeating: 0, count: Voice.allCases.count), last = [Int](repeating: -1, count: Voice.allCases.count)
    private let work = DispatchQueue(label: "strata.sound.bank", qos: .utility)
    /// What reading a byte of every page it holds added up to: kept, so that the reading is not thought needless and left out.
    private var touched = 0
    /// How many takes it has, and of how many voices: for the workbench.
    package var summary: String { "\(count) takes of \(Voice.allCases.filter { !singles[Int($0.rawValue)].isEmpty || !loops[Int($0.rawValue)].isEmpty }.count) voices, \(length / 1_000_000) MB" }

    /// Nil if there is none in the folder, or none that can be trusted.
    package init?(_ folder: URL) {
        guard let json = try? Data(contentsOf: folder.appendingPathComponent("bank.json")), let listing = try? JSONDecoder().decode(Listing.self, from: json), listing.rate == Int(Synth.rate) else { return nil }
        let fd = open(folder.appendingPathComponent("bank.pcm").path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_size > 1 else { return nil }
        let names = Dictionary(uniqueKeysWithValues: Voice.allCases.map { ("\($0)", $0) }), ages = Dictionary(uniqueKeysWithValues: Era.allCases.enumerated().map { ($1.rawValue, UInt32(1) << UInt32($0)) })
        // A take of a voice nobody knows, or one that runs past the end of the file, is left out; the rest stand.
        var found = listing.takes.compactMap { e -> Take? in
            guard let voice = names[e.voice], e.first >= 0, e.frames > 64, (e.first + e.frames) * 2 <= Int(info.st_size) else { return nil }
            let eras = e.eras.map { $0.reduce(UInt32(0)) { $0 | (ages[$1] ?? 0) } } ?? ~0
            return Take(first: e.first, frames: e.frames, loop: e.loop ?? false, near: max(e.near ?? 3, 0.5), eras: eras == 0 ? ~0 : eras,
                        scale: pow(10, ((e.gain ?? 0) + 18) / 20) / 32768, voice: voice.rawValue)
        }
        found.sort { ($0.voice, $0.loop ? 1 : 0, $0.first) < ($1.voice, $1.loop ? 1 : 0, $1.first) }
        guard !found.isEmpty, let map = mmap(nil, Int(info.st_size), PROT_READ, MAP_PRIVATE, fd, 0), map != MAP_FAILED else { return nil }
        (self.map, length, samples) = (map, Int(info.st_size), UnsafePointer(map.assumingMemoryBound(to: Int16.self)))
        count = found.count
        takes = UnsafeMutablePointer<Take>.allocate(capacity: max(count, 1))
        takes.initialize(from: found, count: count)
        (singles, loops) = (Array(repeating: 0..<0, count: Voice.allCases.count), Array(repeating: 0..<0, count: Voice.allCases.count))
        for v in Voice.allCases {
            let all = found.indices.filter { found[$0].voice == v.rawValue }, once = all.filter { !found[$0].loop }
            guard let first = all.first else { continue }
            (singles[Int(v.rawValue)], loops[Int(v.rawValue)]) = (first..<(first + once.count), (first + once.count)..<(first + all.count))
        }
    }
    deinit {
        munmap(map, length)
        takes.deallocate()
    }

    /// The bank the saver plays from: in the app itself, or where its other things are kept; the workbench may name other folders to look in first.
    package static func found(first folders: [URL] = []) -> Bank? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("STRATA/Sounds")
        for folder in folders + [Bundle.main.resourceURL?.appendingPathComponent("Sounds"), support].compactMap({ $0 }) { if let bank = Bank(folder) { return bank } }
        return nil
    }

    /// Brings the takes of an age into memory and holds them there, lets the others go, and measures how loud the synthesizer's own voices are in it. Off the
    /// thread that asks, unless it will `wait`; until it is done, `amp` says there is nothing to play.
    package func prepare(_ era: Era, wait: Bool = false) {
        let age = Era.allCases.firstIndex(of: era)!
        os_unfair_lock_lock(&lock)
        let already = wanted == age
        wanted = age
        os_unfair_lock_unlock(&lock)
        guard !already else { return }
        let job = { [self] in
            let page = Int(getpagesize()), bit = UInt32(1) << UInt32(age)
            func pages(_ t: Take) -> (UnsafeMutableRawPointer, Int) {
                let from = t.first * 2 / page * page, to = min(((t.first + t.frames) * 2 + page - 1) / page * page, length)
                return (map + from, to - from)
            }
            var sum = 0
            for i in 0..<count where takes[i].eras & bit != 0 {
                let (at, long) = pages(takes[i])
                madvise(at, long, MADV_WILLNEED)
                for k in stride(from: 0, to: long, by: page) { sum &+= Int(at.load(fromByteOffset: k, as: UInt8.self)) }
                // Held if the system lets so much be held: if not, it is at least there now.
                mlock(at, long)
            }
            var loud = [Float](repeating: 0, count: Voice.allCases.count)
            for v in Voice.allCases where !singles[Int(v.rawValue)].isEmpty || !loops[Int(v.rawValue)].isEmpty { loud[Int(v.rawValue)] = Bank.loudness(of: v, age: age) }
            os_unfair_lock_lock(&lock)
            let current = wanted == age
            if current { (held, levels, touched) = (age, loud, sum) }
            os_unfair_lock_unlock(&lock)
            // The last age's takes may still be sounding as the light goes: they are let go a little later, and only if no other age has been asked for since.
            guard current else { return }
            work.asyncAfter(deadline: .now() + (wait ? 0 : 8)) { [self] in
                os_unfair_lock_lock(&lock)
                let still = wanted == age
                os_unfair_lock_unlock(&lock)
                guard still else { return }
                for i in 0..<count where takes[i].eras & bit == 0 {
                    // Whole pages only, and none that a take of this age reaches into: takes lie end to end.
                    let from = (takes[i].first * 2 + page - 1) / page * page, to = (takes[i].first + takes[i].frames) * 2 / page * page
                    guard to > from else { continue }
                    munlock(map + from, to - from)
                    madvise(map + from, to - from, MADV_DONTNEED)
                }
            }
        }
        if wait { work.sync(execute: job) } else { work.async(execute: job) }
    }

    /// What a take of this voice is to be multiplied by to sit where the synthesizer's own would, or nil while the takes of that age are not in memory, or it has none.
    func amp(_ v: Voice, age: Int) -> Float? {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        return held == age && levels[Int(v.rawValue)] > 0 ? levels[Int(v.rawValue)] : nil
    }
    /// A single take of a voice for an age: by the luck given, likelier the nearer it was recorded to how far off it is heard, and never the one before.
    func single(_ v: Voice, age: Int, far: Float, luck: Float) -> Int? {
        let bit = UInt32(1) << UInt32(age), range = singles[Int(v.rawValue)]
        var total: Float = 0, fits = 0
        func weight(_ i: Int) -> Float {
            guard takes[i].eras & bit != 0 else { return 0 }
            let octaves = log2(max(far, 1) / takes[i].near)
            return 1 / (1 + octaves * octaves)
        }
        for i in range where takes[i].eras & bit != 0 { fits += 1 }
        guard fits > 0 else { return nil }
        let before = fits > 1 ? last[Int(v.rawValue)] : -1
        for i in range where i != before { total += weight(i) }
        var left = luck * total, choice = -1
        for i in range where i != before && weight(i) > 0 {
            choice = i
            left -= weight(i)
            if left < 0 { break }
        }
        guard choice >= 0 else { return nil }
        last[Int(v.rawValue)] = choice
        return choice
    }
    /// A loop of a voice for an age: each `place` its own, as far as there are enough of them.
    func loop(_ v: Voice, age: Int, place: Int) -> Int? {
        let bit = UInt32(1) << UInt32(age), fits = loops[Int(v.rawValue)].filter { takes[$0].eras & bit != 0 }
        return fits.isEmpty ? nil : fits[place % fits.count]
    }

    /// How loud the synthesizer's own voice is before it is placed: the loudest twentieth of a second of a single sound, the loudest half second of one that
    /// goes on, as the takes are measured. Single sounds are tried four times, since no two are alike.
    private static func loudness(of v: Voice, age: Int) -> Float {
        let n = Synth.block, mono = UnsafeMutablePointer<Float>.allocate(capacity: n), tail = UnsafeMutablePointer<Float>.allocate(capacity: 32)
        tail.initialize(repeating: 0, count: 32)
        defer { mono.deallocate(); tail.deallocate() }
        let lasting = v.rawValue >= Voice.crowd.rawValue, window = (lasting ? Int(Synth.rate) / 2 : Int(Synth.rate) / 20) / n
        var best: Float = 0, squares: [Float] = []
        func block() { var s: Float = 0; for i in 0..<n { s += mono[i] * mono[i] }; squares.append(s) }
        func loudest() -> Float {
            var sum: Float = 0, most: Float = 0
            for (i, s) in squares.enumerated() { sum += s; if i >= window { sum -= squares[i - window] }; most = max(most, sum) }
            squares = []
            return (most / Float(window * n)).squareRoot()
        }
        var l = Luck(77)
        if v.rawValue < Voice.horn.rawValue {
            for seed in 1...4 { var h = Hit(place: Place(tail: tail)); h.clear(UInt32(seed) &* 7919); _ = h.make(v, era: age, power: 0.7, &l); while h.on { h.render(mono, n); block() }; best += loudest() / 4 }
        } else if v.rawValue < Voice.shout.rawValue {
            for seed in 1...4 { var t = Tone(place: Place(tail: tail)); t.clear(UInt32(seed) &* 7919); _ = t.make(v, era: age, whose: seed, power: 0.7, &l); while t.on { t.render(mono, n); block() }; best += loudest() / 4 }
        } else if v.rawValue < Voice.crowd.rawValue {
            for seed in 1...4 { var x = Vox(place: Place(tail: tail)); x.clear(UInt32(seed) &* 7919); _ = x.make(v, era: age, power: 0.7, &l); while x.on { x.render(mono, n); block() }; best += loudest() / 4 }
        } else {
            var bed = Bed(place: Place(tail: tail))
            (bed.on, bed.level, bed.power, bed.toPower, bed.many, bed.toMany) = (true, 1, 0.7, 0.7, Reel.reference(v), Reel.reference(v))
            let blocks = Int(Synth.rate) * 2 / n
            if v.rawValue < Voice.melee.rawValue { var w = Wash(bed: bed); w.clear(7919); w.bed = bed; w.make(v, era: age); for _ in 0..<blocks { w.render(mono, n); block() } }
            else if v.rawValue < Voice.engine.rawValue { var g = Grains(bed: bed); g.clear(7919); g.bed = bed; g.make(v, era: age, &l); for k in 0..<blocks { g.render(mono, n, k * n); block() } }
            else if v.rawValue < Voice.crickets.rawValue { var m = Motor(bed: bed); m.clear(7919); m.bed = bed; m.make(v, era: age, many: 1, &l); for _ in 0..<blocks { m.render(mono, n); block() } }
            else { var c = Chirp(bed: bed); c.clear(7919); c.bed = bed; for _ in 0..<blocks { c.render(mono, n); block() } }
            best = loudest()
        }
        return best
    }
}
