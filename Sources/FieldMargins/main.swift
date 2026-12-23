import AppKit
import SwiftUI

let sample = (1...30).map { "Line \($0) with enough words that it has to wrap somewhere in the field" }.joined(separator: "\n")

struct Case { let name: String; let view: AnyView }

@MainActor func margins<V: View>(_ v: V) -> [(String, AnyView)] {
    [
        ("none", AnyView(v)),
        ("content trailing 38", AnyView(v.contentMargins(.trailing, 38, for: .scrollContent))),
        ("content all 20", AnyView(v.contentMargins(.all, 20, for: .scrollContent))),
        ("indicators all 10", AnyView(v.contentMargins(.all, 10, for: .scrollIndicators))),
        ("automatic all 20", AnyView(v.contentMargins(.all, 20, for: .automatic))),
        ("content trailing 0", AnyView(v.contentMargins(.trailing, 0, for: .scrollContent))),
    ]
}

@MainActor func dump(_ view: NSView, _ root: NSView, _ depth: Int) {
    let r = view.convert(view.bounds, to: root)
    var line = String(repeating: "  ", count: depth) + "\(type(of: view)) \(r) flipped=\(view.isFlipped)"
    if let s = view as? NSScrollView {
        line += " contentInsets=\(s.contentInsets) auto=\(s.automaticallyAdjustsContentInsets) scrollerInsets=\(s.scrollerInsets) style=\(s.scrollerStyle.rawValue) hasV=\(s.hasVerticalScroller) offset=\(s.contentView.bounds.origin)"
    }
    if let t = view as? NSTextView {
        line += " inset=\(t.textContainerInset) origin=\(t.textContainerOrigin) container=\(t.textContainer?.size ?? .zero) padding=\(t.textContainer?.lineFragmentPadding ?? -1)"
        if let m = t.layoutManager, let c = t.textContainer { m.ensureLayout(for: c); line += " used=\(m.usedRect(for: c))" }
    }
    if let f = view as? NSTextField { line += " cellTitle=\(f.cell?.titleRect(forBounds: f.bounds) ?? .zero)" }
    print(line)
    for s in view.subviews { dump(s, root, depth + 1) }
}

@main struct Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let out = CommandLine.arguments[1]
        let text = Binding.constant(sample)
        var cases: [Case] = []
        for (n, v) in margins(TextEditor(text: text).font(.body)) { cases.append(.init(name: "TextEditor " + n, view: v)) }
        for (n, v) in margins(TextField("Prompt", text: text, axis: .vertical).textFieldStyle(.plain).lineLimit(5)) {
            cases.append(.init(name: "TextField " + n, view: v))
        }
        for (i, c) in cases.enumerated() {
            for focus in [false, true] {
                let window = NSWindow(contentRect: .init(x: 100, y: 100, width: 300, height: 160), styleMask: [.titled], backing: .buffered, defer: false)
                let host = NSHostingView(rootView: c.view.frame(width: 300, height: 160))
                window.contentView = host
                window.makeKeyAndOrderFront(nil)
                RunLoop.main.run(until: Date().addingTimeInterval(0.25))
                func find(_ v: NSView) -> NSView? {
                    if v is NSTextView || v is NSTextField { return v }
                    for s in v.subviews { if let f = find(s) { return f } }
                    return nil
                }
                if focus, let f = find(host) {
                    window.makeFirstResponder(f)
                    if let editor = window.firstResponder as? NSTextView {
                        editor.setSelectedRange(.init(location: 0, length: 0))
                        editor.scrollRangeToVisible(.init(location: 0, length: 0))
                    }
                    RunLoop.main.run(until: Date().addingTimeInterval(0.25))
                }
                print("== \(c.name) focus=\(focus)")
                dump(host, host, 1)
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/\(i)-\(focus ? "focus" : "rest").png"))
                }
                window.orderOut(nil)
            }
        }
        exit(0)
    }
}
