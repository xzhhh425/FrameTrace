import Foundation

struct Shift {
    let range: Range<Int>
    let offset: Int  // B[i] resembles A[i + offset]
    let confidence: Double
}

struct Alignment {
    static let radius = 12
    let shifts: [Shift]
    let holds: [Range<Int>]
    let motionA: [Double]
    let motionB: [Double]

    private static func motion(_ bytes: UnsafePointer<UInt8>, _ n: Int) -> [Double] {
        let width = Int(FT_SIGNATURE)
        var values = [Double](repeating: 0, count: n)
        for i in 1..<n { values[i] = ft_distance(bytes + (i - 1) * width, bytes + i * width) }
        return values
    }

    static func match(_ a: [UInt8], _ b: [UInt8]) throws -> Self {
        let width = Int(FT_SIGNATURE)
        let n = a.count / width
        let m = b.count / width
        let count = min(n, m)
        guard count > 0 else { throw ReviewError("没有能参与比对的画面。") }
        return try a.withUnsafeBufferPointer { aa in
            try b.withUnsafeBufferPointer { bb in
                let left = aa.baseAddress!
                let right = bb.baseAddress!
                let ma = motion(left, n)
                let mb = motion(right, m)
                let holds = freezes(ma, mb)
                let shifts = try track(left, right, count: count, referenceCount: n, holds: holds)
                return Self(shifts: shifts, holds: holds, motionA: ma, motionB: mb)
            }
        }
    }

    // A cheap Viterbi pass. A different offset must improve several consecutive
    // frames to repay the transition penalty. Low-information scenes prefer zero.
    private static func track(
        _ a: UnsafePointer<UInt8>, _ b: UnsafePointer<UInt8>,
        count: Int, referenceCount: Int, holds: [Range<Int>]
    ) throws -> [Shift] {
        let stride = Int(FT_SIGNATURE)
        let states = 2 * radius + 1
        var parent = [UInt8](repeating: 0, count: count * states)
        var prev = [Double](repeating: 1.8, count: states)
        prev[radius] = 0
        var next = prev
        var best = radius
        for i in 0..<count {
            if i % 512 == 0 { try Task.checkCancellation() }
            let current = b + i * stride
            let raw = ft_distance(a + i * stride, current)
            let change = prev[best] + 1.8
            var minCost = Double.infinity
            var newBest = radius
            for s in 0..<states {
                let offset = s - radius
                let j = i + offset
                var cost = 0.0
                if offset != 0 {
                    if j < 0 || j >= referenceCount {
                        cost = 1000
                    } else if raw < 0.14 {
                        cost = 0.35
                    } else {
                        let error = ft_distance(a + j * stride, current)
                        let gain = (raw - error) / (raw + 0.15)
                        cost = 0.23 + 0.002 * Double(abs(offset)) - max(-1.0, gain)
                    }
                }
                let last = prev[s] <= change ? s : best
                parent[i * states + s] = UInt8(last)
                next[s] = min(prev[s], change) + cost
                if next[s] < minCost {
                    minCost = next[s]
                    newBest = s
                }
            }
            best = newBest
            swap(&prev, &next)
        }
        var path = [Int](repeating: 0, count: count)
        for i in (0..<count).reversed() {
            path[i] = best - radius
            best = Int(parent[i * states + best])
        }
        // A hold cannot substantiate a *constant* offset while the reference moves.
        // The first held image still belongs to the incoming sequence.
        for hold in holds {
            for i in hold.dropFirst().dropLast() { path[i] = 0 }
        }
        var result = [Shift]()
        var i = 0
        while i < count {
            let offset = path[i]
            let start = i
            repeat { i += 1 } while i < count && path[i] == offset
            guard offset != 0, i - start >= 4 else { continue }
            var raw = 0.0
            var aligned = 0.0
            var votes = 0
            for k in start..<i {
                let same = ft_distance(a + k * stride, b + k * stride)
                let shifted = ft_distance(a + (k + offset) * stride, b + k * stride)
                if shifted < same * 0.62 && same - shifted > 0.1 { votes += 1 }
                raw += same
                aligned += shifted
            }
            guard votes >= 4, Double(votes) / Double(i - start) >= 0.6, raw > 0, aligned / raw < 0.58 else { continue }
            result.append(Shift(range: start..<i, offset: offset, confidence: 1 - aligned / raw))
        }
        return result
    }

    private static func freezes(_ ma: [Double], _ mb: [Double]) -> [Range<Int>] {
        let count = min(ma.count, mb.count)
        var results = [Range<Int>]()
        var i = 1
        while i < count {
            guard mb[i] < 0.14 else {
                i += 1
                continue
            }
            let first = i
            while i < count && mb[i] < 0.14 { i += 1 }
            guard i - first >= 3 else { continue }
            let referenceMotion = ma[first..<i].reduce(0, +) / Double(i - first)
            let changed = ma[first..<i].filter { $0 > 0.24 }.count
            if referenceMotion >= 0.3 && changed >= (i - first + 1) / 2 {
                results.append((first - 1)..<i)
            }
        }
        return results
    }
}
