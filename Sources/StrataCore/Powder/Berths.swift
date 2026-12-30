/// Where each ball's grains lie among all there is room for: end to end, each in the first gap wide enough.
package struct Berths {
    package let room: Int
    private var taken: [Range<Int>] = []

    package init(room: Int) { self.room = room }
    /// The first of `count` places in a row, or nil if there are none.
    package mutating func take(_ count: Int) -> Int? {
        var first = 0, i = 0
        while i < taken.count, taken[i].lowerBound - first < count { first = taken[i].upperBound; i += 1 }
        guard first + count <= room else { return nil }
        taken.insert(first..<(first + count), at: i)
        return first
    }
    package mutating func leave(_ first: Int) { taken.removeAll { $0.lowerBound == first } }
}
