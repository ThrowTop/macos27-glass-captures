import AppKit
import SwiftUI
import ScreenCaptureKit
import UniformTypeIdentifiers

let args = CommandLine.arguments
let out = URL(fileURLWithPath: args.count > 1 ? args[1] : "out", isDirectory: true)
let ap = args.count > 2 ? args[2] : "light"
let wantScale = args.count > 3 ? Int(args[3])! : 1
var logText = ""
func log(_ s: String) {
    logText += "[\(ap) \(wantScale)x] \(s)\n"
    try? logText.write(to: out.appendingPathComponent("log-\(ap)-\(wantScale)x.txt"), atomically: true, encoding: .utf8)
}

final class Model: ObservableObject {
    @Published var a = Color(.sRGB, red: 0.25, green: 0.55, blue: 0.80, opacity: 0.6)
    @Published var b = Color(.sRGB, red: 0.85, green: 0.40, blue: 0.20, opacity: 1)
    @Published var c = Color.accentColor
    @Published var showB = true
    var writes = [0, 0, 0]
}
let model = Model()

struct Content: View {
    @ObservedObject var m = model
    func bind(_ i: Int, _ k: ReferenceWritableKeyPath<Model, Color>) -> Binding<Color> {
        Binding(get: { m[keyPath: k] }, set: { v in m.writes[i] += 1; log("write \(i) \(v)"); m[keyPath: k] = v })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ColorPicker("With opacity", selection: bind(0, \.a))
            if m.showB { ColorPicker("Without opacity", selection: bind(1, \.b), supportsOpacity: false) }
            ColorPicker("Accent", selection: bind(2, \.c))
            Text("Body text")
        }.padding(20).frame(width: 260, height: 220)
    }
}

func hex(_ c: NSColor?) -> String {
    guard let c else { return "nil" }
    var s = "\(c.type.rawValue)"
    if let r = c.usingColorSpace(.sRGB) { s = String(format: "%.4f,%.4f,%.4f,%.4f", r.redComponent, r.greenComponent, r.blueComponent, r.alphaComponent) }
    if c.type == .catalog { s += " \(c.colorNameComponent)" }
    return s
}
func dump(_ v: NSView, _ depth: Int, _ into: inout String) {
    let f = v.convert(v.bounds, to: nil)
    let h = v.window?.frame.height ?? 0
    var s = String(repeating: "  ", count: depth) + "\(type(of: v)) x=\(f.minX) y=\(h - f.maxY) w=\(f.width) h=\(f.height)"
    if v.isHidden { s += " HIDDEN" }
    if v.alphaValue != 1 { s += " alpha=\(v.alphaValue)" }
    if let t = v as? NSTextField { s += " text='\(t.stringValue)' font=\(t.font?.fontName ?? "")/\(t.font?.pointSize ?? 0) color=\(hex(t.textColor)) size=\(t.controlSize.rawValue) bezel=\(t.isBezeled)/\(t.bezelStyle.rawValue)" }
    if let b = v as? NSButton { s += " title='\(b.title)' size=\(b.controlSize.rawValue) bezel=\(b.bezelStyle.rawValue) bordered=\(b.isBordered) tip=\(b.toolTip ?? "")" }
    if let l = v.layer { s += " r=\(l.cornerRadius) z=\(l.zPosition)"; if let bg = l.backgroundColor { s += " bg=\(hex(NSColor(cgColor: bg)))" } }
    if let e = v as? NSVisualEffectView { s += " material=\(e.material.rawValue) blend=\(e.blendingMode.rawValue)" }
    into += s + "\n"
    for c in v.subviews { dump(c, depth + 1, &into) }
}
func wells(_ v: NSView) -> [NSColorWell] { (v as? NSColorWell).map { [$0] } ?? v.subviews.flatMap(wells) }
func find(_ v: NSView, _ name: String) -> [NSView] {
    (String(describing: type(of: v)).contains(name) && !v.isHiddenOrHasHiddenAncestor ? [v] : []) + v.subviews.flatMap { find($0, name) }
}
func save(_ i: CGImage, _ name: String) {
    let u = out.appendingPathComponent("\(ap)-\(wantScale)x-\(name).png")
    guard let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d)
}

@MainActor final class Driver: NSObject, NSApplicationDelegate {
    var win: NSWindow!
    var stripes: NSWindow!
    func applicationDidFinishLaunching(_ n: Notification) { Task { await run(); NSApp.terminate(nil) } }
    func wait(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
    // Display pixels round one window, 40 pt margin.
    func shot(_ w: NSWindow, _ name: String) async {
        let s = NSScreen.screens[0]
        var r = CGRect(x: w.frame.minX - 40, y: s.frame.maxY - w.frame.maxY - 20, width: w.frame.width + 80, height: w.frame.height + 60)
        r = r.intersection(CGRect(origin: .zero, size: s.frame.size))
        let png = out.appendingPathComponent("\(ap)-1x-\(name).png").path
        let req = out.appendingPathComponent("request.txt")
        // The runner's shell takes the picture (scripts/run.sh), so this app is never asked for permission.
        try? "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))|\(png)\n".write(to: req, atomically: true, encoding: .utf8)
        for _ in 0..<60 { await wait(50); if !FileManager.default.fileExists(atPath: req.path) { break } }
        log("shot \(name) scale=\(s.backingScaleFactor) frame=\(w.frame) visible=\(w.isVisible) key=\(w.isKeyWindow) main=\(w.isMainWindow) active=\(NSApp.isActive)")
    }
    // A layer's own drawing at 4x; the runner's display has no Retina mode.
    func big(_ v: NSView, _ name: String) {
        let k: CGFloat = 4, m: CGFloat = 4, n = v.bounds.size
        guard let l = v.layer, let c = CGContext(data: nil, width: Int((n.width + 2 * m) * k), height: Int((n.height + 2 * m) * k), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { log("no layer \(name)"); return }
        func scale(_ x: CALayer) { x.contentsScale = k; x.setNeedsDisplay(); x.sublayers?.forEach(scale) }
        scale(l); CATransaction.flush()
        c.scaleBy(x: k, y: k); c.translateBy(x: m, y: m)
        if l.contentsAreFlipped() { c.translateBy(x: 0, y: n.height); c.scaleBy(x: 1, y: -1) }
        l.render(in: c); if let i = c.makeImage() { save(i, "4x-" + name) }
    }
    func layers(_ l: CALayer, _ d: Int, _ s: inout String) {
        s += String(repeating: "  ", count: d) + "\(type(of: l)) f=\(l.frame) b=\(l.bounds) r=\(l.cornerRadius) o=\(l.opacity) bw=\(l.borderWidth) bg=\(l.backgroundColor.map { hex(NSColor(cgColor: $0)) } ?? "-") bc=\(l.borderWidth > 0 ? hex(l.borderColor.flatMap { NSColor(cgColor: $0) }) : "-") sh=\(l.shadowOpacity)/\(l.shadowRadius)/\(l.shadowOffset)"
        if let g = l as? CAGradientLayer { s += " grad=\((g.colors ?? []).map { hex(NSColor(cgColor: $0 as! CGColor)) }) loc=\(g.locations ?? []) \(g.startPoint)-\(g.endPoint)" }
        if let g = l as? CAShapeLayer { s += " path=\(g.path?.boundingBox ?? .zero) fill=\(g.fillColor.map { hex(NSColor(cgColor: $0)) } ?? "-") stroke=\(g.strokeColor.map { hex(NSColor(cgColor: $0)) } ?? "-") lw=\(g.lineWidth)" }
        if l.mask != nil { s += " MASK" }; s += "\n"
        l.sublayers?.forEach { layers($0, d + 1, &s) }
    }
    func mouse(_ t: NSEvent.EventType, _ p: NSPoint, _ w: NSWindow, _ flags: NSEvent.ModifierFlags = []) {
        if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1) { NSApp.postEvent(e, atStart: false) }
    }
    func click(_ v: NSView) async {
        let p = v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil)
        mouse(.leftMouseDown, p, v.window!); await wait(60); mouse(.leftMouseUp, p, v.window!); await wait(700)
    }
    func refocus() async { if !NSApp.isActive { log("app was not active"); NSApp.activate(ignoringOtherApps: true); await wait(300) } }
    func state(_ p: NSColorPanel, _ s: String) { log("\(s): color=\(hex(p.color)) showsAlpha=\(p.showsAlpha) visible=\(p.isVisible) frame=\(p.frame) wells=\(wells(win.contentView!).map { $0.isActive }) writes=\(model.writes) a=\(model.a) b=\(model.b) c=\(model.c)") }

    func run() async {
        if wantScale == 2 {
            let o = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
            let modes = (CGDisplayCopyAllDisplayModes(CGMainDisplayID(), o) as? [CGDisplayMode]) ?? []
            log("modes " + modes.map { "\($0.width)x\($0.height)/\($0.pixelWidth)" }.joined(separator: " "))
            guard let m = modes.filter({ $0.pixelWidth == 2 * $0.width && $0.width >= 900 && $0.height >= 700 }).max(by: { $0.width < $1.width }) else { log("no 2x mode"); return }
            log("set mode \(m.width)x\(m.height) \(CGDisplaySetDisplayMode(CGMainDisplayID(), m, nil).rawValue)"); await wait(1500)
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: ap == "dark" ? .darkAqua : .aqua)
        let top = NSScreen.screens[0].frame.maxY
        stripes = NSWindow(contentRect: NSRect(x: 640, y: top - 740, width: 384, height: 710), styleMask: .borderless, backing: .buffered, defer: false)
        stripes.backgroundColor = ap == "dark" ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.96, alpha: 1)
        stripes.isReleasedWhenClosed = false
        stripes.orderFront(nil)
        win = NSWindow(contentRect: NSRect(x: 50, y: top - 400, width: 260, height: 220), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: Content()); win.title = "Wells"
        NSApp.activate(ignoringOtherApps: true); win.makeKeyAndOrderFront(nil)
        await wait(900)
        await shot(win, "wells-closed")
        var w = wells(win.contentView!)
        log("wells \(w.count) \(w.map { "\(type(of: $0)) \($0.frame) style=\($0.colorWellStyle.rawValue) alpha=\($0.supportsAlpha)" })")
        let t0 = ProcessInfo.processInfo.systemUptime
        await click(w[0])
        log("click elapsed \(ProcessInfo.processInfo.systemUptime - t0)")
        let p = NSColorPanel.shared
        if !p.isVisible { log("click did not open; activating"); w[0].activate(true); await wait(600) }
        log("default frame=\(p.frame)")
        await wait(400)
        p.setFrameTopLeftPoint(NSPoint(x: 700, y: top - 60))
        await wait(400)
        state(p, "opened A")
        log("panel title='\(p.title)' mode=\(p.mode.rawValue) style=\(p.styleMask.rawValue) level=\(p.level.rawValue) min=\(p.minSize) max=\(p.maxSize) cmin=\(p.contentMinSize) cmax=\(p.contentMaxSize) hides=\(p.hidesOnDeactivate) floating=\(p.isFloatingPanel) keyIfNeeded=\(p.becomesKeyOnlyIfNeeded) movableBG=\(p.isMovableByWindowBackground) toolbar=\(p.toolbar?.items.map { "\($0.itemIdentifier.rawValue)|\($0.label)" } ?? []) tstyle=\(p.toolbarStyle.rawValue) titleVis=\(p.titleVisibility.rawValue) opaque=\(p.isOpaque) bg=\(p.backgroundColor!)")
        var d = ""; dump(p.contentView!.superview!, 0, &d)
        try? d.write(to: out.appendingPathComponent("tree-\(ap)-\(wantScale)x-wheel-alpha.txt"), atomically: true, encoding: .utf8)
        await refocus(); await shot(p, "wheel-alpha-mainkey"); await shot(win, "wells-active0")
        // Drag on the wheel, then hold a slider knob.
        if let wheel = find(p.contentView!, "WheelView").first {
            let c = wheel.convert(NSPoint(x: wheel.bounds.midX, y: wheel.bounds.midY), to: nil)
            mouse(.leftMouseDown, NSPoint(x: c.x + 20, y: c.y), p); await wait(80)
            for i in 1...5 { mouse(.leftMouseDragged, NSPoint(x: c.x + 20 + CGFloat(i) * 6, y: c.y + CGFloat(i) * 8), p); await wait(40) }
            await shot(p, "wheel-pressed"); state(p, "wheel drag"); log("panel key after press \(p.isKeyWindow)")
            mouse(.leftMouseUp, NSPoint(x: c.x + 50, y: c.y + 40), p); await wait(400)
        }
        let sl = find(p.contentView!, "NSColorSlider")
        for (i, x) in p.toolbar!.items.enumerated() { if let im = x.image { var q = CGRect(x: 0, y: 0, width: im.size.width * 4, height: im.size.height * 4); log("tab \(i) \(im.size)"); if let g = im.cgImage(forProposedRect: &q, context: nil, hints: nil) { save(g, "4x-tab\(i)") } } }
        p.color = NSColor(srgbRed: 0.25, green: 0.55, blue: 0.80, alpha: 0.6); await wait(400)
        for (i, x) in sl.enumerated() { var t = ""; layers(x.layer!, 0, &t); log("slider layers \(i)\n\(t)"); big(x, "slider\(i)") }
        if let x = find(p.contentView!, "WheelView").first { big(x, "wheel") }
        if let x = find(p.contentView!, "PanelColorWell").first { big(x, "panelwell") }
        big(w[0], "well-active")
        log("sliders \(sl.map { "\($0.frame) \($0.convert($0.bounds, to: nil))" })")
        for (i, s) in sl.enumerated() where i < 2 {
            let f = s.convert(s.bounds, to: nil)
            mouse(.leftMouseDown, NSPoint(x: f.minX + f.width * 0.5, y: f.midY), p); await wait(60)
            mouse(.leftMouseDragged, NSPoint(x: f.minX + f.width * 0.4, y: f.midY), p); await wait(600)
            await shot(p, "slider\(i)-pressed")
            mouse(.leftMouseUp, NSPoint(x: f.minX + f.width * 0.4, y: f.midY), p); await wait(400)
            state(p, "slider \(i) to 0.4")
        }
        // Known colour, panel key.
        p.color = NSColor(srgbRed: 0.25, green: 0.55, blue: 0.80, alpha: 0.6)
        p.makeKey(); await wait(500); await shot(p, "wheel-alpha-panelkey")
        p.color = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1); await wait(400); await shot(p, "wheel-white")
        p.color = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0); await wait(400); await shot(p, "wheel-black-clear")
        p.color = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1); await wait(400); await shot(p, "wheel-red")
        // Second well switches the panel.
        win.makeKeyAndOrderFront(nil); await wait(200)
        w = wells(win.contentView!)
        await click(w[1]); state(p, "clicked B"); await wait(300)
        d = ""; dump(p.contentView!.superview!, 0, &d)
        try? d.write(to: out.appendingPathComponent("tree-\(ap)-\(wantScale)x-wheel-opaque.txt"), atomically: true, encoding: .utf8)
        await shot(p, "wheel-opaque-mainkey"); await shot(win, "wells-active1")
        await click(w[2]); state(p, "clicked accent"); await shot(p, "wheel-accent")
        await click(w[2]); state(p, "clicked accent again")
        // Sliders tab.
        await click(w[0]); state(p, "clicked A")
        p.color = NSColor(srgbRed: 0.25, green: 0.55, blue: 0.80, alpha: 0.6)
        p.mode = .RGB; await wait(900)
        d = ""; dump(p.contentView!.superview!, 0, &d)
        try? d.write(to: out.appendingPathComponent("tree-\(ap)-\(wantScale)x-rgb-alpha.txt"), atomically: true, encoding: .utf8)
        await shot(p, "rgb-alpha"); state(p, "rgb")
        p.makeKey(); await wait(300); await shot(p, "rgb-alpha-panelkey")
        w = wells(win.contentView!); await click(w[1]); await shot(p, "rgb-opaque")
        p.mode = .wheel; await wait(700); await click(w[0])
        // Resizing.
        let old = p.frame
        p.setFrame(NSRect(x: 660, y: old.maxY - 600, width: 340, height: 600), display: true); await wait(500)
        await shot(p, "wheel-large"); log("large \(p.frame)")
        p.setFrame(old, display: true); await wait(400)
        // Inactive app: natural, then kept visible.
        if let f = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" }) {
            f.activate(); await wait(900); state(p, "inactive natural active=\(NSApp.isActive)")
            await shot(p, "inactive-natural")
            p.hidesOnDeactivate = false; p.orderFrontRegardless(); await wait(700)
            await shot(p, "inactive-kept"); await shot(win, "wells-inactive")
            p.hidesOnDeactivate = true
            NSApp.activate(ignoringOtherApps: true); win.makeKeyAndOrderFront(nil); await wait(700)
        }
        // Lifetime.
        w = wells(win.contentView!)
        if !w[1].isActive { await click(w[1]) }
        state(p, "before removing B"); model.showB = false; await wait(700); state(p, "removed active B")
        let writes = model.writes; p.color = .green; await wait(300); log("write after removal: \(writes) -> \(model.writes)")
        w = wells(win.contentView!); await click(w[0]); state(p, "A active again")
        p.performClose(nil); await wait(500); state(p, "panel closed")
        await click(wells(win.contentView!)[0]); state(p, "reopened")
        win.close(); await wait(500); log("window closed: panel visible=\(p.isVisible)")
        log("done")
    }
}

@main struct Main {
    @MainActor static func main() {
        let d = Driver(); let app = NSApplication.shared; app.delegate = d
        withExtendedLifetime(d) { app.run() }
    }
}
