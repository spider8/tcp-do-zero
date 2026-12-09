import Foundation

public enum HighlightKind: Sendable, Hashable {
    case keyword, type, function, string, number, comment, regex, punctuation, op
    /// Chaves de objeto em valores formatados.
    case key
}

public struct HighlightSpan: Sendable, Hashable {
    /// Faixa em unidades UTF-16, como o NSString conta.
    public let range: NSRange
    public let kind: HighlightKind
}

/// Realce léxico simples, linha a linha não: lê o texto inteiro uma vez.
public enum Highlighter {
    static let keywords: Set<String> = [
        "let", "const", "var", "function", "return", "if", "else", "while", "for", "do", "break",
        "continue", "new", "throw", "try", "catch", "finally", "class", "extends", "of", "in",
        "typeof", "instanceof", "switch", "case", "default", "this", "null", "undefined", "true",
        "false", "void", "type", "interface", "as", "readonly", "declare", "export", "import",
        "static", "private", "public", "protected", "implements", "enum", "get", "set", "async", "await", "yield", "delete", "super",
    ]
    static let builtinTypes: Set<String> = [
        "string", "number", "boolean", "any", "unknown", "never", "object", "bigint", "symbol",
    ]

    // MARK: TypeScript

    public static func typeScript(_ text: String, keysBeforeColon: Bool = false) -> [HighlightSpan] {
        let u = Array(text.utf16)
        var spans: [HighlightSpan] = []
        var i = 0
        var lastSignificant: UInt16 = 0
        var lastWord = ""
        func add(_ start: Int, _ end: Int, _ kind: HighlightKind) {
            spans.append(HighlightSpan(range: NSRange(location: start, length: end - start), kind: kind))
        }
        func followedByColon(_ end: Int) -> Bool {
            var j = end
            while j < u.count, u[j] == 0x20 { j += 1 }
            return j < u.count && u[j] == 0x3A
        }
        func regexAllowed() -> Bool {
            if lastSignificant == 0 { return true }
            if ["return", "typeof", "case", "of", "in"].contains(lastWord) { return true }
            return "(,=:[!&|?{};+-*%<>~^".utf16.contains(lastSignificant)
        }
        while i < u.count {
            let c = u[i]
            let start = i
            if c == 0x2F, i + 1 < u.count, u[i + 1] == 0x2F { // //
                while i < u.count, u[i] != 0x0A { i += 1 }
                add(start, i, .comment)
                continue
            }
            if c == 0x2F, i + 1 < u.count, u[i + 1] == 0x2A { // /*
                i += 2
                while i + 1 < u.count, !(u[i] == 0x2A && u[i + 1] == 0x2F) { i += 1 }
                i = min(u.count, i + 2)
                add(start, i, .comment)
                continue
            }
            if c == 0x22 || c == 0x27 || c == 0x60 { // " ' `
                i += 1
                while i < u.count, u[i] != c {
                    if u[i] == 0x5C { i += 1 }
                    else if u[i] == 0x0A, c != 0x60 { break }
                    i += 1
                }
                i = min(u.count, i + 1)
                add(start, i, keysBeforeColon && followedByColon(i) ? .key : .string)
                lastSignificant = c; lastWord = ""
                continue
            }
            if c == 0x2F, regexAllowed() { // regex literal
                var j = i + 1
                var inClass = false
                var closed = false
                while j < u.count, u[j] != 0x0A {
                    if u[j] == 0x5C { j += 2; continue }
                    if u[j] == 0x5B { inClass = true }
                    else if u[j] == 0x5D { inClass = false }
                    else if u[j] == 0x2F, !inClass { closed = true; break }
                    j += 1
                }
                if closed {
                    j += 1
                    while j < u.count, isIdentPart(u[j]) { j += 1 }
                    add(start, j, .regex)
                    i = j
                    lastSignificant = 0x2F; lastWord = ""
                    continue
                }
            }
            if isDigit(c) || (c == 0x2E && i + 1 < u.count && isDigit(u[i + 1])) {
                while i < u.count, isIdentPart(u[i]) || u[i] == 0x2E { i += 1 }
                add(start, i, .number)
                lastSignificant = 0x30; lastWord = ""
                continue
            }
            if isIdentStart(c) {
                while i < u.count, isIdentPart(u[i]) { i += 1 }
                let word = String(utf16CodeUnits: Array(u[start..<i]), count: i - start)
                var j = i
                while j < u.count, u[j] == 0x20 { j += 1 }
                if keysBeforeColon, followedByColon(i) { add(start, i, .key) }
                else if keywords.contains(word) { add(start, i, .keyword) }
                else if builtinTypes.contains(word) { add(start, i, .type) }
                else if j < u.count, u[j] == 0x28 { add(start, i, .function) }
                else if let f = word.unicodeScalars.first, CharacterSet.uppercaseLetters.contains(f) { add(start, i, .type) }
                lastSignificant = 0x61; lastWord = word
                continue
            }
            if c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D { i += 1; continue }
            if "{}()[];,.".utf16.contains(c) { add(start, i + 1, .punctuation) }
            else { add(start, i + 1, .op) }
            lastSignificant = c; lastWord = ""
            i += 1
        }
        return spans
    }

    // MARK: Valores formatados (saídas esperadas e obtidas)

    public static func value(_ text: String) -> [HighlightSpan] {
        typeScript(text, keysBeforeColon: true)
    }

    // MARK: Classes de caractere

    static func isDigit(_ c: UInt16) -> Bool { c >= 0x30 && c <= 0x39 }

    static func isIdentStart(_ c: UInt16) -> Bool {
        (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F || c == 0x24 || c >= 0xC0
    }

    static func isIdentPart(_ c: UInt16) -> Bool { isIdentStart(c) || isDigit(c) }
}
