// One suite run in several processes side by side, each with a share of it (Checks/panel.sh --shard k/N; Checks/shard.sh checks
// this file). The suite is a list of parts in the order they run. A share is a run of neighbouring parts, never a scattered
// pick: a part may count on what the one before it left, and a cut is only made where the next part says how it wants to
// find things (`entry`). The same k/N is the same share on every machine and every run, all the shares together are every
// part exactly once, and without k/N it is the whole suite, as before there were shares.

import Foundation

struct CheckPart: Equatable {
    let name: String
    /// How long it takes on the CI's machine, in seconds, roughly: only for shares of about the same length.
    let seconds: Int
}

struct CheckShard {
    let parts: [CheckPart]
    /// The share this process has: k of n, or 1 of 1.
    let k: Int, n: Int
    let mine: [String]

    /// Nil when `spec` isn't "k/n" with 1 ≤ k ≤ n and no more shares than parts (a share with nothing in it would pass for
    /// having checked something). No spec: everything.
    init?(_ spec: String?, of parts: [CheckPart]) {
        self.parts = parts
        guard let spec, !spec.isEmpty else { k = 1; n = 1; mine = parts.map(\.name); return }
        let both = spec.split(separator: "/", omittingEmptySubsequences: false).map { $0.allSatisfy { "0"..."9" ~= $0 } ? Int($0) : nil }
        guard both.count == 2, let k = both[0], let n = both[1], n >= 1, k >= 1, k <= n, n <= parts.count else { return nil }
        self.k = k; self.n = n
        mine = Self.cut(parts.map(\.seconds), into: n)[k - 1].map { parts[$0].name }
    }

    var isWhole: Bool { n == 1 }
    func runs(_ part: String) -> Bool { mine.contains(part) }

    /// `weights` cut into `n` runs of neighbours, none empty, the heaviest as light as it can be (then the earliest cuts).
    static func cut(_ weights: [Int], into n: Int) -> [Range<Int>] {
        let count = weights.count
        var sums = [0]
        for w in weights { sums.append(sums.last! + w) }
        // heaviest[j][i]: the least possible heaviest run with the first i weights in j runs; from[j][i]: where the last one begins
        var heaviest = [[Int]](repeating: [Int](repeating: .max, count: count + 1), count: n + 1)
        var from = [[Int]](repeating: [Int](repeating: 0, count: count + 1), count: n + 1)
        heaviest[0][0] = 0
        for j in 1...n {
            for i in stride(from: j, through: count, by: 1) {
                for b in (j - 1)..<i where heaviest[j - 1][b] != .max {
                    let h = max(heaviest[j - 1][b], sums[i] - sums[b])
                    if h < heaviest[j][i] { heaviest[j][i] = h; from[j][i] = b }
                }
            }
        }
        var out: [Range<Int>] = [], end = count
        for j in stride(from: n, to: 0, by: -1) { out.insert(from[j][end]..<end, at: 0); end = from[j][end] }
        return out
    }
}
