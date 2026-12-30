import Foundation
import os
import StrataCore

/// Recorded takes, played in place of what the synthesizer makes of a voice wherever there is one: a folder with `bank.pcm` (16-bit mono at 48,000 Hz, take
/// after take) and `bank.json`, which says where each lies. The recordings are nobody's to pass on, so the folder is no part of the repository: without it,
/// with a damaged one, or for a voice it has no take of, the synthesizer plays. The file is mapped, never read whole: only the takes of the age being fought
/// are brought into memory, by `prepare`, and held there so that playing them never waits for the disk.
package final class Bank {
    /// A take: where it lies among the samples and how long it is; whether its end runs into its beginning; how many metres off it was recorded; the ages it
    /// fits, a bit each; and what its samples are to be multiplied by: a loop's for its loudest stretch to measure 1, a single take's for its loudest sample
    /// to. `make`: which gun it is a shot of, a number of its own; those of a voice go from its heaviest to its lightest. Single takes are not levelled against each other: a bomb is to be so much more than a musket as it was.
    struct Take { var first = 0, frames = 0, loop = false, near: Float = 3, eras: UInt32 = ~0, scale: Float = 0, voice: Int32 = 0, make = 0 }
    private struct Listing: Decodable {
        struct Entry: Decodable { var voice: String, first: Int, frames: Int, loop: Bool?, near: Float?, eras: [String]?, gain: Float?, make: String?, from: String? }
        var rate: Int, takes: [Entry]
    }

    let samples: UnsafePointer<Int16>
    private let map: UnsafeMutableRawPointer, length: Int
    /// The takes, a voice's single ones before its loops; and for each voice where those begin and how many there are.
    let takes: UnsafeMutablePointer<Take>, count: Int
    /// How many samples into each single take its sound begins: whoever cut it left a little before the shot, or a creak, a fuse or a trickle, and what is seen
    /// to strike is heard to strike in that very frame. Found as an age's takes are brought into memory.
    let onsets: UnsafeMutablePointer<Int32>
    private var singles: [Range<Int>], loops: [Range<Int>]
    // The age whose takes are in memory, the one that has been asked for, and the take of each voice that was played last.
    private var lock = os_unfair_lock(), held = -1, wanted = -1, last = [Int](repeating: -1, count: Voice.allCases.count)
    /// The take of each make that was played last.
    private var lastOf: [Int]
    /// The last few takes that were played of a voice whose takes are to rest for longer.
    private var played = [[Int]](repeating: [], count: Voice.allCases.count)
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
        var makes: [String: Int] = [:]
        // A take of a voice nobody knows, or one that runs past the end of the file, is left out; the rest stand.
        var found = listing.takes.compactMap { e -> Take? in
            guard let voice = names[e.voice], e.first >= 0, e.frames > 64, (e.first + e.frames) * 2 <= Int(info.st_size) else { return nil }
            // Steel on steel sounds the same in a trench as before a shield wall.
            let eras = voice == .melee ? ~0 : e.eras.map { $0.reduce(UInt32(0)) { $0 | (ages[$1] ?? 0) } } ?? ~0
            // Every take's loudest sample is 1 dB under full scale.
            let loop = e.loop ?? false, of = e.voice + "/" + (e.make ?? e.from ?? ""), make = makes[of] ?? makes.count
            makes[of] = make
            return Take(first: e.first, frames: e.frames, loop: loop, near: max(e.near ?? 3, 0.5), eras: eras == 0 ? ~0 : eras,
                        scale: (loop ? pow(10, (min(e.gain ?? 0, 0) + 18) / 20) : 1.122) / 32768, voice: voice.rawValue, make: make)
        }
        found.sort { ($0.voice, $0.loop ? 1 : 0, $0.first) < ($1.voice, $1.loop ? 1 : 0, $1.first) }
        guard !found.isEmpty, let map = mmap(nil, Int(info.st_size), PROT_READ, MAP_PRIVATE, fd, 0), map != MAP_FAILED else { return nil }
        (self.map, length, samples) = (map, Int(info.st_size), UnsafePointer(map.assumingMemoryBound(to: Int16.self)))
        count = found.count
        lastOf = [Int](repeating: -1, count: makes.count)
        takes = UnsafeMutablePointer<Take>.allocate(capacity: max(count, 1))
        takes.initialize(from: found, count: count)
        onsets = UnsafeMutablePointer<Int32>.allocate(capacity: max(count, 1))
        onsets.initialize(repeating: 0, count: max(count, 1))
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
        onsets.deallocate()
    }

    /// The bank the saver plays from: in the app itself, or where its other things are kept; the workbench may name other folders to look in first.
    package static func found(first folders: [URL] = []) -> Bank? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("STRATA/Sounds")
        for folder in folders + [Bundle.main.resourceURL?.appendingPathComponent("Sounds"), support].compactMap({ $0 }) { if let bank = Bank(folder) { return bank } }
        return nil
    }

    /// Brings the takes of an age into memory and holds them there, and lets the others go. Off the thread that asks, unless it will `wait`; until it is
    /// done, `ready` says there is nothing to play.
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
                if !takes[i].loop { onsets[i] = Int32(onset(takes[i])) }
            }
            os_unfair_lock_lock(&lock)
            let current = wanted == age
            if current { (held, touched) = (age, sum) }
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

    /// A single take begins `Clip.rise` before its first sample that is a tenth as loud as its loudest; or, of one blow that comes only later in it, before the first hundredth of a second that
    /// is within 6 dB of its loudest. A volley, a bout or a call is no one blow.
    private func onset(_ t: Take) -> Int {
        let v = Voice(rawValue: t.voice)!, x = samples + t.first, long = 480
        var peak: Int32 = 0, first = 0
        for k in 0..<t.frames { peak = max(peak, abs(Int32(x[k]))) }
        for k in 0..<t.frames where abs(Int32(x[k])) * 10 > peak { first = k; break }
        if v.big, v != .incoming, t.frames > long {
            var sums = [Double](repeating: 0, count: (t.frames - long) / 48 + 1)
            for k in sums.indices { for i in (k * 48)..<(k * 48 + long) { let s = Double(x[i]); sums[k] += s * s } }
            let strikes = sums.firstIndex { $0 * 4 >= sums.max()! }! * 48
            if strikes > first + 960 { first = strikes }
        }
        return max(first - Clip.rise, 0)
    }

    /// Whether the takes of an age are in memory, to be played without waiting for the disk.
    func ready(_ age: Int) -> Bool {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        return held == age
    }
    /// Whether it has a single take of a voice for an age.
    func has(_ v: Voice, age: Int) -> Bool { singles[Int(v.rawValue)].contains { takes[$0].eras & (UInt32(1) << UInt32(age)) != 0 } }
    /// Whether it has a loop of a voice for an age.
    func loops(_ v: Voice, age: Int) -> Bool { loop(v, age: age, place: 0) != nil }
    /// Which make of gun a battery has, always the same, of those the age has: a great one of the heavier half, any other of the lighter, and batteries of neighbouring numbers seldom the same. A make of which there are fewer than three shots is
    /// passed over where there are others: fifteen guns would fire the same shot again and again.
    func make(_ v: Voice, age: Int, battery: Int32, great: Bool) -> Int? {
        let bit = UInt32(1) << UInt32(age)
        var makes: [(make: Int, shots: Int)] = []
        for i in singles[Int(v.rawValue)] where takes[i].eras & bit != 0 {
            if let k = makes.firstIndex(where: { $0.make == takes[i].make }) { makes[k].shots += 1 } else { makes.append((takes[i].make, 1)) }
        }
        let enough = min(makes.map(\.shots).max() ?? 0, 3), fit = makes.filter { $0.shots >= enough }, half = (fit.count + 1) / 2
        guard half > 0 else { return nil }
        return fit[(great ? 0 : fit.count - half) + Int(UInt64(UInt32(bitPattern: battery) &* 2_654_435_761) * UInt64(half) >> 32)].make
    }
    /// A single take of a voice for an age: by the luck given, likelier the nearer it was recorded to how far off it is heard, the more so the `sharp`er,
    /// and never the one before. Of one `make` alone, if it is said, wherever it was recorded. `lasts`: and likelier the nearer it is to that many seconds long.
    /// `rest`: nor any of so many before that one, where there are more than twice as many.
    func single(_ v: Voice, age: Int, far: Float, luck: Float, sharp: Float = 4, make: Int? = nil, lasts: Float = 0, rest: Int = 0) -> Int? {
        let bit = UInt32(1) << UInt32(age), range = singles[Int(v.rawValue)]
        var total: Float = 0, fits = 0
        func fit(_ i: Int) -> Bool { takes[i].eras & bit != 0 && make ?? takes[i].make == takes[i].make }
        func weight(_ i: Int) -> Float {
            guard fit(i) else { return 0 }
            if make != nil { return 1 }
            let octaves = log2(max(far, 1) / takes[i].near)
            let longer = lasts > 0 ? log2(lasts / seconds(i)) : 0
            return 1 / (1 + sharp * octaves * octaves + 60 * longer * longer)
        }
        for i in range where fit(i) { fits += 1 }
        guard fits > 0 else { return nil }
        let before = fits > 1 ? make.map { lastOf[$0] } ?? last[Int(v.rawValue)] : -1
        let resting = fits > 2 * rest ? played[Int(v.rawValue)].suffix(rest) : []
        func may(_ i: Int) -> Bool { i != before && !resting.contains(i) }
        for i in range where may(i) { total += weight(i) }
        var left = luck * total, choice = -1
        for i in range where may(i) && weight(i) > 0 {
            choice = i
            left -= weight(i)
            if left < 0 { break }
        }
        guard choice >= 0 else { return nil }
        last[Int(v.rawValue)] = choice
        if rest > 0 { played[Int(v.rawValue)] = played[Int(v.rawValue)].suffix(rest) + [choice] }
        lastOf[takes[choice].make] = choice
        return choice
    }
    /// How long a single take of the age that is in memory is, from its onset.
    func seconds(_ take: Int) -> Float { Float(takes[take].frames - Int(onsets[take])) / Synth.rate }
    /// A loop of a voice for an age: each `place` its own, as far as there are enough of them.
    func loop(_ v: Voice, age: Int, place: Int) -> Int? {
        let bit = UInt32(1) << UInt32(age), fits = loops[Int(v.rawValue)].filter { takes[$0].eras & bit != 0 }
        return fits.isEmpty ? nil : fits[place % fits.count]
    }
}
