import Foundation

/// Builds a LaTeX buffer into a PDF using whatever TeX distribution is installed (MacTeX / BasicTeX / Homebrew).
enum TeX {
    struct Result { var pdf: Data?; var message: String? }

    static let dirs = ["/Library/TeX/texbin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/texbin"]
    static let engines: Set<String> = ["pdflatex", "xelatex", "lualatex", "platex", "uplatex"]

    static func find(_ name: String) -> String? {
        dirs.map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func capture(_ pattern: String, _ s: String, _ group: Int, options: NSRegularExpression.Options = []) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: group), in: s) else { return nil }
        return String(s[r])
    }

    /// `% !TEX program = xelatex` wins; otherwise guess from the document class / packages.
    static func engine(for src: String) -> String {
        if let e = capture(#"^\s*%\s*!\s*TEX\s+(?:TS-)?program\s*=\s*(\w+)"#, src, 1, options: [.caseInsensitive, .anchorsMatchLines])?.lowercased(),
           engines.contains(e) { return e }
        if src.contains("{luatexja") || src.contains("{luatex-ja") { return "lualatex" }
        if src.contains("{fontspec}") || src.contains("{xeCJK}") || src.contains("{xeCJK") { return "xelatex" }
        if let cls = capture(#"\\documentclass(?:\[[^\]]*\])?\{([^}]+)\}"#, src, 1) {
            if cls.hasPrefix("ltj") { return "lualatex" }
            if ["jsarticle", "jsbook", "jsreport", "jarticle", "jbook", "jreport", "jlreq", "bxjsarticle", "bxjsbook"].contains(cls) {
                let opts = capture(#"\\documentclass\[([^\]]*)\]"#, src, 1) ?? ""
                return opts.contains("uplatex") ? "uplatex" : "platex"
            }
        }
        return "pdflatex"
    }

    @discardableResult
    static func run(_ exe: String, _ args: [String], cwd: URL, env: [String: String], timeout: Double = 90) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.currentDirectoryURL = cwd
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, "Cannot launch \(exe): \(error.localizedDescription)") }
        let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        kill.cancel()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    static func errors(tmp: URL, fallback: String) -> String {
        let log = (try? String(contentsOf: tmp.appendingPathComponent("doc.log"), encoding: .utf8)) ?? fallback
        let lines = log.components(separatedBy: "\n")
        var out: [String] = []
        var i = 0
        while i < lines.count && out.count < 10 {
            let l = lines[i]
            if l.hasPrefix("!") || l.range(of: #"\.tex:\d+:"#, options: .regularExpression) != nil {
                out.append(l)
                for k in 1...2 where i + k < lines.count && !lines[i + k].isEmpty { out.append(lines[i + k]) }
                i += 3
            } else { i += 1 }
        }
        if out.isEmpty { out = Array(lines.filter { !$0.isEmpty }.suffix(8)) }
        return out.joined(separator: "\n")
    }

    static func build(source: String, workDir: URL?, tmp: URL) -> Result {
        let eng = engine(for: source)
        guard let exe = find(eng) else {
            return Result(pdf: nil, message: "\(eng) not found. Install MacTeX or BasicTeX (https://tug.org/mactex/).")
        }
        let texFile = tmp.appendingPathComponent("doc.tex")
        do { try source.write(to: texFile, atomically: true, encoding: .utf8) }
        catch { return Result(pdf: nil, message: error.localizedDescription) }

        let dir = workDir ?? tmp
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (dirs + [env["PATH"] ?? ""]).joined(separator: ":")
        env["TEXINPUTS"] = dir.path + ":"          // resolve \input / images relative to the real file, trailing ":" keeps defaults
        env["BIBINPUTS"] = dir.path + ":"
        env["BSTINPUTS"] = dir.path + ":"
        let args = ["-interaction=nonstopmode", "-halt-on-error", "-file-line-error",
                    "-output-directory=" + tmp.path, texFile.path]

        func tex() -> String? {
            let (code, out) = run(exe, args, cwd: dir, env: env)
            return code == 0 ? nil : errors(tmp: tmp, fallback: out)
        }
        if let e = tex() { return Result(pdf: nil, message: e) }
        if source.contains("\\bibliography{"), let bib = find("bibtex") {
            run(bib, ["doc"], cwd: tmp, env: env)
            if let e = tex() { return Result(pdf: nil, message: e) }
        }
        if let e = tex() { return Result(pdf: nil, message: e) }

        if eng == "platex" || eng == "uplatex" {
            guard let dv = find("dvipdfmx") else { return Result(pdf: nil, message: "dvipdfmx not found.") }
            let (code, out) = run(dv, ["-o", tmp.appendingPathComponent("doc.pdf").path, tmp.appendingPathComponent("doc.dvi").path], cwd: tmp, env: env)
            if code != 0 { return Result(pdf: nil, message: out.components(separatedBy: "\n").suffix(8).joined(separator: "\n")) }
        }
        guard let data = try? Data(contentsOf: tmp.appendingPathComponent("doc.pdf")) else {
            return Result(pdf: nil, message: "No PDF was produced.")
        }
        return Result(pdf: data, message: nil)
    }
}
