#if os(iOS)
    import SwiftUI
    import UIKit

    // On iPad a tap can select a box without giving SwiftUI keyboard focus.
    // Use a responder scoped to the drawing, only while it has a selection.
    struct GraphKeys: UIViewRepresentable {
        let selection: GraphSelection
        let handle: (KeyEquivalent, Bool) -> Bool

        func makeUIView(context: Context) -> Responder { Responder() }

        func updateUIView(_ view: Responder, context: Context) {
            view.handle = handle
            if view.selection != selection {
                view.selection = selection
                if view.window != nil { view.becomeFirstResponder() }
            }
        }

        final class Responder: UIView {
            var selection = GraphSelection.none
            var handle: ((KeyEquivalent, Bool) -> Bool)?

            override var canBecomeFirstResponder: Bool { true }

            override func didMoveToWindow() {
                super.didMoveToWindow()
                if window != nil { becomeFirstResponder() }
            }

            override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
                guard let key = presses.first?.key,
                    key.modifierFlags.intersection([.command, .control, .alternate]).isEmpty,
                    let equivalent = equivalent(key),
                    handle?(equivalent, key.modifierFlags.contains(.shift)) == true
                else {
                    super.pressesBegan(presses, with: event)
                    return
                }
            }

            private func equivalent(_ key: UIKey) -> KeyEquivalent? {
                switch key.keyCode {
                case .keyboardLeftArrow: .leftArrow
                case .keyboardRightArrow: .rightArrow
                case .keyboardUpArrow: .upArrow
                case .keyboardDownArrow: .downArrow
                case .keyboardEscape: .escape
                case .keyboardDeleteOrBackspace, .keyboardDeleteForward: .delete
                case .keyboardTab: .tab
                case .keyboardReturnOrEnter, .keyboardSpacebar: .return
                default: key.charactersIgnoringModifiers.lowercased() == "d" ? "d" : nil
                }
            }
        }
    }
#endif
