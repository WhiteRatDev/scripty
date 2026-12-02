import Combine
import Runestone
import ScriptableXCore
import SwiftUI
import TreeSitterJavaScriptRunestone
import UIKit

public final class EditorBridge: ObservableObject {
    weak var textView: TextView?

    @Published var findToken = 0
    @Published var reloadToken = 0

    func presentFind() {
        findToken += 1
    }

    func reload() {
        reloadToken += 1
    }

    func insert(_ snippet: String) {
        guard let textView else { return }
        if !textView.isFirstResponder {
            textView.becomeFirstResponder()
        }
        textView.insertText(snippet)
    }

    func dismissKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}

struct CodeEditorView: UIViewRepresentable {
    @ObservedObject var bridge: EditorBridge
    let text: String
    let documentID: UUID
    let settings: AppSettings
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> TextView {
        let textView = TextView()
        textView.backgroundColor = UIColor(hex: 0x0A0C10)
        textView.editorDelegate = context.coordinator
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.spellCheckingType = .no
        textView.keyboardAppearance = .dark
        textView.keyboardType = .asciiCapable
        textView.returnKeyType = .default
        textView.isFindInteractionEnabled = true
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 28, right: 12)
        textView.insertionPointColor = UIColor(hex: 0x8B7CFF)
        textView.selectionBarColor = UIColor(hex: 0x8B7CFF)
        textView.selectionHighlightColor = UIColor(hex: 0x8B7CFF, alpha: 0.25)
        textView.gutterLeadingPadding = 8
        textView.gutterTrailingPadding = 8
        textView.showSpaces = false
        textView.showTabs = false
        context.coordinator.fontSize = settings.editorFontSize
        context.coordinator.load(
            text: text,
            documentID: documentID,
            reloadToken: bridge.reloadToken,
            into: textView,
            settings: settings
        )
        bridge.textView = textView
        return textView
    }

    func updateUIView(_ textView: TextView, context: Context) {
        context.coordinator.parent = self
        bridge.textView = textView

        let fontSize = settings.editorFontSize
        if context.coordinator.fontSize != fontSize {
            context.coordinator.fontSize = fontSize
            textView.theme = EditorTheme(fontSize: CGFloat(fontSize))
        }
        textView.showLineNumbers = settings.editorShowLineNumbers
        textView.showSpaces = settings.editorShowInvisibleCharacters
        textView.showTabs = settings.editorShowInvisibleCharacters
        textView.isLineWrappingEnabled = settings.editorLineWrapping
        textView.indentStrategy = .space(length: max(2, settings.editorTabWidth))

        if context.coordinator.documentID != documentID
            || context.coordinator.reloadToken != bridge.reloadToken {
            context.coordinator.load(
                text: text,
                documentID: documentID,
                reloadToken: bridge.reloadToken,
                into: textView,
                settings: settings
            )
        } else if !textView.isFirstResponder && textView.text != text {
            context.coordinator.load(
                text: text,
                documentID: documentID,
                reloadToken: bridge.reloadToken,
                into: textView,
                settings: settings
            )
        }

        if context.coordinator.findToken != bridge.findToken {
            context.coordinator.findToken = bridge.findToken
            DispatchQueue.main.async {
                textView.findInteraction?.presentFindNavigator(showingReplace: true)
            }
        }
    }

    final class Coordinator: NSObject, TextViewDelegate {
        var parent: CodeEditorView
        var documentID: UUID?
        var reloadToken = -1
        var findToken = 0
        var fontSize: Double = 14
        private var isProgrammatic = false

        init(parent: CodeEditorView) {
            self.parent = parent
        }

        func load(
            text: String,
            documentID: UUID,
            reloadToken: Int,
            into textView: TextView,
            settings: AppSettings
        ) {
            isProgrammatic = true
            let state = TextViewState(
                text: text,
                theme: EditorTheme(fontSize: CGFloat(settings.editorFontSize)),
                language: .javaScript
            )
            textView.setState(state, addUndoAction: false)
            textView.lineEndings = .lf
            textView.selectedRange = NSRange(location: 0, length: 0)
            self.documentID = documentID
            self.reloadToken = reloadToken
            self.fontSize = settings.editorFontSize
            isProgrammatic = false
        }

        func textViewDidChange(_ textView: TextView) {
            guard !isProgrammatic else { return }
            parent.onChange(textView.text)
        }
    }
}
