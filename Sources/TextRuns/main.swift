import AppKit
import SwiftUI

// Text(AttributedString) with font and backgroundColor runs: sizes, baselines,
// Text.Layout's line and run metrics, and a bitmap of each case at 2x.

struct Dump: TextRenderer {
    let write: (String) -> Void
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for (i, line) in layout.enumerated() {
            let b = line.typographicBounds
            write(String(format: "  line %d rect %.3f %.3f %.3f %.3f origin %.3f %.3f asc %.4f desc %.4f lead %.4f",
                i, b.rect.minX, b.rect.minY, b.rect.width, b.rect.height, b.origin.x, b.origin.y, b.ascent,
                b.descent, b.leading))
            for (j, run) in line.enumerated() {
                let r = run.typographicBounds
                write(String(format: "    run %d glyphs %d rect %.3f %.3f %.3f %.3f origin %.3f %.3f asc %.4f desc %.4f lead %.4f",
                    j, run.count, r.rect.minX, r.rect.minY, r.rect.width, r.rect.height, r.origin.x, r.origin.y,
                    r.ascent, r.descent, r.leading))
            }
            ctx.draw(line)
        }
    }
}

struct Case {
    let name: String
    let text: AttributedString
    var width: CGFloat? = nil
    var limit: Int? = nil
    var font: Font = .body
}

func s(_ text: String, _ font: Font? = nil, _ back: Color? = nil, underline: Bool = false) -> AttributedString {
    var a = AttributedString(text)
    if let font { a.font = font }
    if let back { a.backgroundColor = back }
    if underline { a.underlineStyle = .single }
    return a
}

let mono12 = Font.system(size: 12, design: .monospaced)
let bodyMono = Font.body.monospaced()
let big = Font.system(size: 26)

let cases: [Case] = [
    Case(name: "01-plain", text: s("Plain xgH")),
    Case(name: "02-plain-3", text: s("One\nTwo\nThree")),
    Case(name: "03-mono12", text: s("Body ") + s("code", mono12) + s(" xgH")),
    Case(name: "04-bodymono", text: s("Body ") + s("code", bodyMono) + s(" xgH")),
    Case(name: "05-bold", text: s("Body ") + s("bold", .body.bold()) + s(" xgH")),
    Case(name: "06-big-line2", text: s("One\nTwo ") + s("Big", big) + s("\nThree")),
    Case(name: "07-big-line1", text: s("One ") + s("Big", big) + s("\nTwo\nThree")),
    Case(name: "08-big-line3", text: s("One\nTwo\nThree ") + s("Big", big)),
    Case(name: "09-small", text: s("One ") + s("small", .caption) + s("\n") + s("all small", .caption) + s("\nThree")),
    Case(name: "10-all-small", text: s("all small\ntwo", .caption)),
    Case(name: "11-all-big", text: s("all big\ntwo", big)),
    Case(name: "12-title-style", text: s("One ") + s("Title", .title2) + s("\nTwo\nThree")),
    Case(name: "13-back", text: s("One ") + s("back", nil, .red) + s(" end")),
    Case(name: "14-back-mono", text: s("One ") + s("code", mono12, .red) + s(" end\nTwo")),
    Case(name: "15-back-small-beside-big", text: s("a", nil, .red) + s("Big", big, .blue) + s("c", .caption, .green) + s("\nb", nil, .red)),
    Case(name: "16-back-wrap", text: s("Some words before ") + s("a background run that wraps over lines", nil, .red) + s(" and after"), width: 120),
    Case(name: "17-back-newline", text: s("One\n\nThree", nil, .red)),
    Case(name: "18-back-lines", text: s("Line one\nLine two", nil, .red)),
    Case(name: "19-back-spaces", text: s("a") + s("  b  ", nil, .red) + s("c")),
    Case(name: "20-empty-line-big", text: s("One\n") + s("\n", big) + s("Three")),
    Case(name: "21-newline-big", text: s("One") + s("\n", big) + s("Two")),
    Case(name: "22-cut-in-big", text: s("Small words then ") + s("Big words that go on", big), width: 180, limit: 1),
    Case(name: "23-cut-in-small", text: s("Big ", big) + s("small words that go on and on"), width: 150, limit: 1),
    Case(name: "24-cut-back", text: s("Some ") + s("words that go on and on", nil, .red), width: 100, limit: 1),
    Case(name: "25-underline-mixed", text: s("One ", nil, nil, underline: true) + s("Big", big, nil, underline: true) + s(" two", nil, nil, underline: true)),
    Case(name: "26-style-leading", text: s("One ") + s("callout", .callout) + s("\nTwo ") + s("largeTitle", .largeTitle)),
    Case(name: "27-trailing-big-space", text: s("One") + s(" ", big) + s("\nTwo")),
    Case(name: "28-env-title", text: s("One ") + s("body", .body) + s("\nTwo"), font: .title),
    Case(name: "29-back-trailing-space-wrap", text: s("aaaa bbbb cccc dddd eeee ffff", nil, .red), width: 60),
    Case(name: "30-back-mono-in-big-line", text: s("Big ", big) + s("code", mono12, .red)),
]

final class Lines { var all: [String] = [] }

@main struct Probe {
    @MainActor static func main() {
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        let log = Lines()
        _ = NSApplication.shared
        for c in cases {
            log.all.append("case \(c.name)")
            let plain = Text(c.text).font(c.font).lineLimit(c.limit)
            let view = plain.frame(width: c.width, alignment: .leading).foregroundStyle(.black)
            // The size and baselines a parent sees.
            let host = NSHostingView(rootView: plain
                .alignmentGuide(.firstTextBaseline) { d in
                    log.all.append(String(format: "  size %.4f %.4f first %.4f last %.4f", d.width, d.height,
                        d[.firstTextBaseline], d[.lastTextBaseline]))
                    return d[.firstTextBaseline]
                }
                .frame(width: c.width, alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)))
            let fit = host.fittingSize
            host.frame = CGRect(origin: .zero, size: fit)
            host.layoutSubtreeIfNeeded()
            log.all.append(String(format: "  fitting %.4f %.4f", fit.width, fit.height))
            let dump = ImageRenderer(content: view.textRenderer(Dump { log.all.append($0) }))
            dump.scale = 2
            _ = dump.cgImage
            let renderer = ImageRenderer(content: view.background(.white))
            renderer.scale = 2
            if let image = renderer.cgImage {
                let rep = NSBitmapImageRep(cgImage: image)
                log.all.append("  image \(rep.pixelsWide) \(rep.pixelsHigh)")
                try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(c.name + ".png"))
            } else {
                log.all.append("  image none")
            }
        }
        try! log.all.joined(separator: "\n").write(to: out.appendingPathComponent("text-runs.txt"), atomically: true, encoding: .utf8)
    }
}
