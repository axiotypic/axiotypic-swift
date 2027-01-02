import AxiotypicCausal
import Testing

struct FrontDoorTests {
    @Test func hiddenCommonCause() throws {
        let graph = try makeGraph(
            ["T", "M", "Y", "U"], [.init("T", "M"), .init("M", "Y"), .init("U", "T"), .init("U", "Y")], latent: ["U"])
        let question = try graph.totalEffect(of: "T", on: "Y")
        #expect(try !question.hasAdjustmentSet())
        #expect(try question.checkFrontDoor(["M"]).isValid)
        #expect(try question.findFrontDoorSet() == ["M"])
    }

    @Test func holdingTreatmentFixedCanOpenACollider() throws {
        let graph = try makeGraph(
            ["T", "M", "Y", "U", "V"],
            [
                .init("T", "M"), .init("M", "Y"), .init("U", "T"), .init("U", "Y"), .init("V", "M"), .init("V", "T"),
            ], latent: ["U", "V"])
        let question = try graph.totalEffect(of: "T", on: "Y")
        let result = try question.checkFrontDoor(["M"])
        #expect(result.diagnostics.map(\.code) == [.treatmentBackDoor, .outcomeBackDoor])
        #expect(result.diagnostics.map { $0.path?.variables } == [["T", "V", "M"], ["M", "V", "T", "U", "Y"]])
        #expect(result.diagnostics.last?.path?.openingRoutes == ["T": ["T"]])
        #expect(try question.findFrontDoorSet() == nil)
    }

    @Test func removingAnOutsideMemberResumesTheSearch() throws {
        let arrows: [CausalArrow] = [
            .init("T", "A"), .init("A", "Y"), .init("D", "A"), .init("D", "C"), .init("C", "Y"),
        ]
        let graph = try makeGraph(["T", "A", "C", "Y", "D"], arrows, latent: ["D"])
        let question = try graph.totalEffect(of: "T", on: "Y")
        #expect(try question.checkFrontDoor(["A"]).diagnostics.first?.path?.variables == ["A", "D", "C", "Y"])
        #expect(try question.checkFrontDoor(["C", "A", "C"]).variables == ["A", "C"])
        #expect(try question.findFrontDoorSet() == ["A", "C"])
        let changed = try makeGraph(
            ["T", "A", "C", "Y", "D", "V"], arrows + [.init("V", "C"), .init("V", "Y")], latent: ["D", "V"])
        #expect(try changed.totalEffect(of: "T", on: "Y").findFrontDoorSet() == nil)
    }

    @Test func unsupportedQuestionsAndInvalidInputs() throws {
        let graph = try makeGraph(["T", "M", "Y"], [.init("T", "M"), .init("M", "Y")], latent: ["M"])
        let question = try graph.totalEffect(of: "T", on: "Y")
        #expect(try question.checkFrontDoor(["M"]).diagnostics.map(\.code) == [.latentInput])
        #expect(try question.checkFrontDoor([]).diagnostics.first?.path?.variables == ["T", "M", "Y"])
        #expect(try question.findFrontDoorSet() == nil)
        for name in ["T", "Y"] {
            #expect(throws: CausalGraphError.conditionedEndpoint) { try question.checkFrontDoor([name]) }
        }
        #expect(throws: CausalGraphError.unknownVariable) { try question.checkFrontDoor(["unknown"]) }
        let hidden = try graph.totalEffect(of: "M", on: "Y")
        #expect(try hidden.checkFrontDoor([]).diagnostics.map(\.code) == [.latentEndpoint])
        #expect(try hidden.findFrontDoorSet() == nil)
        let reversed = try graph.totalEffect(of: "Y", on: "T")
        #expect(try reversed.checkFrontDoor([]).diagnostics.map(\.code) == [.noCausalPath])
        #expect(try reversed.findFrontDoorSet() == nil)
    }

    @Test func manyParallelPaths() throws {
        let names = (0..<10_000).map { "M\($0)" }
        let arrows = names.flatMap { [CausalArrow("T", $0), CausalArrow($0, "Y")] }
        let graph = try makeGraph(["T", "Y"] + names, arrows)
        #expect(try graph.totalEffect(of: "T", on: "Y").findFrontDoorSet() == names)
    }

    // The .NET reference adds a hidden common cause to every reachable pair in
    // every five-variable graph with arrows pointing forward in declaration order.
    @Test func searchAgreesWithExhaustiveChecks() throws {
        let names = ["A", "B", "C", "D", "E"]
        let edges = names.flatMap { from in names.filter { $0 > from }.map { CausalArrow(from, $0) } }
        var pairs = 0
        var identified = 0
        for mask in 0..<(1 << edges.count) {
            let arrows = edges.indices.filter { mask & (1 << $0) != 0 }.map { edges[$0] }
            let base = try makeGraph(names, arrows)
            for t in names {
                for y in try base.descendants(of: t) {
                    pairs += 1
                    let graph = try makeGraph(names + ["U"], arrows + [.init("U", t), .init("U", y)], latent: ["U"])
                    let question = try graph.totalEffect(of: t, on: y)
                    var subsets: [[String]] = [[]]
                    for name in names where name != t && name != y {
                        subsets += subsets.map { $0 + [name] }
                    }
                    let passing = try subsets.filter { try question.checkFrontDoor($0).isValid }
                    if let found = try question.findFrontDoorSet() {
                        #expect(passing.contains(found))
                        identified += 1
                    } else {
                        #expect(passing.isEmpty)
                    }
                }
            }
        }
        #expect(pairs == 6313 && identified == 1027)
    }
}
