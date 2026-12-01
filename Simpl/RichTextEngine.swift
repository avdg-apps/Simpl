import SwiftUI
import Combine
#if os(iOS)
import UIKit
typealias PFont = UIFont
typealias PColor = UIColor
typealias PTextView = UITextView
#else
import AppKit
typealias PFont = NSFont
typealias PColor = NSColor
typealias PTextView = NSTextView
#endif

// MARK: - Fonts
enum FontTools {
    static let featured = ["Georgia", "Times New Roman", "Palatino", "Baskerville", "Hoefler Text", "Helvetica Neue", "Arial",
                           "Avenir Next", "Verdana", "Trebuchet MS", "Gill Sans", "Optima", "Futura", "Courier New", "Menlo",
                           "American Typewriter", "Noteworthy", "Marker Felt"]
    static let sizes: [CGFloat] = [8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 48, 72]

    #if os(macOS)
    static let families: [String] = NSFontManager.shared.availableFontFamilies.sorted()
    static func family(_ f: PFont) -> String { f.familyName ?? f.fontName }
    static func isBold(_ f: PFont) -> Bool { f.fontDescriptor.symbolicTraits.contains(.bold) }
    static func isItalic(_ f: PFont) -> Bool { f.fontDescriptor.symbolicTraits.contains(.italic) }
    static func setBold(_ f: PFont, _ on: Bool) -> PFont {
        let m = NSFontManager.shared
        return on ? m.convert(f, toHaveTrait: .boldFontMask) : m.convert(f, toNotHaveTrait: .boldFontMask)
    }
    static func setItalic(_ f: PFont, _ on: Bool) -> PFont {
        let m = NSFontManager.shared
        return on ? m.convert(f, toHaveTrait: .italicFontMask) : m.convert(f, toNotHaveTrait: .italicFontMask)
    }
    static func withSize(_ f: PFont, _ s: CGFloat) -> PFont { NSFontManager.shared.convert(f, toSize: s) }
    static func withFamily(_ f: PFont, _ name: String) -> PFont { NSFontManager.shared.convert(f, toFamily: name) }
    #else
    static let families: [String] = UIFont.familyNames.sorted()
    static func family(_ f: PFont) -> String { f.familyName }
    static func isBold(_ f: PFont) -> Bool { f.fontDescriptor.symbolicTraits.contains(.traitBold) }
    static func isItalic(_ f: PFont) -> Bool { f.fontDescriptor.symbolicTraits.contains(.traitItalic) }
    private static func setTrait(_ f: PFont, _ trait: UIFontDescriptor.SymbolicTraits, _ on: Bool) -> PFont {
        var t = f.fontDescriptor.symbolicTraits
        if on { t.insert(trait) } else { t.remove(trait) }
        guard let d = f.fontDescriptor.withSymbolicTraits(t) else { return f }
        return UIFont(descriptor: d, size: f.pointSize)
    }
    static func setBold(_ f: PFont, _ on: Bool) -> PFont { setTrait(f, .traitBold, on) }
    static func setItalic(_ f: PFont, _ on: Bool) -> PFont { setTrait(f, .traitItalic, on) }
    static func withSize(_ f: PFont, _ s: CGFloat) -> PFont { f.withSize(s) }
    static func withFamily(_ f: PFont, _ name: String) -> PFont {
        var d = UIFontDescriptor(fontAttributes: [.family: name])
        if let t = d.withSymbolicTraits(f.fontDescriptor.symbolicTraits) { d = t }
        return UIFont(descriptor: d, size: f.pointSize)
    }
    #endif

    static func base(_ size: CGFloat = 17) -> PFont { withFamily(PFont.systemFont(ofSize: size), "Georgia") }
}

// MARK: - Colours ("Automatic" text colour adapts to light/dark, like Word)
enum Ink {
    static var automatic: PColor {
        #if os(iOS)
        return UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.94, green: 0.92, blue: 0.90, alpha: 1) : UIColor(red: 0.16, green: 0.12, blue: 0.10, alpha: 1) }
        #else
        return NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.94, green: 0.92, blue: 0.90, alpha: 1) : NSColor(srgbRed: 0.16, green: 0.12, blue: 0.10, alpha: 1) }
        #endif
    }
    static func rgb(_ c: PColor) -> (CGFloat, CGFloat, CGFloat)? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        #if os(iOS)
        return c.getRed(&r, green: &g, blue: &b, alpha: &a) ? (r, g, b) : nil
        #else
        guard let s = c.usingColorSpace(.sRGB) else { return nil }
        s.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
        #endif
    }
    /// Near-black / near-white is treated as "Automatic" so a document saved in dark mode isn't white-on-white in light mode.
    static func isAutomatic(_ c: PColor) -> Bool {
        guard let v = rgb(c) else { return true }
        return max(v.0, v.1, v.2) < 0.28 || min(v.0, v.1, v.2) > 0.86
    }
}

enum FormatDefaults {
    static func paragraph() -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineHeightMultiple = 1.2
        p.paragraphSpacing = 6
        return p
    }
    static var attributes: [NSAttributedString.Key: Any] {
        [.font: FontTools.base(), .foregroundColor: Ink.automatic, .paragraphStyle: paragraph()]
    }
}

enum ListKind { case bullet, number }

enum DocStyle: String, CaseIterable, Identifiable {
    case normal = "Normal", title = "Title", heading1 = "Heading 1", heading2 = "Heading 2", heading3 = "Heading 3", quote = "Quote"
    var id: String { rawValue }
    var size: CGFloat {
        switch self { case .title: return 32; case .heading1: return 26; case .heading2: return 21; case .heading3: return 18; default: return 17 }
    }
    var bold: Bool { [.title, .heading1, .heading2, .heading3].contains(self) }
    var italic: Bool { self == .quote }
}

struct FormatState: Equatable {
    var family = "Georgia"
    var size: CGFloat = 17
    var bold = false, italic = false, underline = false, strike = false
    var superscript = false, subscripted = false
    var alignment: NSTextAlignment = .natural
    var list: ListKind?
}

// MARK: - Controller (owns the text view; the ribbon calls these methods)
@MainActor
final class RichTextController: NSObject, ObservableObject {
    @Published var fmt = FormatState()
    weak var textView: PTextView?
    var onSave: ((Data, String) -> Void)?
    private var saveTask: Task<Void, Never>?
    private var applying = false

    private var storage: NSTextStorage? { textView?.textStorage }
    private var selRange: NSRange {
        get {
            #if os(iOS)
            return textView?.selectedRange ?? NSRange(location: 0, length: 0)
            #else
            return textView?.selectedRange() ?? NSRange(location: 0, length: 0)
            #endif
        }
        set {
            #if os(iOS)
            textView?.selectedRange = newValue
            #else
            textView?.setSelectedRange(newValue)
            #endif
        }
    }

    // MARK: Load / save (RTF, so notes keep fonts, sizes, colours and alignment)
    func attach(_ tv: PTextView, data: Data?, fallback: String) {
        textView = tv
        let doc = Self.load(data: data, fallback: fallback)
        storage?.setAttributedString(doc)
        tv.typingAttributes = doc.length > 0 ? doc.attributes(at: 0, effectiveRange: nil) : FormatDefaults.attributes
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    static func load(data: Data?, fallback: String) -> NSAttributedString {
        let doc: NSMutableAttributedString
        if let data, !data.isEmpty,
           let a = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) {
            doc = NSMutableAttributedString(attributedString: a)
        } else {
            doc = NSMutableAttributedString(string: fallback, attributes: FormatDefaults.attributes)
        }
        let full = NSRange(location: 0, length: doc.length)
        doc.enumerateAttribute(.foregroundColor, in: full, options: []) { v, r, _ in
            if let c = v as? PColor, !Ink.isAutomatic(c) { return }
            doc.addAttribute(.foregroundColor, value: Ink.automatic, range: r)
        }
        doc.enumerateAttribute(.font, in: full, options: []) { v, r, _ in
            if v == nil { doc.addAttribute(.font, value: FontTools.base(), range: r) }
        }
        doc.enumerateAttribute(.paragraphStyle, in: full, options: []) { v, r, _ in
            if v == nil { doc.addAttribute(.paragraphStyle, value: FormatDefaults.paragraph(), range: r) }
        }
        return doc
    }

    func flush() { saveTask?.cancel(); save() }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            if Task.isCancelled { return }
            self?.save()
        }
    }

    private func save() {
        guard let s = storage else { return }
        let copy = NSMutableAttributedString(attributedString: s)
        let full = NSRange(location: 0, length: copy.length)
        copy.enumerateAttribute(.foregroundColor, in: full, options: []) { v, r, _ in
            if let c = v as? PColor, Ink.isAutomatic(c) { copy.removeAttribute(.foregroundColor, range: r) }
        }
        let data = (try? copy.data(from: full, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])) ?? Data()
        onSave?(data, s.string)
    }

    fileprivate func didEdit() { scheduleSave(); refresh() }

    func focus() {
        #if os(iOS)
        textView?.becomeFirstResponder()
        #else
        textView?.window?.makeFirstResponder(textView)
        #endif
    }
    func undo() { textView?.undoManager?.undo() }
    func redo() { textView?.undoManager?.redo() }

    // MARK: Editing primitive (registers undo on macOS)
    private func edit(_ r: NSRange, _ change: () -> Void) {
        guard let tv = textView, let s = storage else { return }
        applying = true
        defer { applying = false }
        #if os(macOS)
        guard tv.shouldChangeText(in: r, replacementString: nil) else { return }
        #endif
        s.beginEditing(); change(); s.endEditing()
        #if os(macOS)
        tv.didChangeText()
        #else
        didEdit()
        #endif
    }

    // MARK: Character formatting
    private func applyFont(_ f: (PFont) -> PFont, in range: NSRange? = nil) {
        guard let tv = textView, let s = storage else { return }
        let r = range ?? selRange
        if r.length > 0 {
            edit(r) { s.enumerateAttribute(.font, in: r, options: []) { v, rr, _ in
                s.addAttribute(.font, value: f((v as? PFont) ?? FontTools.base()), range: rr) } }
        }
        let touchTyping = range != nil || r.length == 0
        if touchTyping {
            var t = tv.typingAttributes
            t[.font] = f((t[.font] as? PFont) ?? FontTools.base())
            tv.typingAttributes = t
        }
        refresh()
    }

    func toggleBold() { let on = !fmt.bold; applyFont { FontTools.setBold($0, on) } }
    func toggleItalic() { let on = !fmt.italic; applyFont { FontTools.setItalic($0, on) } }
    func setFamily(_ name: String) { applyFont { FontTools.withFamily($0, name) } }
    func setSize(_ size: CGFloat) { let v = min(max(size, 6), 144); applyFont { FontTools.withSize($0, v) } }
    func bumpSize(_ delta: CGFloat) { setSize(fmt.size + delta) }

    private func currentAttr(_ key: NSAttributedString.Key) -> Any? {
        guard let tv = textView, let s = storage else { return nil }
        let r = selRange
        if r.length > 0, r.location < s.length { return s.attribute(key, at: r.location, effectiveRange: nil) }
        return tv.typingAttributes[key]
    }

    private func setAttr(_ key: NSAttributedString.Key, _ value: Any?) {
        guard let tv = textView, let s = storage else { return }
        let r = selRange
        if r.length > 0 {
            edit(r) { if let value { s.addAttribute(key, value: value, range: r) } else { s.removeAttribute(key, range: r) } }
        }
        var t = tv.typingAttributes
        if let value { t[key] = value } else { t.removeValue(forKey: key) }
        tv.typingAttributes = t
        refresh()
    }

    private func toggleAttr(_ key: NSAttributedString.Key, _ value: Int) {
        let on = (currentAttr(key) as? NSNumber)?.intValue == value
        setAttr(key, on ? nil : NSNumber(value: value))
    }

    func toggleUnderline() { toggleAttr(.underlineStyle, NSUnderlineStyle.single.rawValue) }
    func toggleStrike() { toggleAttr(.strikethroughStyle, NSUnderlineStyle.single.rawValue) }
    func toggleSuperscript() { toggleAttr(.baselineOffset, 6) }
    func toggleSubscript() { toggleAttr(.baselineOffset, -4) }
    func setColor(_ c: PColor) { setAttr(.foregroundColor, c) }
    func setHighlight(_ c: PColor?) { setAttr(.backgroundColor, c) }

    func clearFormatting() {
        guard let tv = textView, let s = storage else { return }
        let r = selRange
        if r.length > 0 { edit(r) { s.setAttributes(FormatDefaults.attributes, range: r) } }
        tv.typingAttributes = FormatDefaults.attributes
        refresh()
    }

    // MARK: Paragraph formatting
    private func restyle(_ range: NSRange, _ change: (NSMutableParagraphStyle) -> Void) {
        guard let s = storage, range.length > 0 else { return }
        s.enumerateAttribute(.paragraphStyle, in: range, options: []) { v, rr, _ in
            let p = (v as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? FormatDefaults.paragraph()
            change(p)
            s.addAttribute(.paragraphStyle, value: p, range: rr)
        }
    }

    private func mapParagraphs(_ change: (NSMutableParagraphStyle) -> Void) {
        guard let tv = textView, let s = storage else { return }
        let para = (s.string as NSString).paragraphRange(for: selRange)
        if para.length > 0 { edit(para) { restyle(para, change) } }
        var t = tv.typingAttributes
        let p = (t[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? FormatDefaults.paragraph()
        change(p)
        t[.paragraphStyle] = p
        tv.typingAttributes = t
        refresh()
    }

    func setAlignment(_ a: NSTextAlignment) { mapParagraphs { $0.alignment = a } }
    func setDirection(_ d: NSWritingDirection) { mapParagraphs { $0.baseWritingDirection = d } }
    func setLineSpacing(_ m: CGFloat) { mapParagraphs { $0.lineHeightMultiple = m } }
    func indent(_ delta: CGFloat) {
        mapParagraphs { p in
            let hanging = p.headIndent > p.firstLineHeadIndent
            p.firstLineHeadIndent = max(0, p.firstLineHeadIndent + delta)
            p.headIndent = max(0, p.headIndent + delta)
            if hanging { p.tabStops = [NSTextTab(textAlignment: .left, location: p.headIndent, options: [:])] }
        }
    }

    func apply(_ style: DocStyle) {
        guard let s = storage else { return }
        let para = (s.string as NSString).paragraphRange(for: selRange)
        applyFont({ FontTools.setItalic(FontTools.setBold(FontTools.withSize($0, style.size), style.bold), style.italic) }, in: para)
        mapParagraphs { p in
            p.paragraphSpacingBefore = style == .normal || style == .quote ? 0 : 10
            p.paragraphSpacing = style == .title ? 14 : 6
            p.firstLineHeadIndent = style == .quote ? 28 : 0
            p.headIndent = style == .quote ? 28 : 0
        }
    }

    // MARK: Lists ("•<tab>" / "1.<tab>" with a hanging indent, so they look like Word lists in every language)
    private func marker(in line: String) -> (kind: ListKind, length: Int, number: Int)? {
        if line.hasPrefix("•\t") { return (.bullet, 2, 0) }
        let digits = line.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(".\t") else { return nil }
        return (.number, digits.count + 2, Int(digits) ?? 1)
    }

    private func listStyle(_ on: Bool) -> (NSMutableParagraphStyle) -> Void {
        { p in
            p.firstLineHeadIndent = 0
            p.headIndent = on ? 28 : 0
            p.tabStops = on ? [NSTextTab(textAlignment: .left, location: 28, options: [:])] : []
            p.defaultTabInterval = 28
        }
    }

    func toggleList(_ kind: ListKind) {
        guard let s = storage else { return }
        let sel = selRange
        let region = (s.string as NSString).paragraphRange(for: sel)
        var paras: [NSRange] = []
        if region.length == 0 { paras = [region] } else {
            var loc = region.location
            while loc < NSMaxRange(region) {
                let pr = (s.string as NSString).paragraphRange(for: NSRange(location: loc, length: 0))
                paras.append(pr); loc = NSMaxRange(pr)
            }
        }
        let ns = s.string as NSString
        let allSame = paras.allSatisfy { marker(in: ns.substring(with: $0))?.kind == kind }
        var totalDelta = 0
        let typing = textView?.typingAttributes ?? FormatDefaults.attributes
        edit(region) {
            for (i, pr) in paras.enumerated().reversed() {
                let line = (s.string as NSString).substring(with: pr)
                let attrs = pr.location < s.length ? s.attributes(at: pr.location, effectiveRange: nil) : typing
                if let e = marker(in: line) {
                    s.deleteCharacters(in: NSRange(location: pr.location, length: e.length)); totalDelta -= e.length
                }
                if !allSame {
                    let m = kind == .bullet ? "•\t" : "\(i + 1).\t"
                    s.insert(NSAttributedString(string: m, attributes: attrs), at: pr.location); totalDelta += m.utf16.count
                }
                let fresh = (s.string as NSString).paragraphRange(for: NSRange(location: min(pr.location, s.length), length: 0))
                restyle(fresh, listStyle(!allSame))
            }
        }
        if paras.count == 1 { selRange = NSRange(location: max(region.location, sel.location + totalDelta), length: sel.length) }
        else { selRange = NSRange(location: region.location, length: max(0, region.length + totalDelta)) }
        if var t = textView?.typingAttributes {
            let p = FormatDefaults.paragraph(); listStyle(!allSame)(p)
            t[.paragraphStyle] = p; textView?.typingAttributes = t
        }
        refresh()
    }

    // MARK: Typing shortcuts (auto-format as you write)
    fileprivate func handleTyping(_ range: NSRange, _ text: String) -> Bool {
        guard !applying, let s = storage, range.location <= s.length, range.length == 0 else { return true }
        let ns = s.string as NSString
        let para = ns.paragraphRange(for: NSRange(location: range.location, length: 0))
        let before = ns.substring(with: NSRange(location: para.location, length: range.location - para.location))

        if text == "\n", let m = marker(in: before) {
            if before.count == m.length {                    // empty item: end the list
                edit(para) {
                    s.deleteCharacters(in: NSRange(location: para.location, length: m.length))
                    restyle(NSRange(location: para.location, length: max(0, para.length - m.length)), listStyle(false))
                }
                selRange = NSRange(location: para.location, length: 0)
                if var t = textView?.typingAttributes { let p = FormatDefaults.paragraph(); t[.paragraphStyle] = p; textView?.typingAttributes = t }
                return false
            }
            let next = m.kind == .bullet ? "•\t" : "\(m.number + 1).\t"
            let attrs = range.location > 0 ? s.attributes(at: range.location - 1, effectiveRange: nil) : FormatDefaults.attributes
            edit(range) { s.replaceCharacters(in: range, with: NSAttributedString(string: "\n" + next, attributes: attrs)) }
            selRange = NSRange(location: range.location + 1 + next.utf16.count, length: 0)
            return false
        }

        guard text == " " else { return true }
        var kind: ListKind?
        var number = 1
        if before == "-" || before == "*" { kind = .bullet }
        else if before.hasSuffix("."), before.count < 4, let n = Int(before.dropLast()), before.dropLast().allSatisfy({ $0.isASCII }) { kind = .number; number = n }

        if let kind {
            let attrs = s.length > 0 && para.location < s.length ? s.attributes(at: para.location, effectiveRange: nil) : FormatDefaults.attributes
            let m = kind == .bullet ? "•\t" : "\(number).\t"
            edit(para) {
                s.replaceCharacters(in: NSRange(location: para.location, length: before.utf16.count), with: NSAttributedString(string: m, attributes: attrs))
                restyle((s.string as NSString).paragraphRange(for: NSRange(location: para.location, length: 0)), listStyle(true))
            }
            selRange = NSRange(location: para.location + m.utf16.count, length: 0)
            if var t = textView?.typingAttributes {
                let p = FormatDefaults.paragraph(); listStyle(true)(p); t[.paragraphStyle] = p; textView?.typingAttributes = t
            }
            return false
        }
        if let style = ["#": DocStyle.heading1, "##": .heading2, "###": .heading3][before] {
            edit(para) { s.deleteCharacters(in: NSRange(location: para.location, length: before.utf16.count)) }
            selRange = NSRange(location: para.location, length: 0)
            apply(style)
            return false
        }
        return true
    }

    // MARK: Ribbon state
    fileprivate func refresh() {
        guard let tv = textView, let s = storage else { return }
        let r = selRange
        let a = r.length > 0 && r.location < s.length ? s.attributes(at: r.location, effectiveRange: nil) : tv.typingAttributes
        let f = (a[.font] as? PFont) ?? FontTools.base()
        var st = FormatState()
        st.family = FontTools.family(f)
        st.size = f.pointSize.rounded()
        st.bold = FontTools.isBold(f)
        st.italic = FontTools.isItalic(f)
        st.underline = ((a[.underlineStyle] as? NSNumber)?.intValue ?? 0) != 0
        st.strike = ((a[.strikethroughStyle] as? NSNumber)?.intValue ?? 0) != 0
        let off = (a[.baselineOffset] as? NSNumber)?.intValue ?? 0
        st.superscript = off > 0
        st.subscripted = off < 0
        st.alignment = (a[.paragraphStyle] as? NSParagraphStyle)?.alignment ?? .natural
        let ns = s.string as NSString
        let para = ns.paragraphRange(for: NSRange(location: min(r.location, ns.length), length: 0))
        st.list = para.length > 0 ? marker(in: ns.substring(with: para))?.kind : nil
        if st != fmt { fmt = st }
    }
}

#if os(iOS)
extension RichTextController: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) { didEdit() }
    func textViewDidChangeSelection(_ textView: UITextView) { refresh() }
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool { handleTyping(range, text) }
}
struct RichTextEditor: UIViewRepresentable {
    let controller: RichTextController
    let data: Data?
    let fallback: String
    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.backgroundColor = .clear
        tv.allowsEditingTextAttributes = true
        tv.alwaysBounceVertical = true
        tv.keyboardDismissMode = .interactive
        tv.textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 80, right: 0)
        tv.textContainer.lineFragmentPadding = 0
        tv.delegate = controller
        controller.attach(tv, data: data, fallback: fallback)
        return tv
    }
    func updateUIView(_ uiView: UITextView, context: Context) {}
}
#else
extension RichTextController: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) { didEdit() }
    func textViewDidChangeSelection(_ notification: Notification) { refresh() }
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool { handleTyping(range, text ?? "") }
}
struct RichTextEditor: NSViewRepresentable {
    let controller: RichTextController
    let data: Data?
    let fallback: String
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        guard let tv = scroll.documentView as? NSTextView else { return scroll }
        tv.isRichText = true
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.importsGraphics = false
        tv.usesFontPanel = false
        tv.isContinuousSpellCheckingEnabled = true
        tv.isGrammarCheckingEnabled = true
        tv.textContainerInset = NSSize(width: 0, height: 6)
        tv.textContainer?.lineFragmentPadding = 0
        NSSpellChecker.shared.automaticallyIdentifiesLanguages = true
        tv.delegate = controller
        controller.attach(tv, data: data, fallback: fallback)
        return scroll
    }
    func updateNSView(_ nsView: NSScrollView, context: Context) {}
}
#endif
