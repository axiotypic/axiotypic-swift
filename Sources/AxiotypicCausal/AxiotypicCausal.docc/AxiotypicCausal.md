# ``AxiotypicCausal``

Check a proposed adjustment for a total effect and find alternatives using a directed acyclic graph.

## Overview

Each arrow in a ``CausalGraph`` represents a direct effect you assume. The graph can tell you which comparisons
would identify a total effect under those assumptions. It cannot establish that the assumptions are true
or tell you how large the effect is.

Consider tutoring and exam results. Students' prior grades affect whether they take tutoring and whether
they pass. Tutoring also changes how much they practice. Both tutoring and passing affect whether students
reply to a survey.

```swift
import AxiotypicCausal

let graph = try CausalGraph(
    variables: ["prior", "tutoring", "practice", "passed", "reply"].map { CausalVariable($0) },
    arrows: [
        .init("prior", "tutoring"), .init("prior", "passed"),
        .init("tutoring", "practice"), .init("practice", "passed"),
        .init("tutoring", "passed"), .init("tutoring", "reply"), .init("passed", "reply"),
    ])

let effect = try graph.totalEffect(of: "tutoring", on: "passed")
let unadjusted = try effect.checkAdjustment([])
let path = unadjusted.diagnostics.first?.path  // tutoring ← prior → passed
let adjusted = try effect.checkAdjustment(["prior"])
print(adjusted.isValid)  // true
```

A total effect includes changes that work through intermediate variables. Holding prior grade fixed
blocks the path through a common cause. Holding practice fixed would also block part of the total effect.
Restricting the comparison to students who replied would open a path through a shared result, called a
collider. Holding a descendant of the collider fixed can also open that path.

## Read a check

Use ``AdjustmentCheck/isValid`` for the verdict. Each ``AdjustmentDiagnostic`` identifies the variables
involved. A path lists its variables in traversal order and keeps each arrow's original direction.
For a collider, ``CausalPath/openingRoutes`` shows how an input opened the path.

Advice alone leaves a check valid. For example, if no directed path leads from the proposed cause to the
outcome, the graph implies zero total effect. Check the arrow directions. A noncausal path can still
require adjustment.

Declare an unmeasured variable with `CausalVariable("resources", isLatent: true)`. It can lie on a path
but cannot serve as a measured input or endpoint. If an unmeasured common cause points directly to both
endpoints, no set of measured variables can block that path.

## Compare adjustment sets

```swift
let possible = try effect.hasAdjustmentSet()
let choices = try effect.minimalAdjustmentSets(limit: 10)
print(choices.sets)  // [["prior"]]
let optimal = try effect.optimalAdjustmentSet()
```

A minimal set stops working if you remove any member. Several minimal sets may work, and their sizes can
differ. Use ``TotalEffectQuestion/findAdjustmentSet()`` if you only need one.

The optimal set uses the parents of the outcome and of the variables carrying the effect, subject to
the adjustment rules. It may include extra predictors. In a fully observed linear model, this choice
minimizes the variance of the least-squares estimate in large samples. If the set needs an unmeasured
variable or there is no directed causal path, the method returns nil. A valid empty array means you
can compare the groups without adjustment.

## Check independence

``CausalGraph/isDSeparated(_:_:given:)`` tests whether holding certain variables fixed blocks all paths
between a pair. Use ``CausalGraph/openPath(from:to:given:)`` to see an example of a path that stays open.

``CausalGraph/independencies(limit:)`` lists predictions for measured pairs. Each statement gives a
smallest set to hold fixed. If two sets have the same size, the one with the earliest differing variable
in declaration order comes first.

Both list searches require a nonnegative limit. Check `isComplete` before treating a list as exhaustive.
A zero limit still tells you whether the search omitted any results. Cancel the calling Swift task to
stop a search. Cancellation throws `CancellationError`.

## Identify an effect through intermediate variables

Suppose prior grade is unmeasured. If all the effect of tutoring on passing goes through practice,
the front-door rule may identify the effect even when no adjustment works. The example above has
a direct arrow from tutoring to passing, so practice alone misses that path.

```swift
let check = try effect.checkFrontDoor(["practice"])
print(check.isValid)  // false
print(check.diagnostics.first?.path?.variables ?? [])  // ["tutoring", "passed"]
```

Use ``TotalEffectQuestion/findFrontDoorSet()`` to search for a measured set. Every directed
path from the treatment to the outcome must pass through the set. No open path starting with
an arrow into the treatment may connect it to the set. Holding the treatment fixed must block all back-door paths from
the set to the outcome. A set can include variables outside the causal paths.

The search can return more variables than necessary. A missing set rules out this criterion only.
The graph cannot tell you whether the data cover the combinations of treatment and intermediate
values needed for estimation.

## Read a DAGitty graph

``DAGitty/read(_:)`` reads directed arrows, variable roles and positions from one `dag` block.
It expands grouped endpoints and chains. For example, the following text gives Grade two outgoing arrows.

```swift
let file = try DAGitty.read("dag { Grade -> {Tutoring Score} Tutoring -> Score }")
for arrow in file.arrows {
    print(file.variables[arrow.from].name, "→", file.variables[arrow.to].name)
}
```

A ``DAGittyError`` gives a line and column, both starting at one. The column counts UTF-16 code units.

Like .NET, the reader keeps names with different Unicode sequences distinct. For example, a single
`é` and an `e` followed by a combining accent can name different variables. ``CausalGraph`` uses Swift
string equality and rejects that pair as duplicate names. To preserve both variables, use
`String(index)` as each graph name and keep the original names for display.

## Topics

### Graphs and paths

- ``CausalGraph``
- ``CausalGraphError``
- ``CausalVariable``
- ``CausalArrow``
- ``CausalPath``
- ``DAGitty``
- ``DAGittyError``

### Adjustment

- ``TotalEffectQuestion``
- ``AdjustmentCheck``
- ``AdjustmentSets``
- ``AdjustmentDiagnostic``
- ``AdjustmentCode``

### Front-door analysis

- ``FrontDoorCheck``
- ``FrontDoorDiagnostic``
- ``FrontDoorCode``

### Independence

- ``IndependenceStatement``
- ``IndependenceReport``
