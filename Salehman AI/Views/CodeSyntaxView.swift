import SwiftUI

// MARK: - Lightweight syntax highlighter

enum CodeSyntax {
    static let base    = Color.white.opacity(0.9)
    static let keyword = Color(red: 0.92, green: 0.46, blue: 0.70)
    static let string  = Color(red: 0.94, green: 0.62, blue: 0.42)
    static let comment = Color(red: 0.42, green: 0.55, blue: 0.50)
    static let number  = Color(red: 0.45, green: 0.78, blue: 0.95)
    static let type    = Color(red: 0.40, green: 0.82, blue: 0.76)

    private static let keywords: Set<String> = [

        "func", "let", "var", "if", "else", "guard", "return", "for", "while", "in", "switch",
        "case", "default", "struct", "class", "enum", "protocol", "extension", "import", "init",
        "deinit", "self", "Self", "nil", "true", "false", "public", "private", "internal",
        "fileprivate", "static", "final", "lazy", "weak", "unowned", "async", "await", "throws",
        "throw", "try", "do", "catch", "defer", "where", "as", "is", "some", "any", "actor",
        "nonisolated", "override", "mutating", "convenience", "required", "associatedtype",
        "typealias", "subscript", "get", "set", "willSet", "didSet", "repeat", "break",
        "continue", "fallthrough", "inout", "operator",

        "def", "from", "function", "const", "new", "void", "int", "float", "double", "bool",
        "string", "null", "undefined", "print", "then", "end", "elif", "lambda", "yield",
        "with", "not", "and", "or", "None", "True", "False",
    ]

    private static let keywordRE: NSRegularExpression? = {
        let body = keywords.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return try? NSRegularExpression(pattern: "\\b(?:\(body))\\b")
    }()
    private static let numberRE = try? NSRegularExpression(pattern: #"\b\d[\d_]*(?:\.\d+)?\b"#)
    private static let typeRE   = try? NSRegularExpression(pattern: #"\b[A-Z][A-Za-z0-9_]*\b"#)
    private static let stringRE = try? NSRegularExpression(pattern: #""(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'"#)
    private static let hashCommentExts: Set<String> = ["py", "rb", "sh", "zsh", "bash", "yml", "yaml", "toml", "r", "pl", "rake", "gemspec"]

    static func highlight(_ line: String, ext: String) -> AttributedString {
        var a = AttributedString(line)
        a.foregroundColor = base
        guard !line.isEmpty else { return a }
        apply(typeRE, &a, line, type)
        apply(numberRE, &a, line, number)
        apply(keywordRE, &a, line, keyword)
        apply(stringRE, &a, line, string)
        applyLineComment(&a, line, ext)
        return a
    }

    /// Add a highlight background to every (case-insensitive) occurrence of `term`
    /// in `line` — used by find-in-file.
    static func markMatches(_ a: inout AttributedString, _ line: String, _ term: String) {
        guard !term.isEmpty else { return }
        var from = line.startIndex
        while let r = line.range(of: term, options: .caseInsensitive, range: from..<line.endIndex) {
            let start = line.distance(from: line.startIndex, to: r.lowerBound)
            let len = line.distance(from: r.lowerBound, to: r.upperBound)
            let chars = a.characters
            if len > 0,
               let lo = chars.index(chars.startIndex, offsetBy: start, limitedBy: chars.endIndex),
               let hi = chars.index(lo, offsetBy: len, limitedBy: chars.endIndex) {
                a[lo..<hi].backgroundColor = Color.yellow.opacity(0.35)
            }
            from = r.upperBound
            if from >= line.endIndex { break }
        }
    }

    private static func apply(_ re: NSRegularExpression?, _ a: inout AttributedString, _ line: String, _ color: Color) {
        guard let re else { return }
        let ns = line as NSString
        for m in re.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            if let r = Range(m.range, in: line) {
                setColor(&a, line, r, color)
            }
        }
    }

    private static func applyLineComment(_ a: inout AttributedString, _ line: String, _ ext: String) {
        let token = hashCommentExts.contains(ext.lowercased()) ? "#" : "//"
        guard let r = line.range(of: token) else { return }
        setColor(&a, line, r.lowerBound..<line.endIndex, comment)
    }

    /// Apply `color` to the character range of `line` (mapped onto the AttributedString).
    private static func setColor(_ a: inout AttributedString, _ line: String, _ range: Range<String.Index>, _ color: Color) {
        let start = line.distance(from: line.startIndex, to: range.lowerBound)
        let len = line.distance(from: range.lowerBound, to: range.upperBound)
        guard len > 0 else { return }
        let chars = a.characters
        guard let lo = chars.index(chars.startIndex, offsetBy: start, limitedBy: chars.endIndex),
              let hi = chars.index(lo, offsetBy: len, limitedBy: chars.endIndex) else { return }
        a[lo..<hi].foregroundColor = color
    }
}

// MARK: - Line-numbered, syntax-highlighted read-only code viewer

struct CodeTextView: View {
    let content: String
    let ext: String
    var searchTerm: String = ""
    var scrollLine: Int? = nil

    private var lines: [String] {
        content.isEmpty ? [] : content.components(separatedBy: "\n")
    }

    private var wraps: Bool { ["md", "markdown", "txt", ""].contains(ext.lowercased()) }

    var body: some View {
        if lines.isEmpty {
            Text("‹empty file›")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let gutter = String(lines.count).count
            ScrollViewReader { proxy in

                ScrollView(wraps ? [.vertical] : [.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                            HStack(alignment: .top, spacing: 12) {
                                Text(String(format: "%\(gutter)d", i + 1))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.26))
                                Text(highlighted(line))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: !wraps, vertical: wraps)
                            }
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(i + 1 == scrollLine ? Color.yellow.opacity(0.10) : .clear)
                            .id(i + 1)
                        }
                    }
                    .padding(.vertical, 8)
                }
                .onChange(of: scrollLine) { _, t in scroll(proxy, to: t) }
                .onAppear { scroll(proxy, to: scrollLine) }
            }
        }
    }

    private func highlighted(_ line: String) -> AttributedString {
        var a = CodeSyntax.highlight(line, ext: ext)
        if !searchTerm.isEmpty { CodeSyntax.markMatches(&a, line, searchTerm) }
        return a
    }

    private func scroll(_ proxy: ScrollViewProxy, to line: Int?) {
        guard let line else { return }

        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.25, 0.46, 0.45, 0.94, duration: 0.20)) { proxy.scrollTo(line, anchor: .center) }
        }
    }
}
