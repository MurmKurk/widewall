import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WidewallCore

/// One photo tells how the displays stand. Every display shows four codes of a known size; where they are in the photo
/// tells how far apart the displays are, and which one stands higher.
@MainActor
final class DeskMeasure {
    static let shared = DeskMeasure()
    private var windows: [NSWindow] = []
    private weak var model: AppModel?
    private var order: [ScreenSpec] = []

    func start(_ model: AppModel) {
        guard windows.isEmpty else { return }
        self.model = model
        let layout = model.stage.layout
        order = layout.screens
        for (screen, id) in ScreenReader.identities() {
            guard let i = order.firstIndex(where: { $0.id == id }), let image = DeskPhoto.codes(display: i, px: order[i].px, mm: order[i].mm) else { continue }
            let w = CodeWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            // Above everything, the menu bar too: a code under the menu bar is a code less.
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: Codes(image: image, controls: order[i].isMain, measure: self).ignoresSafeArea())
            w.setFrame(screen.frame, display: true)
            if order[i].isMain { w.makeKeyAndOrderFront(nil) } else { w.orderFrontRegardless() }
            windows.append(w)
        }
    }

    func stop() {
        for w in windows { w.orderOut(nil) }
        windows = []; model = nil
        NSApp.windows.first { $0.identifier?.rawValue == "main" }?.makeKeyAndOrderFront(nil)
    }

    /// nil when nothing was chosen.
    func choose() -> Data? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose the photo of your desk with the codes on every display."
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return (try? Data(contentsOf: url)) ?? Data()
    }

    /// nil when it worked, else what to do better.
    func read(_ data: Data) async -> String? {
        guard let model, !order.isEmpty else { return nil }
        let sizes = order.map(\.mm)
        let result: Result<[CGPoint], Error> = await Task.detached(priority: .userInitiated) {
            // Upright and at full size: the codes are small in a photo of a whole desk.
            Result { try DeskPhoto.measure(decodeImage(data, maxPixel: 12000) ?? { throw DeskPhoto.Problem.unclear }(), sizes: sizes) }
        }.value
        // Cancelled while it was reading.
        guard self.model != nil else { return nil }
        switch result {
        case .success(let corners):
            let ids = order.map(\.id)
            withAnimation(Motion.mode) { model.stage.change { $0.place(Array(zip(ids, corners)).map { (id: $0, at: $1) }) } }
            stop()
            if let s = model.stage.trial?.seams.first { model.say("Measured: \(NumberBox.string(s.gap)) mm between \(ScreenSpec.screenName(ofID: s.a)) and \(ScreenSpec.screenName(ofID: s.b))") }
            return nil
        case .failure(let error):
            return error.localizedDescription
        }
    }
}

private final class CodeWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private struct Codes: View {
    var image: CGImage
    var controls: Bool
    var measure: DeskMeasure
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        ZStack {
            Image(decorative: image, scale: 1).resizable().interpolation(.none)
            if controls {
                VStack(spacing: 14) {
                    Text("Take one photo of your desk").font(Theme.display(34)).tracking(-0.8)
                    Text(problem ?? "Stand straight in front of it, far enough back to see every code on every display.")
                        .font(.system(size: 15)).foregroundStyle(problem == nil ? Color(white: 0.35) : Color(red: 0.65, green: 0.1, blue: 0.1))
                        .multilineTextAlignment(.center).frame(maxWidth: 420)
                    HStack(spacing: 10) {
                        Group {
                            PhoneCamera(onPhoto: read).frame(width: 172, height: 32)
                            Button("Choose Photo…") { if let photo = measure.choose() { read(photo) } }.buttonStyle(FlatButton(height: 32))
                        }
                        .disabled(busy)
                        Button("Cancel") { measure.stop() }.buttonStyle(FlatButton(height: 32)).keyboardShortcut(.cancelAction)
                    }
                    if busy { ProgressView().controlSize(.small) }
                }
                .foregroundStyle(.black)
            }
        }
        .environment(\.colorScheme, .light)
    }

    private func read(_ photo: Data) {
        busy = true
        Task { problem = await measure.read(photo); busy = false }
    }
}

/// "Take Photo" on an iPhone nearby: macOS fills this menu itself (Continuity Camera) and hands the photo back.
private struct PhoneCamera: NSViewRepresentable {
    var onPhoto: (Data) -> Void

    func makeNSView(context: Context) -> Button { let b = Button(); b.onPhoto = onPhoto; return b }
    func updateNSView(_ view: Button, context: Context) { view.onPhoto = onPhoto }

    final class Button: NSView, @preconcurrency NSServicesMenuRequestor {
        var onPhoto: ((Data) -> Void)?
        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            guard subviews.isEmpty else { return }
            let host = NSHostingView(rootView: SwiftUI.Button("Take It with iPhone") { [weak self] in self?.open() }.buttonStyle(FlatButton(primary: true, height: 32)).environment(\.colorScheme, .light))
            host.frame = bounds; host.autoresizingMask = [.width, .height]
            addSubview(host)
        }

        private func open() {
            window?.makeFirstResponder(self)
            let menu = NSMenu(), item = NSMenuItem(title: "Import from iPhone or iPad", action: nil, keyEquivalent: "")
            item.identifier = NSMenuItem.importFromDeviceIdentifier
            menu.addItem(item)
            if let e = NSApp.currentEvent { NSMenu.popUpContextMenu(menu, with: e, for: self) }
        }

        override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
            if let returnType, NSImage.imageTypes.contains(returnType.rawValue) { return self }
            return super.validRequestor(forSendType: sendType, returnType: returnType)
        }

        func readSelection(from pboard: NSPasteboard) -> Bool {
            guard let type = pboard.availableType(from: NSImage.imageTypes.map { NSPasteboard.PasteboardType($0) }), let data = pboard.data(forType: type) else { return false }
            onPhoto?(data)
            return true
        }
    }
}
