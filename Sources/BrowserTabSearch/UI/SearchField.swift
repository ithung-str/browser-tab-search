import AppKit
import SwiftUI

/// AppKit-backed search field. SwiftUI's TextField proved unreliable inside a
/// non-activating panel — it would show typed text without writing the binding,
/// so ranking ran on a stale query. NSTextField reports every keystroke via its
/// delegate (controlTextDidChange) and routes arrows/enter/escape through
/// doCommandBySelector, both of which are rock-solid.
struct SearchField: NSViewRepresentable {
    @ObservedObject var viewModel: SearchViewModel

    func makeCoordinator() -> Coordinator { Coordinator(viewModel: viewModel) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 22)
        field.placeholderString = "Search tabs…"
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.stringValue = viewModel.query
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        // Keep the field in sync when the query is reset programmatically (e.g. on show).
        if field.stringValue != viewModel.query {
            field.stringValue = viewModel.query
        }
        // Refocus each time the panel is shown (showCount bumps on every open).
        if context.coordinator.lastShownCount != viewModel.showCount {
            context.coordinator.lastShownCount = viewModel.showCount
            DispatchQueue.main.async { [weak field] in
                guard let field, let window = field.window else { return }
                window.makeFirstResponder(field)
                field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.count, length: 0)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let viewModel: SearchViewModel
        var lastShownCount = -1

        init(viewModel: SearchViewModel) { self.viewModel = viewModel }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            viewModel.query = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)):
                viewModel.moveSelection(by: 1); return true
            case #selector(NSResponder.moveUp(_:)):
                viewModel.moveSelection(by: -1); return true
            case #selector(NSResponder.insertNewline(_:)):
                // Plain Return: focus the selection, or web-search on no match.
                // Cmd+Return is caught by SearchPanel's key monitor (an unbound
                // Cmd+key combo never reaches the field editor as insertNewline).
                viewModel.submit(); return true
            case #selector(NSResponder.cancelOperation(_:)):
                viewModel.onDismiss(); return true
            default:
                return false
            }
        }
    }
}
