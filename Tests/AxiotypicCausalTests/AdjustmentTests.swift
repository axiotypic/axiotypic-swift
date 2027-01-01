import AxiotypicCausal
import Testing

struct AdjustmentTests {
    @Test func tutoring() throws {
        let graph = try CausalGraph(
            variables: ["prior", "tutoring", "practice", "passed", "reply"].map { CausalVariable($0) },
            arrows: [
                .init("prior", "tutoring"), .init("prior", "passed"), .init("tutoring", "practice"),
                .init("practice", "passed"), .init("tutoring", "passed"), .init("tutoring", "reply"),
                .init("passed", "reply"),
            ])
        let effect = try graph.totalEffect(of: "tutoring", on: "passed")
        let omitted = try effect.checkAdjustment([])
        #expect(!omitted.isValid)
        let open = try #require(omitted.diagnostics.first)
        #expect(open.code == .openBackDoor)
        #expect(open.variables == ["prior"])
        #expect(open.path?.variables == ["tutoring", "prior", "passed"])
        #expect(open.path?.arrows == [CausalArrow("prior", "tutoring"), CausalArrow("prior", "passed")])
        #expect(try effect.checkAdjustment(["prior"]).isValid)
        let blocked = try effect.checkAdjustment(["prior", "practice"])
        #expect(!blocked.isValid)
        #expect(blocked.diagnostics.map(\.code) == [.blockedCausalPath])
        #expect(blocked.diagnostics.first?.path?.variables == ["tutoring", "practice", "passed"])
        let selection = try effect.checkAdjustment(["prior", "reply"])
        #expect(selection.diagnostics.map(\.code) == [.outcomeDescendant, .openedCollider])
        #expect(selection.diagnostics.first?.path?.variables == ["passed", "reply"])
        #expect(
            selection.diagnostics.last?.path?.arrows == [
                CausalArrow("tutoring", "reply"), CausalArrow("passed", "reply"),
            ])
        #expect(selection.diagnostics.last?.path?.openingRoutes["reply"] == ["reply"])
        #expect(try effect.optimalAdjustmentSet() == ["prior"])
    }

    @Test func reversedChain() throws {
        let graph = try makeGraph(["T", "A", "Y"], [.init("Y", "A"), .init("A", "T")])
        let question = try graph.totalEffect(of: "T", on: "Y")
        #expect(!question.hasCausalPath)
        let check = try question.checkAdjustment(["A"])
        #expect(check.isValid)
        #expect(check.diagnostics.map(\.code) == [.noCausalPath])
        #expect(try question.findAdjustmentSet() == ["A"])
        #expect(try question.optimalAdjustmentSet() == nil)
    }

    @Test func unmeasuredCommonCauseAndEndpoint() throws {
        let graph = try makeGraph(["T", "U", "Y"], [.init("U", "T"), .init("U", "Y"), .init("T", "Y")], latent: ["U"])
        let question = try graph.totalEffect(of: "T", on: "Y")
        #expect(try !question.hasAdjustmentSet())
        #expect(try question.findAdjustmentSet() == nil)
        #expect(try question.checkAdjustment(["U"]).diagnostics.map(\.code) == [.latentInput])
        let choices = try question.minimalAdjustmentSets(limit: 0)
        #expect(!choices.hasAdjustmentSet && choices.isComplete && choices.sets.isEmpty)
        #expect(choices.diagnostics.map(\.code) == [.noAdjustmentSet])
        let unseen = try graph.totalEffect(of: "U", on: "Y")
        #expect(!unseen.isSupported)
        let unsupported = try unseen.minimalAdjustmentSets(limit: 2)
        #expect(!unsupported.hasAdjustmentSet && !unsupported.isComplete)
        #expect(unsupported.diagnostics.map(\.code) == [.latentEndpoint])
        #expect(try !unseen.checkAdjustment([]).isValid)
    }

    @Test func optimalNeedNotBeMinimal() throws {
        let arrows = [CausalArrow("T", "M"), .init("M", "Y"), .init("P", "M")]
        let graph = try makeGraph(["T", "M", "P", "Y"], arrows)
        let question = try graph.totalEffect(of: "T", on: "Y")
        #expect(try question.findAdjustmentSet() == [])
        #expect(try question.optimalAdjustmentSet() == ["P"])
        let hidden = try makeGraph(["T", "M", "P", "Y"], arrows, latent: ["P"]).totalEffect(of: "T", on: "Y")
        #expect(try hidden.hasAdjustmentSet())
        #expect(try hidden.optimalAdjustmentSet() == nil)
    }

    @Test func laterInputsCanOpenAColliderOnACausalPath() throws {
        let graph = try makeGraph(
            ["T", "Y", "M", "P", "D", "E"],
            [.init("T", "M"), .init("P", "M"), .init("P", "Y"), .init("M", "Y"), .init("M", "D"), .init("D", "E")])
        let result = try graph.totalEffect(of: "T", on: "Y").checkAdjustment(["E", "D"])
        #expect(!result.isValid)
        #expect(result.diagnostics.first?.code == .mediatorDescendant)
        #expect(result.diagnostics.first?.path?.arrows == [CausalArrow("M", "D")])
        let opened = try #require(result.diagnostics.first { $0.code == .openedCollider })
        #expect(opened.variables == ["D", "E"])
        #expect(opened.path?.variables == ["T", "M", "P", "Y"])
        #expect(opened.path?.openingRoutes["M"] == ["M", "D"])
    }

    @Test func manyBlockedVariablesCanShareOneLongPath() throws {
        let names = (0..<10_000).map(String.init)
        let graph = try makeGraph(names, zip(names, names.dropFirst()).map(CausalArrow.init))
        let question = try graph.totalEffect(of: "0", on: "9999")
        let check = try question.checkAdjustment(Array(names.dropFirst().dropLast()))
        #expect(!check.isValid)
        #expect(check.diagnostics.count == names.count - 2)
        // Read only the explanations a caller selects. Every mediator lies on the same path.
        let first = try #require(check.diagnostics.first)
        let last = try #require(check.diagnostics.last)
        #expect(first.path?.variables == names)
        #expect(last.path?.arrows == graph.arrows)
        #expect(first != last)
        #expect(first == check.diagnostics.first)
    }

    @Test func onlyHarmlessDescendantsReceiveAdvice() throws {
        let graph = try makeGraph(
            ["T", "Y", "A", "B", "C", "D"],
            [
                .init("T", "Y"), .init("T", "A"), .init("T", "B"), .init("T", "D"),
                .init("C", "A"), .init("C", "B"), .init("C", "Y"),
            ])
        let question = try graph.totalEffect(of: "T", on: "Y")
        #expect(try question.checkAdjustment(["D"]).isValid)
        let result = try question.checkAdjustment(["A", "B", "D"])
        #expect(!result.isValid)
        #expect(result.diagnostics.map(\.code) == [.openedCollider, .treatmentDescendant])
        #expect(result.diagnostics.filter(\.isAdvisory).map(\.variables) == [["D"]])
    }

    @Test func zeroPartialAndExactLimits() throws {
        let graph = try makeGraph(
            ["T", "Y", "A", "B"], [.init("T", "Y"), .init("A", "T"), .init("A", "B"), .init("B", "Y")])
        let question = try graph.totalEffect(of: "T", on: "Y")
        #expect(throws: CausalGraphError.negativeLimit) { try question.minimalAdjustmentSets(limit: -1) }
        let none = try question.minimalAdjustmentSets(limit: 0)
        #expect(none.hasAdjustmentSet && !none.isComplete && none.sets.isEmpty)
        let one = try question.minimalAdjustmentSets(limit: 1)
        #expect(one.sets == [["A"]] && !one.isComplete)
        let two = try question.minimalAdjustmentSets(limit: 2)
        #expect(two.sets == [["A"], ["B"]] && two.isComplete)
    }

    @Test func aShortListDoesNotEnumerateEveryCombination() throws {
        // Each path offers two choices, so the complete list would have 2^64 entries.
        var variables = ["T", "Y"]
        var arrows: [CausalArrow] = []
        for i in 0..<64 {
            let a = "A\(i)"
            let b = "B\(i)"
            variables += [a, b]
            arrows += [.init(a, "T"), .init(a, b), .init(b, "Y")]
        }
        let graph = try makeGraph(variables, arrows)
        let question = try graph.totalEffect(of: "T", on: "Y")
        let first = try question.minimalAdjustmentSets(limit: 2)
        #expect(first.sets.count == 2 && !first.isComplete)
        #expect(try first.sets.allSatisfy { try question.checkAdjustment($0).isValid })
        let report = try graph.independencies(limit: 1)
        #expect(report.statements.first?.given == (0..<64).map { "A\($0)" })
        #expect(!report.isComplete)
    }
}
