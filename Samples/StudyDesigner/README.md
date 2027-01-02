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

## Plan a regression from a graph

Choose **Plan from a graph**. Start with the tutoring example, or open the **File** menu on **Study**
or **Edit**. Choose **New graph** for a blank study or **Open graph file** to read Study Designer
JSON or DAGitty text. DAGitty supplies no effect sizes, so each arrow starts at 0.2.

If the file names several causes or outcomes, choose one of each on **Study**. The planner
estimates the effect of one cause on one outcome. It leaves an ambiguous choice blank until
you decide. If the only outcome is also one of several causes, the planner keeps it as the
outcome and considers the other causes. The same rule applies to a single cause and several
outcomes. You can save the graph before answering.

### Edit and save a graph

1. On **Edit**, choose **Add variable**, enter a name and choose **Apply**. Add a second variable
   before choosing **Add arrow**. Select the start and end of the arrow and enter its effect.
2. Select a variable to rename it or an arrow to change its endpoints, direction or effect.
   Choose **Apply** to make the changes together, or go back to cancel.
3. **Remove variable** also removes its arrows. Both **Remove variable** and **Remove arrow**
   take effect immediately. Use **Undo** and **Redo** on **Study** or **Edit**.
   **Arrange graph** places variables in rows.
4. Choose **Save graph as** in the **File** menu to save a version 1 JSON file. You can save even
   an empty graph. Leave the number of people or target blank if you have not decided yet.
   Closing the sheet keeps the draft in this window. Save a copy before closing the window.

### Edit the drawing

On **Graph**, select a variable or the number on an arrow. Use the pencil to edit the selection.
The **Edit** tab offers the same changes to variables and arrows without dragging.

- Drag the middle of a box to move it. Leave space between boxes.
- Drag from a box edge to another box to draw an arrow. To reconnect an arrow, select it and
  drag either end to a different box. Reconnecting keeps the effect.
- Use Tab and Shift-Tab to move between variables and effects. The arrow keys move a variable.
  Return opens the editor. Press D with a graph item focused to remove it, or use Delete on
  Mac. Escape cancels a drag.
- Choose **Undo** to reverse a drag in one step. Command-Z undoes and Shift-Command-Z redoes.

### Check the proposed study

- On **Study**, choose the cause and outcome, enter the number of people and target power, and
  select the measured variables to adjust for. Compare the total effect with the estimate that
  the regression would give in a large study. Both use standard deviations.
- On **Graph**, solid blue arrows carry the effect. Dashed orange arrows highlight the first
  problem with the selected adjustment. If several paths cause problems, choose which one to
  highlight. Expand **Variables and arrows** for a text description and the exact effects.
  If boxes overlap, the view arranges them in rows. Moving a box then saves those visible
  positions in the draft. The graph lists up to 100 predicted independencies.
- On **Compare**, choose a row to inspect it on **Study**. Valid choices come first. An invalid
  choice can have high power to detect the wrong effect. In the tutoring example, choose
  **No adjustment**. The estimate is 0.36, but the total effect is 0.20 because prior grade
  affects both tutoring and score.
- Under **Measured variables**, turn off **Prior grade**. No adjustment now works. Try measuring
  the grade or assigning tutoring at random. Each change includes its suggested adjustments.
  **Undo** restores the previous design. The app does not check whether random assignment is
  practical or ethical.

### Try a front-door analysis

1. In the tutoring example, remove the direct arrow from Tutoring to Score on **Graph**.
2. On **Study**, expand **Measured variables** and turn off Prior grade. Grade affects both
   tutoring and score. Without it, no choice of measured variables removes the bias by adjustment.
3. Open **Compare**. The only effect of tutoring on score now passes through Practice. The first
   regression predicts practice from tutoring. The second predicts score from tutoring and practice.
   Multiply the tutoring coefficient in the first (0.4) by the practice coefficient in the second (0.2).
   The total effect is 0.08 standard deviations of score per standard deviation of tutoring.

This conclusion depends on the missing arrows. A direct effect of tutoring on score or an omitted
common cause of practice and score could invalidate it. Restore the direct arrow to see the difference.
With several intermediate variables, the app adds the products for all of them. Other variables may
be needed in the last regression. This method gives no sample size or transfer to the planner.
You can still explore changes to the study design.

### Transfer a regression

The planner can use the selected analysis only if it estimates the total effect, the model has a
positive spread and the absolute effect exceeds 1e-9. A different analysis may still work if
adjustment does not.

Choose **Plan this study** to transfer the regression, number of people and target. A gain is the
improvement for one standard deviation more of the cause. The planner labels a decrease as a
decrease and uses its positive magnitude. It keeps the score SD if it gives a valid gain, otherwise
it uses 10 points. The test starts one-sided at 0.025. The planner keeps **Uncertain gain** on or off
and sets the SD of plausible gains to half the gain, with a minimum of 1e-9 points.

Once you transfer a regression, you can switch to a study of means and back using **Design**.
The planner keeps the latest shared values, including the gain, spread, uncertainty, test settings,
size and target. Only the regression uses the cause, outcome and adjustment variables from the graph.

In the tutoring example, adjust for prior grade and exam version. With a score SD of 10 the gain is
2 points. At 150 people, power is 85.1%. The study needs 132 people for 80% power or 230 for an 80%
chance of success with a gain SD of 1 point. Adjusting for prior grade alone needs 178 for 80% power.

The cause varies more in some studies than in others. The planner assumes normally distributed
variables and averages power over this variation. The standard error shown is the square root of
the mean squared standard error. The estimates chart uses it to put the test statistic in points.
The .NET sample uses a fixed set of angles to average regression power. For small studies at strict
significance levels, the chance of detection can change sharply between those angles. Swift takes
more samples near that change. At level 0.000001 with four people, no adjustments and a gain 1,000
times the coefficient spread, this gives 91.1% power instead of 92.1%. The
[regression tests](Tests/GraphPlanTests.swift) check this case against an independent calculation
and check the shared .NET cases at their original tolerances.

For the regression example in **Show code**, include [RegressionTest.swift](Core/RegressionTest.swift)
in the same target as the code.

## Edit a causal graph in the core

The [graph editor](Core/GraphEditor.swift) and [file reader](Core/GraphFile.swift) run without a window.
The examples below edit variables and arrows in the core.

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
variables in rows of up to three, with each effect below its causes. The optional `lines` field keeps
extra height after a removal until the next arrangement.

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
