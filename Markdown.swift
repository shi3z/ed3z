import Foundation

/// Minimal dependency-free Markdown → HTML converter (CommonMark-ish subset + GFM tables/task lists/strikethrough).
/// Raw HTML in the source is escaped, so output is safe to inject into the preview.
enum Markdown {
    static let css = """
    :root { color-scheme: light dark; }
    body { font: 15px/1.65 -apple-system, "Hiragino Sans", sans-serif; margin: 0; padding: 18px 26px 60px; word-wrap: break-word; }
    h1,h2,h3,h4,h5,h6 { line-height: 1.25; margin: 1.4em 0 .5em; font-weight: 650; }
    h1 { font-size: 1.9em; border-bottom: 1px solid #8884; padding-bottom: .25em; }
    h2 { font-size: 1.5em; border-bottom: 1px solid #8884; padding-bottom: .2em; }
    h3 { font-size: 1.25em; } h4 { font-size: 1.1em; } h5,h6 { font-size: 1em; }
    p, ul, ol, pre, blockquote, table { margin: 0 0 1em; }
    ul, ol { padding-left: 1.7em; } li > ul, li > ol { margin: .2em 0; }
    code { font: 13px ui-monospace, Menlo, monospace; background: #8882; padding: .15em .35em; border-radius: 4px; }
    pre { background: #8822; border: 1px solid #8883; padding: 12px 14px; border-radius: 8px; overflow-x: auto; }
    pre code { background: none; padding: 0; font-size: 12.5px; }
    blockquote { margin-left: 0; padding: 0 1em; color: #888; border-left: 4px solid #8885; }
    hr { border: 0; border-top: 1px solid #8885; margin: 1.6em 0; }
    table { border-collapse: collapse; display: block; overflow-x: auto; }
    th, td { border: 1px solid #8885; padding: 6px 12px; } th { background: #8822; }
    img { max-width: 100%; } a { color: #0a84ff; }
    input[type=checkbox] { margin-right: .4em; }
    .math-display { display: block; overflow-x: auto; margin: 1em 0; text-align: center; }
    """

    static func page(katexDir: URL? = nil) -> String {
        var head = ""
        if let k = katexDir, FileManager.default.fileExists(atPath: k.appendingPathComponent("katex.min.js").path) {
            head = "<link rel=\"stylesheet\" href=\"\(k.appendingPathComponent("katex.min.css").absoluteString)\">"
                 + "<script src=\"\(k.appendingPathComponent("katex.min.js").absoluteString)\"></script>"
        }
        return "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><base href=\"\">\(head)<style>\(css)</style></head><body><div id=\"c\"></div>"
        + "<script>function renderMath(){if(typeof katex==='undefined')return;document.querySelectorAll('.math-inline,.math-display').forEach(function(e){try{katex.render(e.textContent,e,{displayMode:e.classList.contains('math-display'),throwOnError:false,strict:false});}catch(x){}});}"
        + "function setContent(h,b){document.querySelector('base').href=b;document.getElementById('c').innerHTML=h;renderMath();}"
        + "function scrollFrac(f){var m=document.documentElement.scrollHeight-window.innerHeight;window.scrollTo(0,Math.max(0,m)*f);}</script></body></html>"
    }

    // MARK: Helpers

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.anchorsMatchLines]) }

    private static func rep(_ s: String, _ re: NSRegularExpression, _ t: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
    }

    private static func match(_ re: NSRegularExpression, _ s: String) -> [String]? {
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) } ?? ""
        }
    }

    private static let reHeading = rx(#"^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$"#)
    private static let reHR = rx(#"^\s{0,3}([-*_])(\s*\1){2,}\s*$"#)
    private static let reFence = rx(#"^\s{0,3}(```+|~~~+)\s*([\w+#.-]*).*$"#)
    private static let reList = rx(#"^(\s*)([-*+]|\d{1,9}[.)])\s+(.*)$"#)
    private static let reQuote = rx(#"^\s{0,3}>\s?(.*)$"#)
    private static let reSep = rx(#"^\s*\|?\s*:?-{1,}:?\s*(\|\s*:?-{1,}:?\s*)*\|?\s*$"#)

    private static func isBlank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: Inline

    static func inline(_ raw: String) -> String {
        var s = escape(raw)
        var codes: [String] = []
        // code spans first so their content is left alone
        let codeRe = rx("(`+)(.+?)\\1")
        var out = ""
        var last = s.startIndex
        for m in codeRe.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            let r = Range(m.range, in: s)!
            out += s[last..<r.lowerBound]
            codes.append("<code>" + s[Range(m.range(at: 2), in: s)!].trimmingCharacters(in: .whitespaces) + "</code>")
            out += "\u{E000}\(codes.count - 1)\u{E001}"
            last = r.upperBound
        }
        out += s[last...]
        s = out

        // math: \( \), $$ $$ and $ $ — stashed so emphasis/link rules can't touch them
        var maths: [String] = []
        func stash(_ re: NSRegularExpression, display: Bool) {
            var res = ""
            var last = s.startIndex
            for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                let r = Range(m.range, in: s)!
                res += s[last..<r.lowerBound]
                let tex = String(s[Range(m.range(at: 1), in: s)!])
                maths.append("<span class=\"\(display ? "math-display" : "math-inline")\">\(tex)</span>")
                res += "\u{E002}\(maths.count - 1)\u{E003}"
                last = r.upperBound
            }
            res += s[last...]
            s = res
        }
        stash(rx(#"\$\$(.+?)\$\$"#), display: true)
        stash(rx(#"\\\((.+?)\\\)"#), display: false)
        stash(rx(#"(?<![\\$])\$(?![\s$])([^$\n]+?)(?<![\s\\])\$(?![\d$])"#), display: false)

        // backslash escapes (\$ \* \_ ...) → numeric entities so no other rule sees them
        for ch in "\\`*_{}[]()#+-.!$|~" {
            s = s.replacingOccurrences(of: "\\" + String(ch), with: "&#\(ch.asciiValue!);")
        }

        s = rep(s, rx(#"!\[([^\]]*)\]\(([^)\s]+)(?:\s+&quot;(.*?)&quot;)?\)"#), "<img alt=\"$1\" src=\"$2\" title=\"$3\">")
        s = rep(s, rx(#"\[([^\]]+)\]\(([^)\s]+)(?:\s+&quot;(.*?)&quot;)?\)"#), "<a href=\"$2\" title=\"$3\">$1</a>")
        s = rep(s, rx(#"&lt;(https?://[^\s&]+)&gt;"#), "<a href=\"$1\">$1</a>")
        s = rep(s, rx(#"(?<![\w"=>])(https?://[^\s<]+[^\s<.,;:!?)])"#), "<a href=\"$1\">$1</a>")
        s = rep(s, rx(#"\*\*(?=\S)(.+?)(?<=\S)\*\*"#), "<strong>$1</strong>")
        s = rep(s, rx(#"(?<!\w)__(?=\S)(.+?)(?<=\S)__(?!\w)"#), "<strong>$1</strong>")
        s = rep(s, rx(#"\*(?=\S)(.+?)(?<=\S)\*"#), "<em>$1</em>")
        s = rep(s, rx(#"(?<!\w)_(?=\S)(.+?)(?<=\S)_(?!\w)"#), "<em>$1</em>")
        s = rep(s, rx(#"~~(?=\S)(.+?)(?<=\S)~~"#), "<del>$1</del>")
        s = rep(s, rx(#"(?:  |\\)\n"#), "<br>\n")
        s = s.replacingOccurrences(of: "href=\"javascript:", with: "href=\"#blocked:", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "src=\"javascript:", with: "src=\"#blocked:", options: .caseInsensitive)
        for (i, c) in codes.enumerated() { s = s.replacingOccurrences(of: "\u{E000}\(i)\u{E001}", with: c) }
        for (i, c) in maths.enumerated() { s = s.replacingOccurrences(of: "\u{E002}\(i)\u{E003}", with: c) }
        return s
    }

    // MARK: Blocks

    static func html(_ source: String) -> String {
        let text = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\t", with: "    ")
        return blocks(text.components(separatedBy: "\n"))
    }

    private static func startsBlock(_ line: String) -> Bool {
        match(reHeading, line) != nil || match(reHR, line) != nil || match(reFence, line) != nil
            || match(reQuote, line) != nil || match(reList, line) != nil
            || line.trimmingCharacters(in: .whitespaces).hasPrefix("$$")
    }

    private static func cells(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func blocks(_ lines: [String]) -> String {
        var out = ""
        var i = 0
        let n = lines.count
        while i < n {
            let line = lines[i]
            if isBlank(line) { i += 1; continue }

            if let f = match(reFence, line) {
                let marker = String(f[1].first!)
                let minLen = f[1].count
                var body: [String] = []
                i += 1
                while i < n {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix(String(repeating: marker, count: minLen)) && t.allSatisfy({ String($0) == marker }) { i += 1; break }
                    body.append(lines[i]); i += 1
                }
                let cls = f[2].isEmpty ? "" : " class=\"language-\(escape(f[2]))\""
                out += "<pre><code\(cls)>\(escape(body.joined(separator: "\n")))</code></pre>\n"
                continue
            }
            if let h = match(reHeading, line) {
                out += "<h\(h[1].count)>\(inline(h[2]))</h\(h[1].count)>\n"; i += 1; continue
            }
            if match(reHR, line) != nil { out += "<hr>\n"; i += 1; continue }
            if match(reQuote, line) != nil {
                var inner: [String] = []
                while i < n, let q = match(reQuote, lines[i]) { inner.append(q[1]); i += 1 }
                out += "<blockquote>\(blocks(inner))</blockquote>\n"; continue
            }
            if line.contains("|"), i + 1 < n, lines[i + 1].contains("-"), match(reSep, lines[i + 1]) != nil {
                let head = cells(line)
                let aligns = cells(lines[i + 1]).map { c -> String in
                    let l = c.hasPrefix(":"), r = c.hasSuffix(":")
                    return l && r ? "center" : r ? "right" : l ? "left" : ""
                }
                func cell(_ tag: String, _ txt: String, _ k: Int) -> String {
                    let a = k < aligns.count && !aligns[k].isEmpty ? " style=\"text-align:\(aligns[k])\"" : ""
                    return "<\(tag)\(a)>\(inline(txt))</\(tag)>"
                }
                out += "<table><thead><tr>" + head.enumerated().map { cell("th", $0.element, $0.offset) }.joined() + "</tr></thead><tbody>"
                i += 2
                while i < n, !isBlank(lines[i]), lines[i].contains("|") {
                    out += "<tr>" + cells(lines[i]).enumerated().map { cell("td", $0.element, $0.offset) }.joined() + "</tr>"
                    i += 1
                }
                out += "</tbody></table>\n"; continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("$$") || trimmed.hasPrefix("\\[") {
                let close = trimmed.hasPrefix("$$") ? "$$" : "\\]"
                var parts: [String] = []
                let first = String(trimmed.dropFirst(2))
                i += 1
                if let r = first.range(of: close) { parts.append(String(first[..<r.lowerBound])) }
                else {
                    parts.append(first)
                    while i < n {
                        let l = lines[i]; i += 1
                        if let r = l.range(of: close) { parts.append(String(l[..<r.lowerBound])); break }
                        parts.append(l)
                    }
                }
                out += "<div class=\"math-display\">\(escape(parts.joined(separator: "\n")))</div>\n"
                continue
            }
            if match(reList, line) != nil { out += list(lines, &i); continue }

            var para: [String] = []
            while i < n, !isBlank(lines[i]), para.isEmpty || !startsBlock(lines[i]) {
                para.append(lines[i].trimmingCharacters(in: .whitespaces)); i += 1
            }
            out += "<p>\(inline(para.joined(separator: "\n")))</p>\n"
        }
        return out
    }

    private static func list(_ lines: [String], _ i: inout Int) -> String {
        let n = lines.count
        let first = match(reList, lines[i])!
        let base = first[1].count
        let ordered = first[2].first!.isNumber
        var out = ordered ? "<ol" : "<ul"
        if ordered, let num = Int(first[2].dropLast()), num != 1 { out += " start=\"\(num)\"" }
        out += ">\n"
        while true {
            var j = i
            while j < n, isBlank(lines[j]) { j += 1 }
            guard j < n, let m = match(reList, lines[j]), m[1].count >= base, m[1].count < base + 2,
                  m[2].first!.isNumber == ordered, match(reHR, lines[j]) == nil else { break }
            i = j + 1
            var text = m[3]
            var task = ""
            if let t = match(rx(#"^\[([ xX])\]\s+(.*)$"#), text) {
                task = "<input type=\"checkbox\" disabled\(t[1] == " " ? "" : " checked")> "
                text = t[2]
            }
            var nested = ""
            while i < n {
                let l = lines[i]
                if isBlank(l) { break }
                if let lm = match(reList, l) {
                    if lm[1].count >= base + 2 { nested += list(lines, &i); continue }
                    break
                }
                if l.prefix(while: { $0 == " " }).count >= base + 2 { text += "\n" + l.trimmingCharacters(in: .whitespaces); i += 1; continue }
                break
            }
            out += "<li>\(task)\(inline(text))\(nested)</li>\n"
        }
        return out + (ordered ? "</ol>\n" : "</ul>\n")
    }
}
