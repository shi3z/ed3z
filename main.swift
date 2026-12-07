import Cocoa
import WebKit
import PDFKit

// MARK: - Preferences

extension Notification.Name { static let edPrefs = Notification.Name("EdPrefsChanged") }

enum Prefs {
    static let d = UserDefaults.standard
    static var fontSize: CGFloat {
        get { let v = d.double(forKey: "fontSize"); return v == 0 ? 13 : CGFloat(v) }
        set { d.set(Double(min(max(newValue, 8), 48)), forKey: "fontSize") }
    }
    static var wrap: Bool {
        get { d.object(forKey: "wrap") as? Bool ?? true }
        set { d.set(newValue, forKey: "wrap") }
    }
    static var lineNumbers: Bool {
        get { d.object(forKey: "lineNumbers") as? Bool ?? true }
        set { d.set(newValue, forKey: "lineNumbers") }
    }
    static var font: NSFont { .monospacedSystemFont(ofSize: fontSize, weight: .regular) }
    static var attrs: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.tabStops = []
        p.defaultTabInterval = font.maximumAdvancement.width * 4
        return [.font: font, .foregroundColor: NSColor.textColor, .paragraphStyle: p]
    }
    static func changed() { NotificationCenter.default.post(name: .edPrefs, object: nil) }
}

// MARK: - Document

@objc(Document)
final class Document: NSDocument {
    let storage = NSTextStorage()
    var encoding: String.Encoding = .utf8

    override class var autosavesInPlace: Bool { true }

    override var fileURL: URL? {
        didSet { NotificationCenter.default.post(name: .edFileChanged, object: self) }
    }

    override func makeWindowControllers() {
        addWindowController(EditorWindowController(document: self))
    }

    func setText(_ text: String) {
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: 0, length: storage.length), with: text)
        storage.setAttributes(Prefs.attrs, range: NSRange(location: 0, length: storage.length))
        storage.endEditing()
    }

    override func read(from data: Data, ofType typeName: String) throws {
        if data.prefix(8000).contains(0) { throw CocoaError(.fileReadCorruptFile) }
        if let s = String(data: data, encoding: .utf8) {
            encoding = .utf8
            setText(s)
            return
        }
        var converted: NSString?
        var lossy = ObjCBool(false)
        let raw = NSString.stringEncoding(for: data, encodingOptions: nil, convertedString: &converted, usedLossyConversion: &lossy)
        guard raw != 0, let c = converted else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        encoding = String.Encoding(rawValue: raw)
        setText(c as String)
    }

    override func data(ofType typeName: String) throws -> Data {
        let s = storage.string
        if let d = s.data(using: encoding) { return d }
        if let d = s.data(using: .utf8) { return d }
        throw CocoaError(.fileWriteInapplicableStringEncoding)
    }
}

// MARK: - Text view

final class EditorTextView: NSTextView {
    weak var doc: Document?

    // MARK: Images (Markdown only): paste / drag & drop → saved next to the document, inserted as ![](images/…)

    static let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "tif", "bmp", "svg"]

    private var isMarkdown: Bool { Lang.detect(doc?.fileURL) == .markdown }

    private func imageURLs(_ pb: NSPasteboard) -> [URL] {
        let urls = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        return urls.filter { Self.imageExts.contains($0.pathExtension.lowercased()) }
    }

    private func imageData(_ pb: NSPasteboard) -> Data? {
        guard pb.string(forType: .string) == nil, pb.availableType(from: [.fileURL]) == nil else { return nil }
        if let d = pb.data(forType: .png) { return d }
        if let t = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: t) { return rep.representation(using: .png, properties: [:]) }
        return nil
    }

    private func hasDroppableImage(_ pb: NSPasteboard) -> Bool {
        isMarkdown && (!imageURLs(pb).isEmpty || imageData(pb) != nil)
    }

    private func relativePath(of file: URL, from dir: URL) -> String? {
        let f = file.standardizedFileURL.path, d = dir.standardizedFileURL.path + "/"
        return f.hasPrefix(d) ? String(f.dropFirst(d.count)) : nil
    }

    private func uniqueURL(_ dir: URL, _ base: String, _ ext: String) -> URL {
        var url = dir.appendingPathComponent(base + "." + ext)
        var n = 1
        while FileManager.default.fileExists(atPath: url.path) { url = dir.appendingPathComponent("\(base)-\(n).\(ext)"); n += 1 }
        return url
    }

    /// nil = not an image paste/drop (let AppKit handle it); "" = handled but nothing to insert.
    private func imageMarkdown(from pb: NSPasteboard) -> String? {
        guard isMarkdown else { return nil }
        let files = imageURLs(pb)
        let data = files.isEmpty ? imageData(pb) : nil
        guard !files.isEmpty || data != nil else { return nil }
        guard let docURL = doc?.fileURL else {
            let a = NSAlert()
            a.messageText = "先にこのファイルを保存してください"
            a.informativeText = "画像は Markdown ファイルと同じ場所の images フォルダに保存されます。"
            a.runModal()
            return ""
        }
        let dir = docURL.deletingLastPathComponent()
        let assets = dir.appendingPathComponent("images")
        let fm = FileManager.default
        var lines: [String] = []
        func link(_ alt: String, _ rel: String) {
            let enc = rel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? rel
            lines.append("![\(alt)](\(enc))")
        }
        do {
            for f in files {
                if let rel = relativePath(of: f, from: dir) { link(f.deletingPathExtension().lastPathComponent, rel); continue }
                try fm.createDirectory(at: assets, withIntermediateDirectories: true)
                let dest = uniqueURL(assets, f.deletingPathExtension().lastPathComponent, f.pathExtension.lowercased())
                try fm.copyItem(at: f, to: dest)
                link(dest.deletingPathExtension().lastPathComponent, "images/" + dest.lastPathComponent)
            }
            if let d = data {
                try fm.createDirectory(at: assets, withIntermediateDirectories: true)
                let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
                let dest = uniqueURL(assets, "image-" + f.string(from: Date()), "png")
                try d.write(to: dest)
                link("image", "images/" + dest.lastPathComponent)
            }
        } catch {
            NSAlert(error: error).runModal()
            return ""
        }
        return lines.joined(separator: "\n")
    }

    /// Puts the image links on their own paragraph so they never glue onto a heading / sentence.
    private func insertImages(_ md: String) {
        let ns = string as NSString
        let loc = selectedRange().location
        let before = loc > 0 && ns.character(at: loc - 1) != 10
        let after = loc < ns.length && ns.character(at: loc) != 10
        insertText((before ? "\n\n" : "") + md + (after ? "\n\n" : ""), replacementRange: selectedRange())
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        isMarkdown ? super.readablePasteboardTypes + [.png, .tiff, .fileURL] : super.readablePasteboardTypes
    }

    override func paste(_ sender: Any?) {
        if let md = imageMarkdown(from: .general) {
            if !md.isEmpty { insertImages(md) }
            return
        }
        super.paste(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hasDroppableImage(sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        hasDroppableImage(sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        if hasDroppableImage(pb) {
            let idx = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            setSelectedRange(NSRange(location: min(idx, (string as NSString).length), length: 0))
            if let md = imageMarkdown(from: pb) {
                if !md.isEmpty { insertImages(md) }
                window?.makeFirstResponder(self)
                return true
            }
        }
        return super.performDragOperation(sender)
    }

    override func insertNewline(_ sender: Any?) {
        let ns = string as NSString
        let loc = selectedRange().location
        let line = ns.lineRange(for: NSRange(location: loc, length: 0))
        var indent = ""
        var i = line.location
        while i < loc {
            let c = ns.character(at: i)
            guard c == 32 || c == 9, let u = Unicode.Scalar(c) else { break }
            indent.unicodeScalars.append(u)
            i += 1
        }
        super.insertNewline(sender)
        if !indent.isEmpty { insertText(indent, replacementRange: selectedRange()) }
    }
}

// MARK: - Line number ruler

final class LineNumberRuler: NSRulerView {
    weak var textView: NSTextView?
    private var lineStarts = [0]
    private var dirty = true
    private var pending = false

    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 36
        NotificationCenter.default.addObserver(self, selector: #selector(textChanged),
            name: NSTextStorage.didProcessEditingNotification, object: textView.textStorage)
    }
    required init(coder: NSCoder) { fatalError() }

    @objc private func textChanged() {
        dirty = true
        needsDisplay = true
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pending = false
            self.rebuild()
            self.updateThickness()
        }
    }

    func updateThickness() {
        let digits = max(3, String(lineStarts.count).count)
        let w = CGFloat(digits) * (Prefs.fontSize - 1) * 0.62 + 16
        if abs(ruleThickness - w) > 0.5 { ruleThickness = w }
        needsDisplay = true
    }

    private func rebuild() {
        guard dirty, let ts = textView?.textStorage else { return }
        let ns = ts.string as NSString
        let len = ns.length
        var starts = [0]
        var buf = [unichar](repeating: 0, count: 8192)
        var pos = 0
        while pos < len {
            let n = min(8192, len - pos)
            ns.getCharacters(&buf, range: NSRange(location: pos, length: n))
            for i in 0..<n where buf[i] == 10 { starts.append(pos + i + 1) }
            pos += n
        }
        lineStarts = starts
        dirty = false
    }

    private func lineNumber(at loc: Int) -> Int {
        var lo = 0, hi = lineStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStarts[mid] <= loc { lo = mid } else { hi = mid - 1 }
        }
        return lo + 1
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        rebuild()
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: Prefs.fontSize - 1, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let origin = tv.textContainerOrigin
        func draw(_ n: Int, _ r: NSRect) {
            let s = NSAttributedString(string: String(n), attributes: attrs)
            let size = s.size()
            let y = convert(NSPoint(x: 0, y: r.minY + origin.y), from: tv).y
            s.draw(at: NSPoint(x: bounds.maxX - size.width - 6, y: y + (r.height - size.height) / 2))
        }
        let ns = tv.string as NSString
        let glyphs = lm.glyphRange(forBoundingRect: tv.visibleRect, in: tc)
        lm.enumerateLineFragments(forGlyphRange: glyphs) { r, _, _, gr, _ in
            let cr = lm.characterRange(forGlyphRange: gr, actualGlyphRange: nil)
            if cr.location == 0 || ns.character(at: cr.location - 1) == 10 {
                draw(self.lineNumber(at: cr.location), r)
            }
        }
        if lm.extraLineFragmentTextContainer != nil {
            draw(lineStarts.count, lm.extraLineFragmentRect)
        }
    }
}

// MARK: - Window controller

final class EditorWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation, WKNavigationDelegate {
    let scrollView = NSScrollView()
    let split = NSSplitView()
    var web: WKWebView?
    var webReady = false
    var templateURL: URL?
    var renderWork: DispatchWorkItem?
    var highlighter: Highlighter!
    var texContainer: NSView?
    var pdfView: PDFView?
    var texError: NSTextField?
    var texTmp: URL?
    var texBusy = false
    var texDirty = false
    var texWork: DispatchWorkItem?
    var previewOn: Bool { web != nil || texContainer != nil }
    var textView: EditorTextView!
    var ruler: LineNumberRuler!

    init(document: Document) {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable],
                           backing: .buffered, defer: false)
        win.tabbingMode = .preferred
        win.tabbingIdentifier = "ed"
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.delegate = self

        let layout = NSLayoutManager()
        layout.allowsNonContiguousLayout = true
        document.storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 900, height: CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)

        let tv = EditorTextView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), textContainer: container)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isRichText = false
        tv.importsGraphics = false
        tv.doc = document
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.textContainerInset = NSSize(width: 4, height: 6)
        tv.drawsBackground = true
        tv.backgroundColor = NSColor.textBackgroundColor
        tv.typingAttributes = Prefs.attrs
        textView = tv

        scrollView.documentView = tv
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        ruler = LineNumberRuler(scrollView: scrollView, textView: tv)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        split.isVertical = true
        split.dividerStyle = .thin
        split.addArrangedSubview(scrollView)
        win.contentView = split
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(syncScroll),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(scheduleRender),
            name: NSTextStorage.didProcessEditingNotification, object: document.storage)

        highlighter = Highlighter(textView: tv, document: document, clip: scrollView.contentView)
        applyPrefs()
        win.center()
        DispatchQueue.main.async { [weak self] in self?.highlighter.schedule() }
        if ["md", "markdown", "mdown", "mkd"].contains(document.fileURL?.pathExtension.lowercased() ?? "") {
            DispatchQueue.main.async { [weak self] in self?.setPreview(true) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: .edPrefs, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc func prefsChanged() {
        if let doc = document as? Document {
            doc.storage.setAttributes(Prefs.attrs, range: NSRange(location: 0, length: doc.storage.length))
        }
        applyPrefs()
    }

    func applyPrefs() {
        textView.typingAttributes = Prefs.attrs
        let wrap = Prefs.wrap
        let tc = textView.textContainer!
        scrollView.hasHorizontalScroller = !wrap
        textView.isHorizontallyResizable = !wrap
        tc.widthTracksTextView = wrap
        if wrap {
            textView.autoresizingMask = [.width]
            let w = scrollView.contentSize.width - scrollView.verticalRulerView!.ruleThickness
            textView.frame.size.width = max(w, 100)
            tc.containerSize = NSSize(width: max(w, 100), height: CGFloat.greatestFiniteMagnitude)
        } else {
            textView.autoresizingMask = []
            tc.containerSize = NSSize(width: 1e7, height: 1e7)
        }
        scrollView.rulersVisible = Prefs.lineNumbers
        ruler.updateThickness()
    }

    // MARK: Markdown preview

    func setPreview(_ on: Bool) {
        if on && previewOn { return }
        if on, Lang.detect(document?.fileURL) == .latex { startTeX(); return }
        if !on { stopTeX() }
        if on, web == nil {
            let w = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
            w.navigationDelegate = self
            web = w
            split.addArrangedSubview(w)
            split.adjustSubviews()
            split.setPosition(split.bounds.width / 2, ofDividerAt: 0)
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ed-preview-\(UUID().uuidString).html")
            try? Markdown.page(katexDir: Bundle.main.resourceURL?.appendingPathComponent("katex")).write(to: url, atomically: true, encoding: .utf8)
            templateURL = url
            webReady = false
            w.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        } else if !on, let w = web {
            w.navigationDelegate = nil
            w.removeFromSuperview()
            web = nil
            webReady = false
            if let u = templateURL { try? FileManager.default.removeItem(at: u) }
            templateURL = nil
        }
    }

    @objc func toggleMarkdownPreview(_ sender: Any?) { setPreview(!previewOn) }

    // MARK: LaTeX preview

    func startTeX() {
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        let v = PDFView(frame: box.bounds)
        v.autoresizingMask = [.width, .height]
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        let l = NSTextField(wrappingLabelWithString: "")
        l.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        l.textColor = .white
        l.drawsBackground = true
        l.backgroundColor = NSColor.systemRed.withAlphaComponent(0.9)
        l.isSelectable = true
        l.lineBreakMode = .byCharWrapping
        l.maximumNumberOfLines = 0
        l.autoresizingMask = [.width, .maxYMargin]
        l.isHidden = true
        box.addSubview(v)
        box.addSubview(l)
        texContainer = box; pdfView = v; texError = l
        texTmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ed3z-tex-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: texTmp!, withIntermediateDirectories: true)
        split.addArrangedSubview(box)
        split.adjustSubviews()
        split.setPosition(split.bounds.width / 2, ofDividerAt: 0)
        compileTeX()
    }

    func stopTeX() {
        guard let box = texContainer else { return }
        texWork?.cancel()
        box.removeFromSuperview()
        texContainer = nil; pdfView = nil; texError = nil
        if let t = texTmp { try? FileManager.default.removeItem(at: t) }
        texTmp = nil
    }

    func scheduleTeX() {
        texWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.compileTeX() }
        texWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: w)
    }

    func compileTeX() {
        guard let doc = document as? Document, let tmp = texTmp, texContainer != nil else { return }
        if texBusy { texDirty = true; return }
        texBusy = true
        texDirty = false
        let src = doc.storage.string
        let dir = doc.fileURL?.deletingLastPathComponent()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = TeX.build(source: src, workDir: dir, tmp: tmp)
            DispatchQueue.main.async {
                guard let self else { return }
                self.texBusy = false
                self.showTeX(result)
                if self.texDirty { self.compileTeX() }
            }
        }
    }

    func showTeX(_ r: TeX.Result) {
        guard let v = pdfView, let l = texError else { return }
        if let data = r.pdf, let newDoc = PDFDocument(data: data) {
            var idx = 0
            var pt = CGPoint.zero
            if let old = v.document, let page = v.currentPage, let d = v.currentDestination {
                idx = old.index(for: page); pt = d.point
            }
            v.document = newDoc
            if let page = newDoc.page(at: min(idx, newDoc.pageCount - 1)) {
                v.go(to: PDFDestination(page: page, at: pt))
            }
            l.isHidden = true
        } else {
            l.stringValue = r.message ?? "Build failed."
            let w = max(l.superview?.bounds.width ?? 400, 100)
            l.preferredMaxLayoutWidth = w
            let h = l.sizeThatFits(NSSize(width: w, height: CGFloat.greatestFiniteMagnitude)).height
            l.frame = NSRect(x: 0, y: 0, width: w, height: min(h, 220))
            l.isHidden = false
        }
    }

    @objc func buildLaTeX(_ sender: Any?) {
        if texContainer == nil { setPreview(true) } else { compileTeX() }
    }

    @objc func scheduleRender() {
        if texContainer != nil { scheduleTeX(); return }
        guard web != nil else { return }
        renderWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.render() }
        renderWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    func render() {
        guard let web, webReady, let doc = document as? Document else { return }
        func js(_ s: String) -> String {
            let d = (try? JSONEncoder().encode([s])) ?? Data("[\"\"]".utf8)
            return String(decoding: d, as: UTF8.self).dropFirst().dropLast().description
        }
        let base = doc.fileURL?.deletingLastPathComponent().absoluteString ?? ""
        web.evaluateJavaScript("setContent(\(js(Markdown.html(doc.storage.string))),\(js(base)));") { [weak self] _, _ in
            self?.syncScroll()
        }
    }

    @objc func syncScroll() {
        guard let web, webReady else { return }
        let clip = scrollView.contentView
        let total = (scrollView.documentView?.frame.height ?? 0) - clip.bounds.height
        let f = total > 0 ? min(max(clip.bounds.origin.y / total, 0), 1) : 0
        web.evaluateJavaScript("scrollFrac(\(f));", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { webReady = true; render() }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .linkActivated, let url = action.request.url {
            if url.isFileURL && url.fragment != nil { decisionHandler(.allow); return }
            if url.scheme == "http" || url.scheme == "https" || url.scheme == "mailto" || url.isFileURL { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func windowWillClose(_ notification: Notification) { setPreview(false) }

    // Actions (reached through the responder chain)
    @objc func toggleWrap(_ sender: Any?) { Prefs.wrap.toggle(); Prefs.changed() }
    @objc func toggleLineNumbers(_ sender: Any?) { Prefs.lineNumbers.toggle(); Prefs.changed() }
    @objc func biggerFont(_ sender: Any?) { Prefs.fontSize += 1; Prefs.changed() }
    @objc func smallerFont(_ sender: Any?) { Prefs.fontSize -= 1; Prefs.changed() }
    @objc func resetFont(_ sender: Any?) { Prefs.fontSize = 13; Prefs.changed() }
    override func newWindowForTab(_ sender: Any?) { NSDocumentController.shared.newDocument(sender) }

    @objc func goToLine(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "行へ移動"
        alert.addButton(withTitle: "移動")
        alert.addButton(withTitle: "キャンセル")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard let win = window else { return }
        alert.beginSheetModal(for: win) { [weak self] resp in
            guard resp == .alertFirstButtonReturn, let self, let n = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), n > 0 else { return }
            let ns = self.textView.string as NSString
            var loc = 0
            var line = 1
            while line < n && loc < ns.length {
                loc = NSMaxRange(ns.lineRange(for: NSRange(location: loc, length: 0)))
                line += 1
            }
            let r = ns.lineRange(for: NSRange(location: min(loc, ns.length), length: 0))
            self.textView.setSelectedRange(r)
            self.textView.scrollRangeToVisible(r)
            self.textView.showFindIndicator(for: r)
            win.makeFirstResponder(self.textView)
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleWrap(_:)): item.state = Prefs.wrap ? .on : .off
        case #selector(toggleLineNumbers(_:)): item.state = Prefs.lineNumbers ? .on : .off
        case #selector(toggleMarkdownPreview(_:)): item.state = previewOn ? .on : .off
        case #selector(buildLaTeX(_:)): return Lang.detect(document?.fileURL) == .latex
        default: break
        }
        return true
    }
}

// MARK: - App & menus

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.mainMenu = buildMenu()
        NSApp.activate(ignoringOtherApps: true)
    }
}

func mi(_ title: String, _ sel: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = [.command], tag: Int = 0) -> NSMenuItem {
    let m = NSMenuItem(title: title, action: sel, keyEquivalent: key)
    if !key.isEmpty { m.keyEquivalentModifierMask = mods }
    m.tag = tag
    return m
}

func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
    let menu = NSMenu(title: title)
    items.forEach { menu.addItem($0) }
    let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    parent.submenu = menu
    return parent
}

func buildMenu() -> NSMenu {
    let main = NSMenu()
    let name = "ed3z"
    main.addItem(submenu(name, [
        mi("\(name) について", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
        .separator(),
        mi("\(name) を隠す", #selector(NSApplication.hide(_:)), "h"),
        mi("ほかを隠す", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
        mi("すべて表示", #selector(NSApplication.unhideAllApplications(_:))),
        .separator(),
        mi("\(name) を終了", #selector(NSApplication.terminate(_:)), "q"),
    ]))

    let recent = submenu("Open Recent", [mi("履歴を消去", NSSelectorFromString("clearRecentDocuments:"))])
    recent.title = "最近使った項目"
    main.addItem(submenu("ファイル", [
        mi("新規", #selector(NSDocumentController.newDocument(_:)), "n"),
        mi("新規タブ", #selector(NSWindow.newWindowForTab(_:)), "t"),
        mi("開く…", #selector(NSDocumentController.openDocument(_:)), "o"),
        recent,
        .separator(),
        mi("閉じる", #selector(NSWindow.performClose(_:)), "w"),
        mi("保存…", #selector(NSDocument.save(_:)), "s"),
        mi("別名で保存…", #selector(NSDocument.saveAs(_:)), "s", [.command, .shift]),
        mi("保存した状態に戻す", #selector(NSDocument.revertToSaved(_:))),
    ]))

    main.addItem(submenu("編集", [
        mi("取り消す", Selector(("undo:")), "z"),
        mi("やり直す", Selector(("redo:")), "z", [.command, .shift]),
        .separator(),
        mi("カット", #selector(NSText.cut(_:)), "x"),
        mi("コピー", #selector(NSText.copy(_:)), "c"),
        mi("ペースト", #selector(NSText.paste(_:)), "v"),
        mi("すべてを選択", #selector(NSText.selectAll(_:)), "a"),
        .separator(),
        mi("検索…", #selector(NSResponder.performTextFinderAction(_:)), "f", tag: 1),
        mi("置換…", #selector(NSResponder.performTextFinderAction(_:)), "f", [.command, .option], tag: 12),
        mi("次を検索", #selector(NSResponder.performTextFinderAction(_:)), "g", tag: 2),
        mi("前を検索", #selector(NSResponder.performTextFinderAction(_:)), "g", [.command, .shift], tag: 3),
        mi("選択部分を検索に使用", #selector(NSResponder.performTextFinderAction(_:)), "e", tag: 7),
        .separator(),
        mi("行へ移動…", Selector(("goToLine:")), "l"),
    ]))

    main.addItem(submenu("表示", [
        mi("行を折り返す", Selector(("toggleWrap:")), "w", [.command, .option]),
        mi("行番号", Selector(("toggleLineNumbers:")), "l", [.command, .option]),
        mi("プレビュー（Markdown / LaTeX）", Selector(("toggleMarkdownPreview:")), "p", [.command, .shift]),
        mi("LaTeX をビルド", Selector(("buildLaTeX:")), "b"),
        .separator(),
        mi("文字を大きく", Selector(("biggerFont:")), "="),
        mi("文字を小さく", Selector(("smallerFont:")), "-"),
        mi("文字サイズをリセット", Selector(("resetFont:")), "0"),
        .separator(),
        mi("フルスクリーン", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
    ]))

    let windowMenu = submenu("ウインドウ", [
        mi("しまう", #selector(NSWindow.performMiniaturize(_:)), "m"),
        mi("拡大/縮小", #selector(NSWindow.performZoom(_:))),
        .separator(),
        mi("前のタブ", #selector(NSWindow.selectPreviousTab(_:)), "[", [.command, .shift]),
        mi("次のタブ", #selector(NSWindow.selectNextTab(_:)), "]", [.command, .shift]),
        mi("タブを新規ウインドウに移動", #selector(NSWindow.moveTabToNewWindow(_:))),
        mi("すべてのウインドウを統合", #selector(NSWindow.mergeAllWindows(_:))),
        .separator(),
        mi("すべてを手前に移動", #selector(NSApplication.arrangeInFront(_:))),
    ])
    main.addItem(windowMenu)
    NSApp.windowsMenu = windowMenu.submenu
    return main
}

let app = NSApplication.shared
_ = NSDocumentController.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
