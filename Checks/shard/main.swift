// The checks of a suite's shares (Checks/shard.sh says what they are).

import Foundation

CheckHome.require()          // the throwaway home (Checks/shard.sh)

var failed = 0, passed = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    if ok { passed += 1 } else { failed += 1; print("FAIL \(name) \(detail())") }
}
func shares(_ parts: [CheckPart], _ n: Int) -> [[String]] { (1...n).map { CheckShard("\($0)/\(n)", of: parts)?.mine ?? [] } }
/// The heaviest share of the best cut there is, found by trying them all.
func best(_ w: [Int], _ n: Int) -> Int {
    if n == 1 { return w.reduce(0, +) }
    return (1...(w.count - n + 1)).map { max(w[..<$0].reduce(0, +), best(Array(w[$0...]), n - 1)) }.min()!
}

// ── every cut of the panel's parts, and of made-up ones: all of them once, in order, no share empty, as even as can be ──
let made = [[1], [5, 1, 1, 1, 5], [100, 1, 1, 1], [1, 1, 1, 100], [3, 3, 3, 3, 3, 3], [0, 0, 7, 0], [9, 8, 7, 6, 5, 4, 3, 2, 1]]
    .map { $0.enumerated().map { CheckPart(name: "p\($0.offset)", seconds: $0.element) } }
for (what, parts) in [("panel", panelParts)] + made.enumerated().map({ ("made-up \($0.offset + 1)", $0.element) }) {
    let names = parts.map(\.name), seconds = Dictionary(uniqueKeysWithValues: parts.map { ($0.name, $0.seconds) })
    check("\(what): with no share asked for, the whole suite", CheckShard(nil, of: parts)?.mine == names && CheckShard("", of: parts)?.isWhole == true && CheckShard("1/1", of: parts)?.mine == names)
    for n in 1...parts.count {
        let cut = shares(parts, n)
        check("\(what) in \(n): all the shares together are every part once, in order", cut.flatMap { $0 } == names, "\(cut)")
        check("\(what) in \(n): no share is empty", cut.allSatisfy { !$0.isEmpty }, "\(cut)")
        check("\(what) in \(n): the same again", shares(parts, n) == cut)
        check("\(what) in \(n): the longest is as short as a cut can make it", cut.map { $0.reduce(0) { $0 + seconds[$1]! } }.max() == best(parts.map(\.seconds), n), "\(cut)")
    }
    for bad in ["0/2", "3/2", "2", "a/b", "1/0", "-1/2", "1/2/3", "1/", "/2", " 1/2", "1/\(parts.count + 1)", "99999999999999999999/2"] {
        check("\(what): '\(bad)' is no share", CheckShard(bad, of: parts) == nil)
    }
}

// ── the list against the suite ──
let main = (try? String(contentsOfFile: ProcessInfo.processInfo.environment["QC_PANEL_MAIN"] ?? "", encoding: .utf8)) ?? ""
let named = main.components(separatedBy: "part(\"").dropFirst().compactMap { $0.split(separator: "\"", maxSplits: 1).first.map(String.init) }.filter { $0 != "…" }
var inOrder: [String] = []
for n in named where inOrder.last != n { inOrder.append(n) }
check("panel: its parts are the list's, each in one piece and in the list's order", named.count > 40 && inOrder == panelParts.map(\.name), "\(inOrder)")
// a block at the top level that no part holds would run in every share: only the opening's do (before `func part`)
let after = main.components(separatedBy: "\nfunc part(").last ?? ""
let loose = after.split(separator: "\n").filter { $0 == "do {" || ($0.hasPrefix("for ") && !$0.contains("part(\"")) || $0.range(of: #"^(MainActor\.assumeIsolated|[a-zA-Z]+Checks\(\))"#, options: .regularExpression) != nil }
check("panel: after the opening every block belongs to a part", !main.isEmpty && after.count < main.count && loose.isEmpty, "\(loose)")

print("panel in 4: \(shares(panelParts, 4).map { $0.joined(separator: "+") }.joined(separator: " | "))")
print(failed == 0 ? "shard checks: \(passed)/\(passed) passed" : "shard checks: \(failed) failed, \(passed) passed")
exit(failed == 0 ? 0 : 1)
