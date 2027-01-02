import Foundation

// A window keeps its graph when the researcher returns to the planner.
// Only an explicit transfer changes the regression that the planner uses.
struct GraphDraft {
    var editor: GraphEditor?
    private(set) var note: String?
    private var saved: CausalInputs?
    var people = ""
    var target = ""

    var hasChanges: Bool { editor?.inputs != saved || hasInvalidText }

    // Blank amounts are valid in a file. Do not silently discard unrecognized text.
    var hasInvalidText: Bool {
        (!people.isEmpty && Self.number(people) == nil) || (!target.isEmpty && Self.number(target) == nil)
    }

    static func number(_ text: String) -> Double? {
        let value = Locale.current.decimalSeparator == "," ? text.replacingOccurrences(of: ",", with: ".") : text
        guard let number = Double(value), number.isFinite else { return nil }
        return number
    }

    static func string(_ value: Double) -> String {
        let text = String(value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    mutating func load(_ opened: OpenedGraph) {
        editor = GraphEditor(opened.inputs)
        note = opened.note
        saved = opened.inputs
        people = opened.inputs.people.map(Self.string) ?? ""
        target = opened.inputs.targetPercent.map(Self.string) ?? ""
    }

    mutating func markSaved(_ snapshot: CausalInputs) {
        saved = snapshot
    }

    mutating func undo() {
        let prior = editor?.inputs
        editor?.undo()
        updateFields(from: prior)
    }

    mutating func redo() {
        let prior = editor?.inputs
        editor?.redo()
        updateFields(from: prior)
    }

    // A graph edit must not erase unfinished text in an unrelated field.
    private mutating func updateFields(from prior: CausalInputs?) {
        guard let current = editor?.inputs else { return }
        if current.people != prior?.people { people = current.people.map(Self.string) ?? "" }
        if current.targetPercent != prior?.targetPercent { target = current.targetPercent.map(Self.string) ?? "" }
    }
}

extension GraphProblem {
    var message: String {
        switch self {
        case .duplicateName: "Choose a name that another variable does not use."
        case .emptyName: "Enter a name for the variable."
        case .longName: "Use at most 40 UTF-16 code units for the name."
        case .controlCharacter: "Remove line breaks and control characters from the name."
        case .tooManyVariables: "A graph can have up to 15 variables."
        case .effectOutOfRange: "Enter an effect from -2 to 2."
        case .repeatedArrow: "An arrow already connects these variables in that direction."
        case .selfArrow: "Choose two different variables for the arrow."
        case .loop: "This arrow would create a loop. There is already a path in the opposite direction."
        case .cannotAdjust: "Adjust only for measured variables other than the cause and outcome."
        case .causeIsOutcome: "Choose a different cause and outcome."
        case .unknownVariable: "A variable is missing from this graph."
        case .unknownArrow: "The arrow is missing from this graph."
        case .tooLarge: "Choose a file of at most 1,000,000 bytes."
        case .unsupportedVersion: "Open a version 1 Study Designer graph."
        case .twoHeadedArrow: "Replace each two-headed arrow with a common cause."
        case .dagittySyntax: "Check the DAGitty syntax."
        case .noVariables: "A DAGitty file must contain a variable."
        case .notAGraph: "Choose a Study Designer graph or a DAGitty text file."
        }
    }
}
