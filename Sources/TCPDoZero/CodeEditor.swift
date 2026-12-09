import AppKit
import TCPCore
import SwiftUI

@MainActor
enum CodePalette {
    static func color(_ kind: HighlightKind) -> NSColor {
        switch kind {
        case .keyword: NSColor(TokenPalette.keyword)
        case .type: NSColor(TokenPalette.type)
        case .function, .key: NSColor(TokenPalette.identifier)
        case .string: NSColor(TokenPalette.string)
        case .number: NSColor(TokenPalette.number)
        case .comment: NSColor(Theme.tertiary)
        case .regex, .op: NSColor(TokenPalette.op)
        case .punctuation: NSColor(TokenPalette.punctuation)
        }
    }

    static let text = NSColor(Theme.text)
    static func font(_ size: CGFloat = 13) -> NSFont { NSFont.monospacedSystemFont(ofSize: size, weight: .regular) }

    /// TypeScript colorido para mostrar fora do editor (a solução, valores dos testes).
    static func attributed(_ code: String, size: CGFloat = 12) -> AttributedString {
        attributed(code, spans: Highlighter.typeScript(code), size: size)
    }

    static func attributed(_ code: String, spans: [HighlightSpan], size: CGFloat = 12) -> AttributedString {
        let ns = NSMutableAttributedString(string: code, attributes: [
            .foregroundColor: text,
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .regular),
        ])
        for span in spans where NSMaxRange(span.range) <= ns.length {
            ns.addAttribute(.foregroundColor, value: color(span.kind), range: span.range)
        }
        return (try? AttributedString(ns, including: \.appKit)) ?? AttributedString(code)
    }
}

/// Uma marca numa linha do editor: erro de sintaxe, ou a linha que lançou a exceção.
struct LineMark: Equatable {
    let line: Int
    let message: String
}

/// Pedido para levar o cursor até uma linha. Cada pedido é novo, mesmo para a mesma linha.
struct LineReveal: Equatable {
    let line: Int
    private let id = UUID()

    init(line: Int) { self.line = line }
}

/// Editor de TypeScript: realce, números de linha, ⌘/ comenta com `//` e ⌘↩ chama `onRun`.
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    var marks: [LineMark] = []
    /// Linha a destacar, por exemplo a do passo escolhido no teste.
    var focusLine: Int?
    var editable = true
    var revealLine: LineReveal?
    /// Margem com números de linha; editores pequenos dentro do texto podem dispensar.
    var lineNumbers = true
    var fontSize: CGFloat = 13
    var onRun: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let template = NSTextView.scrollableTextView()
        let tv = template.documentView as! NSTextView
        let scroll = PassthroughScrollView()
        // Desde o macOS 14 as views não recortam o próprio desenho: sem isto, a linha da margem
        // de números escapa do editor e sobe até a barra da janela.
        scroll.clipsToBounds = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true

        let editor = EditorTextView(frame: tv.frame, textContainer: tv.textContainer)
        editor.autoresizingMask = tv.autoresizingMask
        editor.minSize = tv.minSize
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = true
        editor.textContainer?.widthTracksTextView = false
        editor.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.font = CodePalette.font(fontSize)
        editor.textColor = CodePalette.text
        editor.backgroundColor = .clear
        editor.drawsBackground = false
        editor.insertionPointColor = NSColor(Theme.link)
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.smartInsertDeleteEnabled = false
        editor.allowsUndo = true
        editor.usesFindBar = true
        editor.isIncrementalSearchingEnabled = true
        editor.textContainerInset = NSSize(width: 6, height: 10)
        editor.typingAttributes = [.font: CodePalette.font(fontSize), .foregroundColor: CodePalette.text]
        editor.delegate = context.coordinator
        editor.onRun = { [weak coordinator = context.coordinator] in coordinator?.parent.onRun?() }
        scroll.documentView = editor

        context.coordinator.textView = editor
        if lineNumbers {
            let ruler = LineNumberRuler(textView: editor)
            ruler.clipsToBounds = true
            scroll.verticalRulerView = ruler
            scroll.hasVerticalRuler = true
            scroll.rulersVisible = true
            context.coordinator.ruler = ruler
        }
        editor.string = text
        context.coordinator.rehighlight()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let tv = c.textView else { return }
        tv.isEditable = editable
        if tv.string != text {
            let selection = tv.selectedRanges
            tv.string = text
            c.rehighlight()
            let length = (text as NSString).length
            tv.selectedRanges = selection.map { r in
                let range = r.rangeValue
                return NSValue(range: NSRange(location: min(range.location, length), length: 0))
            }
        }
        if c.appliedMarks != marks || c.appliedFocus != focusLine {
            c.appliedMarks = marks
            c.appliedFocus = focusLine
            c.paintLines()
        }
        if let request = revealLine, c.revealed != request {
            c.revealed = request
            c.reveal(line: request.line)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeEditor
        weak var textView: EditorTextView?
        weak var ruler: LineNumberRuler?
        var appliedMarks: [LineMark] = []
        var appliedFocus: Int?
        var revealed: LineReveal?

        init(_ parent: CodeEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            parent.text = tv.string
            rehighlight()
        }

        func rehighlight() {
            guard let tv = textView, let storage = tv.textStorage else { return }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            let font = CodePalette.font(parent.fontSize)
            storage.setAttributes([.font: font, .foregroundColor: CodePalette.text], range: full)
            for span in Highlighter.typeScript(tv.string) where NSMaxRange(span.range) <= storage.length {
                storage.addAttribute(.foregroundColor, value: CodePalette.color(span.kind), range: span.range)
                if span.kind == .comment {
                    storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask), range: span.range)
                }
            }
            storage.endEditing()
            paintLines()
            ruler?.needsDisplay = true
        }

        /// Fundo nas linhas marcadas, como atributo temporário: não entra no desfazer.
        func paintLines() {
            guard let tv = textView, let lm = tv.layoutManager else { return }
            let ns = tv.string as NSString
            lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: ns.length))
            for mark in parent.marks {
                if let r = ns.rangeOfLine(mark.line) {
                    lm.addTemporaryAttribute(.backgroundColor, value: NSColor(Theme.fail).withAlphaComponent(0.16), forCharacterRange: r)
                }
            }
            if let line = parent.focusLine, let r = ns.rangeOfLine(line) {
                lm.addTemporaryAttribute(.backgroundColor, value: NSColor(Theme.link).withAlphaComponent(0.18), forCharacterRange: r)
            }
            ruler?.marks = Dictionary(parent.marks.map { ($0.line, $0.message) }, uniquingKeysWith: { a, _ in a })
            ruler?.focusLine = parent.focusLine
            ruler?.needsDisplay = true
        }

        func reveal(line: Int) {
            guard let tv = textView, let r = (tv.string as NSString).rangeOfLine(line) else { return }
            tv.window?.makeFirstResponder(tv)
            tv.setSelectedRange(NSRange(location: r.location, length: 0))
            tv.scrollRangeToVisible(r)
            tv.showFindIndicator(for: r)
        }
    }
}

extension NSString {
    /// Faixa da linha `line` (contando de 1), sem a quebra de linha.
    func rangeOfLine(_ line: Int) -> NSRange? {
        guard line >= 1 else { return nil }
        var current = 1
        var location = 0
        while current < line {
            let r = range(of: "\n", options: [], range: NSRange(location: location, length: length - location))
            if r.location == NSNotFound { return nil }
            location = r.location + 1
            current += 1
        }
        let end = range(of: "\n", options: [], range: NSRange(location: location, length: length - location))
        let stop = end.location == NSNotFound ? length : end.location
        return NSRange(location: location, length: stop - location)
    }
}

/// NSTextView com a edição de código que se espera: Tab vira dois espaços, Enter mantém a
/// indentação (e entra um nível depois de "{" ou "("), e "}" ou ")" volta um nível.
final class EditorTextView: NSTextView {
    private let indent = "  "
    private static let closing: [Character: String] = ["(": ")", "{": "}", "[": "]"]
    var onRun: (() -> Void)?

    override func insertTab(_ sender: Any?) {
        if selectedRange().length > 0 { shiftLines(by: 1) } else { insertText(indent, replacementRange: selectedRange()) }
    }

    override func insertBacktab(_ sender: Any?) { shiftLines(by: -1) }

    override func insertNewline(_ sender: Any?) {
        let ns = string as NSString
        let caret = selectedRange().location
        let lineRange = ns.lineRange(for: NSRange(location: caret, length: 0))
        let before = ns.substring(with: NSRange(location: lineRange.location, length: caret - lineRange.location))
        var leading = String(before.prefix { $0 == " " || $0 == "\t" })
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        if let open = trimmed.last, open == "(" || open == "{" || open == "[" {
            leading += indent
            let after = caret < ns.length ? ns.substring(with: NSRange(location: caret, length: 1)) : ""
            if after == Self.closing[open] {
                let closing = String(leading.dropLast(indent.count))
                insertText("\n" + leading + "\n" + closing, replacementRange: selectedRange())
                setSelectedRange(NSRange(location: caret + 1 + (leading as NSString).length, length: 0))
                return
            }
        }
        insertText("\n" + leading, replacementRange: selectedRange())
    }

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        if let s = insertString as? String, s == ")" || s == "}" || s == "]" {
            let ns = string as NSString
            let caret = selectedRange().location
            let lineRange = ns.lineRange(for: NSRange(location: caret, length: 0))
            let before = ns.substring(with: NSRange(location: lineRange.location, length: caret - lineRange.location))
            if !before.isEmpty, before.allSatisfy({ $0 == " " }), before.count >= indent.count {
                let r = NSRange(location: caret - indent.count, length: indent.count)
                super.insertText(s, replacementRange: NSRange(location: r.location, length: r.length + selectedRange().length))
                return
            }
        }
        super.insertText(insertString, replacementRange: replacementRange)
    }

    /// ⌘/ comenta ou descomenta as linhas selecionadas.
    @objc func toggleComment(_ sender: Any?) {
        let ns = string as NSString
        let lines = ns.lineRange(for: selectedRange())
        let block = ns.substring(with: lines)
        var parts = block.components(separatedBy: "\n")
        let hasTrailingNewline = parts.last == ""
        if hasTrailingNewline { parts.removeLast() }
        let allCommented = parts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        let changed = parts.map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return line }
            if allCommented {
                guard let r = line.range(of: "// ") ?? line.range(of: "//") else { return line }
                return line.replacingCharacters(in: r, with: "")
            }
            let lead = line.prefix { $0 == " " }
            return lead + "// " + line.dropFirst(lead.count)
        }
        let result = changed.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        if shouldChangeText(in: lines, replacementString: result) {
            replaceCharacters(in: lines, with: result)
            didChangeText()
            setSelectedRange(NSRange(location: lines.location, length: (result as NSString).length - (hasTrailingNewline ? 1 : 0)))
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, event.charactersIgnoringModifiers == "/" {
            toggleComment(nil)
            return true
        }
        if flags == .command, event.keyCode == 36 || event.keyCode == 76, let onRun, window?.firstResponder === self {
            onRun()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func shiftLines(by delta: Int) {
        let ns = string as NSString
        let lines = ns.lineRange(for: selectedRange())
        let block = ns.substring(with: lines)
        var parts = block.components(separatedBy: "\n")
        let hasTrailingNewline = parts.last == ""
        if hasTrailingNewline { parts.removeLast() }
        let changed = parts.map { line -> String in
            if delta > 0 { return line.isEmpty ? line : indent + line }
            let remove = min(indent.count, line.prefix { $0 == " " }.count)
            return String(line.dropFirst(remove))
        }
        let result = changed.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        if shouldChangeText(in: lines, replacementString: result) {
            replaceCharacters(in: lines, with: result)
            didChangeText()
            setSelectedRange(NSRange(location: lines.location, length: (result as NSString).length))
        }
    }
}

/// Um editor dentro de algo que rola não deve prender a roda do mouse: rolagem vertical sem
/// nada a rolar aqui segue adiante.
final class PassthroughScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        let vertical = abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX)
        let canScroll = (documentView?.frame.height ?? 0) > contentView.bounds.height + 1
        if vertical, !canScroll {
            nextResponder?.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

/// Números de linha na margem, com as linhas de erro em vermelho.
final class LineNumberRuler: NSRulerView {
    weak var textView: NSTextView?
    var marks: [Int: String] = [:]
    var focusLine: Int?

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 40
        NotificationCenter.default.addObserver(self, selector: #selector(redraw), name: NSView.boundsDidChangeNotification, object: textView.enclosingScrollView?.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(redraw), name: NSText.didChangeNotification, object: textView)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) não é usado") }

    @objc private func redraw() { needsDisplay = true }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        NSColor(Theme.panel).setFill()
        bounds.fill()

        let ns = tv.string as NSString
        let visible = tv.visibleRect
        let glyphs = lm.glyphRange(forBoundingRect: visible, in: tc)
        let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)

        // Número da primeira linha visível.
        var line = 1
        if chars.location > 0 {
            let prefix = ns.substring(to: chars.location)
            line = prefix.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        var index = chars.location
        let y0 = convert(NSPoint.zero, from: tv).y + tv.textContainerInset.height

        func draw(_ n: Int, at rectY: CGFloat, height: CGFloat) {
            let color: NSColor
            if marks[n] != nil { color = NSColor(Theme.fail) }
            else if n == focusLine { color = NSColor(Theme.link) }
            else { color = NSColor(Theme.tertiary) }
            let label = NSAttributedString(string: "\(n)", attributes: [.font: font, .foregroundColor: color])
            let size = label.size()
            label.draw(at: NSPoint(x: ruleThickness - size.width - 8, y: y0 + rectY + (height - size.height) / 2))
            if marks[n] != nil {
                NSColor(Theme.fail).setFill()
                NSBezierPath(ovalIn: NSRect(x: 4, y: y0 + rectY + height / 2 - 3, width: 6, height: 6)).fill()
            }
        }

        while index < NSMaxRange(chars) {
            let lineRange = ns.lineRange(for: NSRange(location: index, length: 0))
            let glyph = lm.glyphIndexForCharacter(at: lineRange.location)
            let frag = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            draw(line, at: frag.minY, height: frag.height)
            index = NSMaxRange(lineRange)
            line += 1
        }
        // Linha vazia no fim do texto.
        if ns.length == 0 || ns.hasSuffix("\n") {
            let frag = lm.extraLineFragmentRect
            if frag.height > 0 { draw(line, at: frag.minY, height: frag.height) }
        }
    }
}
