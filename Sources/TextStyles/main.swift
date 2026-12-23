import AppKit
import CoreText
import SwiftUI

// Italic fonts (what they resolve to, widths, line metrics) and strikethrough
// (place, thickness, order over glyphs), text drawn at 16x.

final class Lines { var all: [String] = [] }
let log = Lines()
func w(_ s: String) { log.all.append(s); print(s); fflush(stdout) }

struct Dump: TextRenderer {
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for (i, line) in layout.enumerated() {
            for (j, run) in line.enumerated() {
                let r = run.typographicBounds
                w(String(format: "    line %d run %d glyphs %d x %.4f width %.4f baseline %.4f asc %.4f desc %.4f lead %.4f",
                    i, j, run.count, r.rect.minX, r.rect.width, r.origin.y, r.ascent, r.descent, r.leading))
            }
            ctx.draw(line)
        }
    }
}

struct FontInfo: View {
    @Environment(\.fontResolutionContext) var context
    let name: String
    let font: Font
    var body: some View {
        let r = font.resolve(in: context)
        let f = r.ctFont
        w(String(format: "font %@: %@ size %.2f italic %d asc %.4f desc %.4f lead %.4f uPos %.4f uThick %.4f xH %.4f capH %.4f slant %.3f",
            name, CTFontCopyPostScriptName(f) as String, CTFontGetSize(f), r.isItalic ? 1 : 0,
            CTFontGetAscent(f), CTFontGetDescent(f), CTFontGetLeading(f), CTFontGetUnderlinePosition(f),
            CTFontGetUnderlineThickness(f), CTFontGetXHeight(f), CTFontGetCapHeight(f), CTFontGetSlantAngle(f)))
        w("    variation \(String(describing: CTFontCopyVariation(f))) url \(String(describing: CTFontCopyAttribute(f, kCTFontURLAttribute)))")
        if let os2 = CTFontCopyTable(f, CTFontTableTag(kCTFontTableOS2), []) as Data?, os2.count > 30 {
            func i16(_ o: Int) -> Int { Int(Int16(bitPattern: UInt16(os2[o]) << 8 | UInt16(os2[o + 1]))) }
            w("    OS/2 strikeSize \(i16(26)) strikePosition \(i16(28)) upem \(CTFontGetUnitsPerEm(f))")
        }
        return Text("x")
    }
}

func a(_ t: String, _ font: Font? = nil, strike: Text.LineStyle? = nil, under: Bool = false) -> AttributedString {
    var s = AttributedString(t)
    if let font { s.font = font }
    if let strike { s.strikethroughStyle = strike }
    if under { s.underlineStyle = .single }
    return s
}

let gap = "x\u{a0}\u{a0}\u{a0}\u{a0}\u{a0}\u{a0}x"
let pangram = "The quick brown fox jumps, 0123456789"
let big = Font.system(size: 26)

@main struct Probe {
    @MainActor static func image(_ name: String, _ view: some View, column: Double?, scale: Double = 16, out: URL) {
        let renderer = ImageRenderer(content: view.background(.white))
        renderer.scale = scale
        guard let image = renderer.cgImage else { w("  no image"); return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
        w("  image \(rep.pixelsWide) \(rep.pixelsHigh)")
        guard let column else { return }
        let x = Int(Double(rep.pixelsWide) * column)
        var row = 0
        var text = "  rows"
        while row < rep.pixelsHigh {
            if let c = rep.colorAt(x: x, y: row)?.usingColorSpace(.sRGB), c.redComponent + c.greenComponent + c.blueComponent < 2.97 {
                text += String(format: " %.4f:%.2f,%.2f,%.2f", Double(row) / scale, c.redComponent, c.greenComponent, c.blueComponent)
            }
            row += 1
        }
        w(text)
    }

    @MainActor static func text(_ name: String, _ t: Text, column: Double? = 0.5, out: URL) {
        w("case \(name)")
        let host = NSHostingView(rootView: t.alignmentGuide(.firstTextBaseline) { d in
            w(String(format: "  size %.4f %.4f first %.4f", d.width, d.height, d[.firstTextBaseline]))
            return d[.firstTextBaseline]
        }.frame(width: nil, alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let dump = ImageRenderer(content: t.textRenderer(Dump()))
        _ = dump.cgImage
        image(name, t.foregroundStyle(.black), column: column, out: out)
    }

    @MainActor static func main() {
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        _ = NSApplication.shared
        let fonts: [(String, Font)] = [
            ("body", .body), ("body.italic", .body.italic()), ("body.bold", .body.bold()), ("body.bold.italic", .body.bold().italic()),
            ("caption.italic", .caption.italic()), ("largeTitle.italic", .largeTitle.italic()), ("title2.italic", .title2.italic()),
            ("headline.italic", .headline.italic()), ("system26.italic", big.italic()), ("system40bold.italic", .system(size: 40, weight: .bold).italic()),
            ("mono.italic", .body.monospaced().italic()), ("mono.bold.italic", .body.monospaced().bold().italic()),
        ]
        for (n, f) in fonts {
            let r = ImageRenderer(content: FontInfo(name: n, font: f))
            _ = r.cgImage
        }
        for (n, f) in fonts { text("width-" + n, Text(pangram).font(f), column: nil, out: out) }
        let strikes: [(String, Font)] = [
            ("body", .body), ("caption", .caption), ("title2", .title2), ("largeTitle", .largeTitle), ("system26", big),
            ("system40bold", .system(size: 40, weight: .bold)), ("bodybold", .body.weight(.bold)), ("mono", .body.monospaced()),
            ("italic", .body.italic()), ("light", .body.weight(.light)),
        ]
        for (n, f) in strikes { text("strike-" + n, Text(gap).font(f).strikethrough(), out: out) }
        text("strike-underline", Text(gap).strikethrough().underline(), out: out)
        text("strike-red-over-black", Text("HHHHHH").font(big).strikethrough(true, color: .red), column: 0.04, out: out)
        text("underline-red-over-black", Text("ggggg").font(big).underline(true, color: .red), column: nil, out: out)
        text("strike-mixed-small", Text(a("One ") + a(gap, .caption, strike: .single) + a(" Big", big)), out: out)
        text("strike-mixed-all", Text(a("xx\u{a0}\u{a0}\u{a0}\u{a0}", strike: .single) + a("\u{a0}\u{a0}\u{a0}Big", big, strike: .single)), column: 0.15, out: out)
        text("strike-mixed-all-right", Text(a("xx\u{a0}\u{a0}\u{a0}\u{a0}", strike: .single) + a("\u{a0}\u{a0}\u{a0}Big", big, strike: .single)), column: 0.4, out: out)
        text("strike-wrap", Text(a("one two three four five six", strike: .single)), column: nil, out: out)
        text("strike-run-blue", Text(a("ab ") + a(gap, strike: .init(color: .blue))), out: out)
        text("strike-italic-run", Text(a("Body ") + a("italic", .body.italic()) + a(" xgH")), column: nil, out: out)
        // At screen scales: the lines' pixels, and with the baseline between pixels.
        let shifts: [Double] = [0, 0.25, 0.5]
        for scale in [1.0, 2.0] {
            for (n, f) in strikes {
                for shift in shifts {
                    let t = Text(gap).font(f)
                    let id = "\(n)-at\(Int(scale))x-shift\(Int(shift * 100))"
                    w("pixels strike-" + id)
                    image("px-strike-" + id, t.strikethrough().foregroundStyle(.black).padding(.top, shift), column: 0.5, scale: scale, out: out)
                    w("pixels underline-" + id)
                    image("px-underline-" + id, t.underline().foregroundStyle(.black).padding(.top, shift), column: 0.5, scale: scale, out: out)
                }
            }
            image("px-descenders-at\(Int(scale))x", Text("gjpqy (Qx)").font(big).underline().foregroundStyle(.black), column: nil, scale: scale, out: out)
        }
        // The modifiers' scope.
        for (n, v) in [
            ("view italic, font inside", AnyView(HStack { Text(pangram).font(.body) }.italic())),
            ("view italic, italic(false) inside", AnyView(HStack { Text(pangram).italic(false) }.italic())),
            ("view italic(false), italic font inside", AnyView(HStack { Text(pangram).font(.body.italic()) }.italic(false))),
            ("text italic font run", AnyView(Text(a(pangram, .body)).italic())),
            ("view strikethrough", AnyView(HStack { Text(pangram) }.strikethrough())),
            ("plain", AnyView(Text(pangram))),
        ] {
            w("scope \(n)")
            let r = ImageRenderer(content: v.textRenderer(Dump()))
            _ = r.cgImage
            image("scope-" + n.replacingOccurrences(of: " ", with: "-"), v.foregroundStyle(.black), column: nil, out: out)
        }
        try! log.all.joined(separator: "\n").write(to: out.appendingPathComponent("text-styles.txt"), atomically: true, encoding: .utf8)
    }
}
