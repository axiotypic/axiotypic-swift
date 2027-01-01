// Adapted from Axiotypic.Causal.Tests. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicCausal
import Testing

private func subsets<T>(_ values: [T]) -> [[T]] {
    var sets: [[T]] = [[]]
    for value in values { sets += sets.map { $0 + [value] } }
    return sets
}

// On small graphs we can check the definitions directly, without using the library's
// path search, back-door graph, separator search or flow network to derive the answers.
struct AdjustmentPathTests {
    // Group by the last node's parents so the 1,024 graphs can run in parallel.
    @Test(arguments: subsets(["A", "B", "C", "D"]))
    func everyGraphOfFiveOrderedVariables(parentsOfE: [String]) throws {
        let names = ["A", "B", "C", "D"]
        let possible = names.flatMap { from in names.filter { $0 > from }.map { CausalArrow(from, $0) } }
        let intoE = parentsOfE.map { CausalArrow($0, "E") }
        for arrows in subsets(possible) {
            try check(names + ["E"], arrows: arrows + intoE)
        }
    }

    @Test func alternativeCutsWithUnmeasuredVariables() throws {
        // The paths from D to G split at A. Blocking A or both B and C works.
        // H is a shared result. F is a later effect of D through E.
        let arrows: [CausalArrow] = [
            .init("A", "D"), .init("A", "B"), .init("A", "C"), .init("B", "G"), .init("C", "G"),
            .init("D", "E"), .init("E", "G"), .init("E", "F"), .init("D", "H"), .init("G", "H"),
        ]
        for latent: Set<String> in [[], ["A"], ["B"], ["A", "B"]] {
            try check(["D", "G", "C", "A", "B", "H", "E", "F"], arrows: arrows, latent: latent)
        }
    }

    private func check(_ names: [String], arrows: [CausalArrow], latent: Set<String> = []) throws {
        let graph = try makeGraph(names, arrows, latent: latent)
        let measured = names.filter { !latent.contains($0) }
        // All test arrows go from an earlier letter to a later one, regardless of declaration order.
        var downstream: [String: Set<String>] = [:]
        for name in names.sorted().reversed() {
            var reachable: Set<String> = [name]
            for arrow in arrows where arrow.from == name {
                reachable.formUnion(try #require(downstream[arrow.to]))
            }
            downstream[name] = reachable
        }
        for treatment in measured {
            for outcome in measured where outcome != treatment {
                let question = try graph.totalEffect(of: treatment, on: outcome)
                let paths = paths(from: treatment, to: outcome, arrows: arrows)
                let forbidden = Set(paths.filter(\.directed).flatMap { $0.nodes.dropFirst() })
                let choices = subsets(measured.filter { $0 != treatment && $0 != outcome })
                var valid: [Set<String>] = []
                for inputs in choices {
                    let fixed = Set(inputs)
                    let active = Set(names.filter { !fixed.isDisjoint(with: downstream[$0, default: []]) })
                    let open = paths.filter { !$0.directed && $0.isOpen(fixed: fixed, active: active) }
                    let allowed = open.isEmpty && forbidden.isDisjoint(with: active)
                    if allowed { valid.append(fixed) }

                    let result = try question.checkAdjustment(inputs)
                    let colliders = open.flatMap(\.colliders)
                    let advice = fixed.intersection(downstream[treatment, default: []])
                        .subtracting(forbidden.union(colliders).flatMap { downstream[$0, default: []] })
                    let actual = result.diagnostics.filter { $0.code == .treatmentDescendant }.flatMap(\.variables)
                    guard result.isValid == allowed, Set(actual) == advice,
                        explanationsMatch(result, open: open, fixed: fixed, downstream: downstream)
                    else {
                        Issue.record(
                            "Wrong check for \(treatment) to \(outcome) given \(inputs) in \(arrows), latent \(latent)")
                        return
                    }
                }
                let minimal = valid.filter { set in !valid.contains { $0.isStrictSubset(of: set) } }
                let report = try question.minimalAdjustmentSets(limit: minimal.count)
                #expect(report.isComplete && report.sets.count == minimal.count)
                #expect(Set(report.sets.map { Set($0) }) == Set(minimal), "\(treatment) to \(outcome) in \(arrows)")
            }
        }
    }

    private func explanationsMatch(
        _ result: AdjustmentCheck, open: [Path], fixed: Set<String>, downstream: [String: Set<String>]
    ) -> Bool {
        for code in [AdjustmentCode.openBackDoor, .openedCollider] {
            let candidates = open.filter { $0.colliders.isEmpty == (code == .openBackDoor) }
            let findings = result.diagnostics.filter { $0.code == code }
            if candidates.isEmpty && findings.isEmpty { continue }
            guard findings.count == 1, let finding = findings.first, let path = finding.path,
                let match = candidates.first(where: { $0.nodes == path.variables }),
                path.colliders == match.colliders
            else { return false }
            if code == .openedCollider {
                let openedBy = match.colliders.flatMap { downstream[$0, default: []] }
                if fixed.intersection(openedBy) != Set(finding.variables) { return false }
            }
        }
        return true
    }

    private struct Path {
        let nodes: [String]
        let colliders: [String]
        var directed: Bool { nodes == nodes.sorted() }

        func isOpen(fixed: Set<String>, active: Set<String>) -> Bool {
            active.isSuperset(of: colliders) && fixed.intersection(nodes).isSubset(of: colliders)
        }
    }

    private func paths(from start: String, to end: String, arrows: [CausalArrow]) -> [Path] {
        var paths: [Path] = []
        func visit(_ node: String, prefix: [String]) {
            let nodes = prefix + [node]
            if node == end {
                // With alphabetical arrows, both neighbors of a collider precede it.
                let turns = (1..<(nodes.count - 1)).filter { nodes[$0 - 1] < nodes[$0] && nodes[$0 + 1] < nodes[$0] }
                paths.append(Path(nodes: nodes, colliders: turns.map { nodes[$0] }))
                return
            }
            for arrow in arrows where arrow.from == node || arrow.to == node {
                let next = arrow.from == node ? arrow.to : arrow.from
                if !nodes.contains(next) { visit(next, prefix: nodes) }
            }
        }
        visit(start, prefix: [])
        return paths
    }
}
