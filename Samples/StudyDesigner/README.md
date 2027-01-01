# Study Designer

Study Designer uses `AxiotypicStatistics` to plan a t test. Its core also uses `AxiotypicCausal` to check
adjustment choices in a causal graph. The app runs on macOS 26, iOS 26 and iPadOS 26 or later. It reads
the Swift package in this checkout. The app is separate from the library products.

## Run the sample

1. Open [StudyDesigner.xcodeproj](StudyDesigner.xcodeproj) in Xcode 26 or later.
2. Select the **StudyDesigner** scheme and **My Mac**, an iPhone simulator or an iPad simulator.
3. Choose **Product > Run**. Enter an expected gain in points or choose **Try a 5-point gain**.

The example compares two independent groups of 64 people. If the true gain is 5 points and the standard
deviation of scores is 10 points, the study has 80.1% power. Power is the chance of a significant result
at that particular gain.

Leave **Uncertain gain** on to consider a range of possible gains. The example uses a normal distribution
with mean 5 and standard deviation 3. The chance of a real gain that the study detects is 66.7%.
This probability of success is also called assurance. An 80% chance of success needs 148 people per group.
Turn off **Uncertain gain** to see the smallest gain that would give the target power at the chosen size.

- Use **One group** to compare a mean with a fixed value. For **Paired measurements**, enter the number of
  pairs and the standard deviation of the differences. For two independent groups enter the size of each group.
- **Gain only** uses a one-sided test. **Gain or loss** splits the significance level between both directions.
  Power counts both directions in that case. Success always requires a true gain and a significant gain.
- Enter a size from 2 to 100,000. The table includes the selected size and each recommended size, even if
  the recommendation falls outside the chart. The estimates chart uses the planned standard deviation
  to put the t statistic on a scale of points. The shaded tails show significant results.
  The plausible gains chart shades the share of true gains that the test detects.
- The size search stops at 1,000,000. A target at or above the share of plausible gains that are positive
  is out of reach at every size. A target below that ceiling may still need more than 1,000,000.
- Use **Copy report** to copy a Markdown or HTML report. **Show code** gives you Swift to run in a target
  that imports `AxiotypicStatistics`. Editing an input disables both actions until the next result is ready.

## Edit a causal graph in the core

The [graph editor](Core/GraphEditor.swift) and [file reader](Core/GraphFile.swift) run without a window.
The SwiftUI screen covers the planner. The examples below run in the sample's core.

```swift
import Foundation

let text = "dag { Grade [adjusted] Tutoring [e] Score [o] Grade -> {Tutoring Score} Tutoring -> Score }"
let opened = try GraphFile.read(Data(text.utf8))
var editor = GraphEditor(opened.inputs)
try editor.edit(.effect(1, 2, 0.12))
let saved = try GraphFile.write(editor.inputs)
```

DAGitty files specify arrows but omit effects. Show `opened.note` to explain why each effect starts
at 0.2. If a file names several exposures or outcomes, the editor uses the first of each in variable
order. The editor fits a complete set of coordinates to the page. If any are missing, it arranges all
variables in rows, with each effect below its causes.

The editor reads and writes version 1 of the .NET app's `study-designer-causal-graph` JSON format.
An unfinished question can be saved. Check `inputs.problems` before running an analysis. Files can
contain up to 1,000,000 bytes and 15 variables. A name can have up to 40 UTF-16 code units.

During a drag, display `editor.drawing`. The committed inputs change only when the drag finishes.
Use `hasSameResults(as:)` to keep the current analysis after a move or a change of layout.

## Compare study sizes in the core

Pass the editor's inputs to [CausalAnalyst](Core/CausalAnalyst.swift) from an asynchronous function.
Reuse the analyst to keep the results when a variable moves.

```swift
let analyst = CausalAnalyst()
let analysis = try await analyst.analyze(editor.inputs)
if let best = analysis.best, let size = best.peopleNeeded {
    let names = best.adjusted.compactMap { editor.inputs.graph.variable($0)?.name }
    print(names, size)
}
```

An arrow gives the change in the child, in standard deviations, when its parent increases by one
standard deviation and the child's other parents stay fixed. The model multiplies the effects along
each directed path from cause to outcome, then adds those products. Each variable has variance one.
If its parents explain more than 99.9% of that variance, the analyst keeps the graph checks and
withholds the numerical results.

Under the graph's assumptions, a valid adjustment identifies the total effect. An invalid adjustment
can have high power to detect a different quantity. The analyst reports its regression coefficient
and power but gives it no recommended size. For a valid choice with `k` adjustment variables, the
analyst searches from `k + 4` to 100,000 people for the requested power in a one-sided t test at 2.5%.
Effects of magnitude at most 1e-9 count as zero for this search.

With up to ten measured variables besides the cause and outcome, the analyst compares every subset.
Larger graphs include the current choice, no adjustment, each variable alone, up to 50 minimal sets,
the optimal set when available and the measured causes that do not follow from the treatment.
Check `hasAllChoices` and `hasAllPredictions` before showing the lists as complete.

## Check the sample

Run `swift test --filter StudyDesignerTests` at the root of the checkout. SwiftPM compiles the files in
[Core](Core) without SwiftUI. The tests read the [shared plans](../../test-data/axiotypic-dotnet/study-designer-plans.json).
On macOS they also compile and run the Swift examples and compare their output with the results on the page.
The graph tests check the [shared files](../../test-data/axiotypic-dotnet/study-designer-files.json),
[analyses](../../test-data/axiotypic-dotnet/study-designer-graphs.json) and
[Cholesky factors](../../test-data/axiotypic-dotnet/linear_algebra.json).

Use **Product > Test** in the app scheme on each destination to check input, resizing or rotation,
accessibility and the code sheet. On Xcode 27 with a version 27 destination, the VoiceOver test checks
the spoken label of the gain field. It restores the previous VoiceOver setting. If Xcode cannot start
VoiceOver, it reports this test as skipped.

For a manual check, narrow the Mac window or rotate the device. With VoiceOver on, move through the
inputs, results and table. Check that labels include units, that the chart notes explain the results
without relying on color and that the field messages explain how to correct an invalid entry.
