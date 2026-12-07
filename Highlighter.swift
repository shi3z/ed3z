import Cocoa

extension Notification.Name { static let edFileChanged = Notification.Name("EdFileChanged") }

enum Lang {
    case python, rust, go, json, markdown, latex
    static func detect(_ url: URL?) -> Lang? {
        switch url?.pathExtension.lowercased() ?? "" {
        case "py", "pyw", "pyi": return .python
        case "rs": return .rust
        case "go": return .go
        case "json", "jsonl", "ndjson": return .json
        case "md", "markdown", "mdown", "mkd": return .markdown
        case "tex", "sty", "cls", "ltx", "latex": return .latex
        default: return nil
        }
    }
}

enum Kind { case keyword, string, comment, number, type, function, attribute, key, heading }

enum Theme {
    static func dyn(_ l: (CGFloat, CGFloat, CGFloat), _ d: (CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { ap in
            let dark = ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = dark ? d : l
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        }
    }
    static let colors: [Kind: NSColor] = [
        .keyword:   dyn((0.61, 0.14, 0.58), (0.99, 0.37, 0.69)),
        .string:    dyn((0.77, 0.10, 0.09), (0.99, 0.42, 0.36)),
        .comment:   dyn((0.42, 0.47, 0.52), (0.45, 0.51, 0.58)),
        .number:    dyn((0.11, 0.00, 0.81), (0.82, 0.75, 0.40)),
        .type:      dyn((0.11, 0.43, 0.52), (0.36, 0.85, 0.90)),
        .function:  dyn((0.20, 0.29, 0.58), (0.40, 0.72, 1.00)),
        .attribute: dyn((0.55, 0.30, 0.10), (0.99, 0.56, 0.25)),
        .key:       dyn((0.05, 0.35, 0.65), (0.40, 0.72, 1.00)),
        .heading:   dyn((0.05, 0.35, 0.65), (0.99, 0.68, 0.30)),
    ]
}

struct Spec {
    var lineComments: [String] = []
    var block: (String, String)? = nil
    var nestedBlock = false
    var keywords: Set<String> = []
    var constants: Set<String> = []
    var builtinTypes: Set<String> = []
    var defKw: Set<String> = []
    var typeKw: Set<String> = []
    var python = false, rust = false, go = false

    static let py = Spec(
        lineComments: ["#"],
        keywords: ["and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except",
                   "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass",
                   "raise", "return", "try", "while", "with", "yield", "match", "case", "self", "cls"],
        constants: ["True", "False", "None"],
        builtinTypes: ["int", "str", "float", "bool", "list", "dict", "set", "tuple", "bytes", "object"],
        defKw: ["def"], typeKw: ["class"], python: true)
    static let rs = Spec(
        lineComments: ["//"], block: ("/*", "*/"), nestedBlock: true,
        keywords: ["as", "async", "await", "break", "const", "continue", "crate", "dyn", "else", "enum", "extern", "fn", "for", "if",
                   "impl", "in", "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return", "self", "Self", "static",
                   "struct", "super", "trait", "type", "unsafe", "use", "where", "while", "union"],
        constants: ["true", "false"],
        builtinTypes: ["i8", "i16", "i32", "i64", "i128", "isize", "u8", "u16", "u32", "u64", "u128", "usize", "f32", "f64", "bool", "char", "str"],
        defKw: ["fn"], typeKw: ["struct", "enum", "trait", "type", "union"], rust: true)
    static let golang = Spec(
        lineComments: ["//"], block: ("/*", "*/"),
        keywords: ["break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough", "for", "func", "go", "goto",
                   "if", "import", "interface", "map", "package", "range", "return", "select", "struct", "switch", "type", "var"],
        constants: ["true", "false", "nil", "iota"],
        builtinTypes: ["int", "int8", "int16", "int32", "int64", "uint", "uint8", "uint16", "uint32", "uint64", "uintptr", "float32",
                       "float64", "complex64", "complex128", "string", "bool", "byte", "rune", "error", "any"],
        defKw: ["func"], typeKw: ["type"], go: true)
}

final class SyntaxScanner {
    let s: [UInt16]
    let n: Int
    let lo: Int
    var out: [(NSRange, Kind)] = []

    init(_ s: [UInt16], lo: Int) { self.s = s; n = s.count; self.lo = lo }

    @inline(__always) func isDigit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }
    @inline(__always) func isIdStart(_ c: UInt16) -> Bool { c == 95 || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c > 127 }
    @inline(__always) func isIdChar(_ c: UInt16) -> Bool { isIdStart(c) || isDigit(c) }
    @inline(__always) func at(_ i: Int) -> UInt16 { i >= 0 && i < n ? s[i] : 0 }

    func emit(_ a: Int, _ b: Int, _ k: Kind) {
        let b = min(b, n)
        if b > lo && b > a { out.append((NSRange(location: a, length: b - a), k)) }
    }

    func starts(_ str: String, _ i: Int) -> Bool {
        var j = i
        for u in str.utf16 { if at(j) != u { return false }; j += 1 }
        return true
    }

    func lineEnd(_ i: Int) -> Int {
        var j = i
        while j < n && s[j] != 10 { j += 1 }
        return j
    }

    func scanString(_ q: Int, triple: Bool, multiline: Bool, escapes: Bool) -> Int {
        let quote = s[q]
        var j = q + (triple ? 3 : 1)
        while j < n {
            let ch = s[j]
            if escapes && ch == 92 { j += 2; continue }
            if triple {
                if ch == quote && at(j + 1) == quote && at(j + 2) == quote { return j + 3 }
            } else if ch == quote { return j + 1 }
            else if ch == 10 && !multiline { return j }
            j += 1
        }
        return n
    }

    // MARK: C-like languages (python / rust / go)

    func scanCode(_ spec: Spec) {
        var i = 0
        var prevKw = ""
        while i < n {
            let c = s[i]
            if c == 32 || c == 9 || c == 10 || c == 13 { i += 1; continue }
            let pk = prevKw
            prevKw = ""

            if let lc = spec.lineComments.first(where: { starts($0, i) }) {
                _ = lc
                let e = lineEnd(i); emit(i, e, .comment); i = e; continue
            }
            if let (open, close) = spec.block, starts(open, i) {
                var j = i + open.utf16.count
                var depth = 1
                while j < n {
                    if spec.nestedBlock && starts(open, j) { depth += 1; j += open.utf16.count; continue }
                    if starts(close, j) { depth -= 1; j += close.utf16.count; if depth == 0 { break }; continue }
                    j += 1
                }
                emit(i, j, .comment); i = j; continue
            }
            if spec.rust && c == 35 && (at(i + 1) == 91 || (at(i + 1) == 33 && at(i + 2) == 91)) {
                var j = i; var depth = 0
                while j < n { if s[j] == 91 { depth += 1 } else if s[j] == 93 { depth -= 1; if depth == 0 { j += 1; break } }; j += 1 }
                emit(i, j, .attribute); i = j; continue
            }
            if spec.python && c == 64 {
                var k = i - 1
                while k >= 0 && (s[k] == 32 || s[k] == 9) { k -= 1 }
                if k < 0 || s[k] == 10 {
                    var j = i + 1
                    while j < n && (isIdChar(s[j]) || s[j] == 46) { j += 1 }
                    emit(i, j, .attribute); i = j; continue
                }
            }
            if c == 34 || (spec.python && c == 39) {
                let triple = spec.python && at(i + 1) == c && at(i + 2) == c
                let e = scanString(i, triple: triple, multiline: triple || spec.rust, escapes: true)
                emit(i, e, .string); i = e; continue
            }
            if spec.go && c == 96 {
                let e = scanString(i, triple: false, multiline: true, escapes: false)
                emit(i, e, .string); i = e; continue
            }
            if c == 39 && (spec.rust || spec.go) {
                var e = -1
                if at(i + 1) == 92 {
                    var j = i + 2
                    while j < n && j < i + 14 && s[j] != 39 && s[j] != 10 { j += 1 }
                    if at(j) == 39 { e = j + 1 }
                } else if at(i + 2) == 39 { e = i + 3 }
                else if at(i + 3) == 39 && at(i + 1) >= 0xD800 && at(i + 1) < 0xDC00 { e = i + 4 }
                if e > 0 { emit(i, e, .string); i = e; continue }
                if spec.rust && isIdStart(at(i + 1)) {   // lifetime
                    var j = i + 1
                    while j < n && isIdChar(s[j]) { j += 1 }
                    emit(i, j, .attribute); i = j; continue
                }
                i += 1; continue
            }
            if isDigit(c) || (c == 46 && isDigit(at(i + 1))) {
                var j = i + 1
                while j < n {
                    let d = s[j]
                    if isIdChar(d) { j += 1 }
                    else if d == 46 && isDigit(at(j + 1)) { j += 1 }
                    else if (d == 43 || d == 45) && (s[j - 1] == 101 || s[j - 1] == 69) && !(s[i] == 48 && (at(i + 1) == 120 || at(i + 1) == 88)) { j += 1 }
                    else { break }
                }
                emit(i, j, .number); i = j; continue
            }
            if isIdStart(c) {
                let st = i
                var j = i + 1
                while j < n && isIdChar(s[j]) { j += 1 }
                let word = String(decoding: s[st..<j], as: UTF16.self)
                let nx = at(j)
                // string prefixes
                if spec.python, word.count <= 2, nx == 34 || nx == 39, word.lowercased().allSatisfy({ "rbfu".contains($0) }) {
                    let triple = at(j + 1) == nx && at(j + 2) == nx
                    let e = scanString(j, triple: triple, multiline: triple, escapes: true)
                    emit(st, e, .string); i = e; continue
                }
                if spec.rust {
                    if (word == "r" || word == "br" || word == "cr") && (nx == 34 || nx == 35) {
                        var k = j; var hashes = 0
                        while at(k) == 35 { hashes += 1; k += 1 }
                        if at(k) == 34 {
                            k += 1
                            var e = n
                            while k < n {
                                if s[k] == 34 {
                                    var h = 0
                                    while h < hashes && at(k + 1 + h) == 35 { h += 1 }
                                    if h == hashes { e = k + 1 + hashes; break }
                                }
                                k += 1
                            }
                            emit(st, e, .string); i = e; continue
                        }
                    }
                    if (word == "b" || word == "c") && nx == 34 {
                        let e = scanString(j, triple: false, multiline: true, escapes: true)
                        emit(st, e, .string); i = e; continue
                    }
                    if word == "b" && nx == 39 {
                        var k = j + 1
                        while k < n && k < j + 12 && s[k] != 39 && s[k] != 10 { if s[k] == 92 { k += 1 }; k += 1 }
                        emit(st, k + 1, .string); i = k + 1; continue
                    }
                }
                i = j
                if spec.keywords.contains(word) { emit(st, j, .keyword); prevKw = word; continue }
                if spec.constants.contains(word) { emit(st, j, .number); continue }
                if spec.defKw.contains(pk) { emit(st, j, .function); continue }
                if spec.typeKw.contains(pk) { emit(st, j, .type); continue }
                if spec.rust && nx == 33 && at(j + 1) != 61 { emit(st, j + 1, .function); i = j + 1; continue }
                if nx == 40 { emit(st, j, .function); continue }
                if spec.builtinTypes.contains(word) || (s[st] >= 65 && s[st] <= 90) { emit(st, j, .type); continue }
                continue
            }
            i += 1
        }
    }

    // MARK: JSON / JSONL

    func scanJSON() {
        var i = 0
        while i < n {
            let c = s[i]
            if c == 34 {
                let e = scanString(i, triple: false, multiline: false, escapes: true)
                var k = e
                while k < n && (s[k] == 32 || s[k] == 9 || s[k] == 10 || s[k] == 13) { k += 1 }
                emit(i, e, at(k) == 58 ? .key : .string); i = e
            } else if isDigit(c) || (c == 45 && isDigit(at(i + 1))) {
                var j = i + 1
                while j < n && (isDigit(s[j]) || s[j] == 46 || s[j] == 101 || s[j] == 69 || s[j] == 43 || s[j] == 45) { j += 1 }
                emit(i, j, .number); i = j
            } else if isIdStart(c) {
                var j = i + 1
                while j < n && isIdChar(s[j]) { j += 1 }
                let w = String(decoding: s[i..<j], as: UTF16.self)
                if w == "true" || w == "false" || w == "null" { emit(i, j, .keyword) }
                i = j
            } else { i += 1 }
        }
    }

    // MARK: Markdown

    func scanMarkdown() {
        var ls = 0
        var fence: UInt16 = 0
        var fenceLen = 0
        var inMath = false
        func hasDD(_ a: Int, _ b: Int) -> Bool {
            var j = a
            while j + 1 < b { if s[j] == 36 && s[j + 1] == 36 { return true }; j += 1 }
            return false
        }
        while ls < n {
            let le = lineEnd(ls)
            var p = ls
            while p < le && (s[p] == 32 || s[p] == 9) { p += 1 }
            let first = at(p)
            if le > p || fence != 0 {
                if fence != 0 {
                    var run = 0
                    while at(p + run) == fence { run += 1 }
                    if run >= fenceLen && p + run >= le - 0 && (p + run == le || s[p + run] == 32) {
                        emit(ls, le, .attribute); fence = 0
                    } else { emit(ls, le, .string) }
                } else if inMath {
                    emit(ls, le, .number)
                    if hasDD(ls, le) { inMath = false }
                } else if first == 36 && at(p + 1) == 36 {
                    emit(ls, le, .number)
                    if !hasDD(p + 2, le) { inMath = true }
                } else if (first == 96 || first == 126) && at(p + 1) == first && at(p + 2) == first {
                    var run = 0
                    while at(p + run) == first { run += 1 }
                    fence = first; fenceLen = run
                    emit(ls, le, .attribute)
                } else if first == 35 {
                    var h = 0
                    while at(p + h) == 35 { h += 1 }
                    if h <= 6 && (p + h == le || at(p + h) == 32) { emit(ls, le, .heading) } else { mdInline(ls, le) }
                } else if first == 62 {
                    emit(ls, le, .comment)
                } else if (first == 45 || first == 42 || first == 95) && isRule(p, le, first) {
                    emit(ls, le, .attribute)
                } else {
                    var q = p
                    if (first == 45 || first == 42 || first == 43) && at(p + 1) == 32 { q = p + 1 }
                    else if isDigit(first) {
                        var d = p
                        while isDigit(at(d)) { d += 1 }
                        if (at(d) == 46 || at(d) == 41) && at(d + 1) == 32 { q = d + 1 }
                    }
                    if q > p { emit(p, q, .attribute) }
                    mdInline(max(q, ls), le)
                }
            }
            ls = le + 1
        }
    }

    func isRule(_ p: Int, _ le: Int, _ ch: UInt16) -> Bool {
        var count = 0
        var j = p
        while j < le { if s[j] == ch { count += 1 } else if s[j] != 32 { return false }; j += 1 }
        return count >= 3
    }

    func mdInline(_ ls: Int, _ le: Int) {
        var i = ls
        while i < le {
            let c = s[i]
            if c == 96 {
                var run = 0
                while at(i + run) == 96 { run += 1 }
                var j = i + run
                var found = -1
                while j < le {
                    if s[j] == 96 {
                        var r = 0
                        while at(j + r) == 96 { r += 1 }
                        if r == run { found = j + r; break }
                        j += r
                    } else { j += 1 }
                }
                if found > 0 { emit(i, found, .string); i = found } else { i += run }
            } else if (c == 42 || c == 95) && at(i + 1) == c && i + 2 < le && s[i + 2] != 32 {
                var j = i + 2
                var found = -1
                while j + 1 < le { if s[j] == c && s[j + 1] == c { found = j + 2; break }; j += 1 }
                if found > 0 { emit(i, found, .keyword); i = found } else { i += 2 }
            } else if c == 36 && at(i + 1) != 32 && at(i + 1) != 36 && i + 1 < le {
                var j = i + 1
                while j < le && !(s[j] == 36 && s[j - 1] != 32 && s[j - 1] != 92) { j += 1 }
                if j < le && !isDigit(at(j + 1)) { emit(i, j + 1, .number); i = j + 1 } else { i += 1 }
            } else if c == 91 {
                var j = i + 1
                while j < le && s[j] != 93 { j += 1 }
                if j < le, at(j + 1) == 40 {
                    var k = j + 2
                    while k < le && s[k] != 41 { k += 1 }
                    if k < le {
                        emit(i, j + 1, .function); emit(j + 1, k + 1, .comment); i = k + 1; continue
                    }
                }
                i += 1
            } else { i += 1 }
        }
    }

    // MARK: LaTeX

    func scanLaTeX() {
        let isLetter: (UInt16) -> Bool = { ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 64 }
        let argCmds: Set<String> = ["label", "ref", "eqref", "pageref", "autoref", "cref", "Cref", "cite", "citep", "citet",
                                    "usepackage", "documentclass", "input", "include", "includegraphics", "bibliography", "bibliographystyle"]
        var i = 0
        while i < n {
            let c = s[i]
            if c == 37 { let e = lineEnd(i); emit(i, e, .comment); i = e; continue }
            if c == 92 {
                let nx = at(i + 1)
                if nx == 40 || nx == 91 {                         // \( ... \)  \[ ... \]
                    let close: UInt16 = nx == 40 ? 41 : 93
                    var j = i + 2
                    while j + 1 < n && !(s[j] == 92 && s[j + 1] == close) { j += 1 }
                    let e = min(n, j + 2)
                    emit(i, e, .number); i = e; continue
                }
                if isLetter(nx) {
                    var j = i + 1
                    while j < n && isLetter(s[j]) { j += 1 }
                    let name = String(decoding: s[(i + 1)..<j], as: UTF16.self)
                    if at(j) == 42 { j += 1 }
                    emit(i, j, .keyword)
                    i = j
                    if name == "begin" || name == "end" {
                        if at(i) == 123 {
                            var k = i + 1
                            while k < n && s[k] != 125 && s[k] != 10 { k += 1 }
                            emit(i + 1, k, .type); i = min(k, n)
                        }
                    } else if argCmds.contains(name) {
                        if at(i) == 91 {
                            var k = i + 1
                            while k < n && s[k] != 93 && s[k] != 10 { k += 1 }
                            i = min(k + 1, n)
                        }
                        if at(i) == 123 {
                            var k = i + 1
                            while k < n && s[k] != 125 && s[k] != 10 { k += 1 }
                            emit(i + 1, k, .attribute); i = min(k, n)
                        }
                    }
                    continue
                }
                emit(i, i + 2, .keyword); i += 2; continue          // \\ \% \$ \{ ...
            }
            if c == 36 {
                let dbl = at(i + 1) == 36
                var j = i + (dbl ? 2 : 1)
                var ok = false
                while j < n {
                    if s[j] == 92 { j += 2; continue }
                    if s[j] == 10 && at(j + 1) == 10 { break }       // blank line ends the paragraph
                    if s[j] == 36 && (!dbl || at(j + 1) == 36) { ok = true; break }
                    j += 1
                }
                if ok { let e = j + (dbl ? 2 : 1); emit(i, e, .number); i = e; continue }
            }
            i += 1
        }
    }

    func run(_ lang: Lang) -> [(NSRange, Kind)] {
        switch lang {
        case .python: scanCode(.py)
        case .rust: scanCode(.rs)
        case .go: scanCode(.golang)
        case .json: scanJSON()
        case .markdown: scanMarkdown()
        case .latex: scanLaTeX()
        }
        return out
    }
}

/// Applies colours as layout-manager temporary attributes (no change to the document text/undo),
/// only around the visible region so large files stay fast.
final class Highlighter {
    weak var tv: NSTextView?
    weak var doc: Document?
    private var work: DispatchWorkItem?

    init(textView: NSTextView, document: Document, clip: NSClipView) {
        tv = textView
        doc = document
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(schedule), name: NSTextStorage.didProcessEditingNotification, object: document.storage)
        nc.addObserver(self, selector: #selector(schedule), name: NSView.boundsDidChangeNotification, object: clip)
        nc.addObserver(self, selector: #selector(schedule), name: .edFileChanged, object: document)
    }

    @objc func schedule() {
        work?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.run() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: w)
    }

    func run() {
        guard let tv, let lm = tv.layoutManager, let tc = tv.textContainer, let storage = tv.textStorage else { return }
        let len = storage.length
        lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: len))
        guard len > 0, len < 8_000_000, let lang = Lang.detect(doc?.fileURL) else { return }
        let g = lm.glyphRange(forBoundingRect: tv.visibleRect, in: tc)
        let c = lm.characterRange(forGlyphRange: g, actualGlyphRange: nil)
        let margin = 3000
        let lo = max(0, c.location - margin)
        let hi = min(len, NSMaxRange(c) + margin)
        var buf = [UInt16](repeating: 0, count: hi)
        (storage.string as NSString).getCharacters(&buf, range: NSRange(location: 0, length: hi))
        for (r, k) in SyntaxScanner(buf, lo: lo).run(lang) {
            guard let color = Theme.colors[k], NSMaxRange(r) <= len else { continue }
            lm.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: r)
        }
    }
}
