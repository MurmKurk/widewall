import SwiftUI
import WidewallCore

/// Your desk as it really stands: drag the displays, set their size, or let one photo do it.
struct SetupEditor: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let stage = model.stage
        VStack(spacing: 0) {
            HStack(spacing: 20) {
                HStack(spacing: 12) {
                    TextField("Name this setup", text: Binding(get: { stage.trial?.name ?? "" }, set: { n in stage.change { $0.name = n } }))
                        .textFieldStyle(.plain).font(Theme.strong).padding(.horizontal, 10).frame(width: 220, height: 30)
                        .background(Theme.fill, in: .rect(cornerRadius: 7)).accessibilityLabel("Name of this setup")
                    Text("\(model.screens.count) \(model.screens.count == 1 ? "display" : "displays")").foregroundStyle(Theme.ink2)
                }
                Spacer(minLength: 0)
                if let s = model.setup {
                    Button("Start Over") { stage.change { $0.frames = Setup(name: "", screens: ScreenReader.reported(model.screens)).frames } }
                        .buttonStyle(FlatButton()).help("Put \(s.name) back to what the displays say about themselves")
                }
                Button("Cancel") { stage.stopEditing(save: false) }.buttonStyle(FlatButton()).keyboardShortcut(.cancelAction)
                Button("Save Setup") { stage.stopEditing(save: true) }.buttonStyle(FlatButton(primary: true)).keyboardShortcut(.defaultAction)
            }
            .padding(.leading, 90).padding(.trailing, 14).frame(height: 52)
            .background { Theme.panel.contentShape(.rect).gesture(WindowDragGesture()) }
            StageView(room: 60)
            SetupTools().padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 20)
        }
    }
}

/// Under the desk in the editor (and on the first run): measuring, and the size of the picked display.
struct SetupTools: View {
    @Environment(AppModel.self) private var model
    @State private var lines = false
    @State private var guides = Guides()

    var body: some View {
        HStack(alignment: .top, spacing: 44) {
            if model.screens.count > 1 {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Let your desk measure itself").font(Theme.strong)
                    HStack(alignment: .top, spacing: 8) {
                        ToolCard(title: "One photo", text: "Your iPhone sees the gap and the heights. Right to about a millimetre.", art: .photo) { DeskMeasure.shared.start(model) }
                        ToolCard(title: lines ? "Hide the lines" : "Live lines", text: "They run over your real displays while you drag here. Straight lines, round circle: it fits.", art: .line) { lines.toggle() }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 580, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 14) {
                if let s = model.stage.layout.screens.first(where: { $0.id == model.stage.selected }) { DisplayForm(screen: s) } else { idle }
            }
            .frame(maxWidth: 620, minHeight: 150, alignment: .topLeading)
            Spacer(minLength: 0)
        }
        .onChange(of: lines) { draw() }
        .onChange(of: model.stage.layout) { draw() }
        .onDisappear { guides.hide() }
    }

    private func draw() {
        if lines, let s = model.stage.trial { guides.show(model.stage.layout, seams: s.seams) } else { guides.hide() }
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Select a display to change it").font(Theme.strong)
            Text("Drag displays to where they stand. They click into line with each other. Drag a pill to set the gap.")
                .foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 400, alignment: .leading)
    }
}

private struct DisplayForm: View {
    @Environment(AppModel.self) private var model
    var screen: ScreenSpec

    var body: some View {
        let stage = model.stage, f = stage.trial?.frames[screen.id] ?? .zero, reported = ScreenReader.reported([screen]).first?.mm ?? f.size
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(screen.name).font(Theme.strong)
                Text(verbatim: "\(Int(screen.px.width)) × \(Int(screen.px.height)) pixels, \(Int((screen.px.width / max(1, f.width) * 25.4).rounded())) per inch").foregroundStyle(Theme.ink2).lineLimit(1)
                Spacer()
                if abs(reported.width - f.width) + abs(reported.height - f.height) > 0.5 {
                    Button("Use Reported Size") { stage.change { $0.resize(screen.id, to: reported) } }.buttonStyle(FlatButton())
                        .help("The display says it is \(NumberBox.string(reported.width)) × \(NumberBox.string(reported.height)) mm")
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Size")
                    HStack(spacing: 12) {
                        ThinSlider(title: "Size in inches", value: Binding(get: { hypot(f.width, f.height) / 25.4 }, set: { scale(to: $0, f) }), range: 10...57) { on in
                            // The drawing holds still while you slide.
                            if !on { withAnimation(Motion.move) { stage.release() } }
                        }
                        .frame(minWidth: 120)
                        NumberBox(title: "Inches", value: hypot(f.width, f.height) / 25.4, unit: "inch") { scale(to: $0, f) }
                    }
                }
                GridRow {
                    Text("Picture area")
                    HStack(spacing: 8) {
                        NumberBox(title: "Width", value: f.width, unit: "×") { v in stage.change { $0.resize(screen.id, to: CGSize(width: v, height: f.height)) } }
                        NumberBox(title: "Height", value: f.height) { v in stage.change { $0.resize(screen.id, to: CGSize(width: f.width, height: v)) } }
                    }
                }
                GridRow {
                    Text("Above the desk")
                    NumberBox(title: "Above the desk", value: f.minY) { v in stage.change { $0 = $0.moved(screen.id, to: CGPoint(x: f.minX, y: v), snap: 0) } }
                }
            }
        }
    }

    private func scale(to inches: CGFloat, _ f: CGRect) {
        let k = inches * 25.4 / max(1, hypot(f.width, f.height))
        guard k > 0, inches >= 5, inches <= 120 else { return }
        model.stage.change { $0.resize(screen.id, to: CGSize(width: (f.width * k * 10).rounded() / 10, height: (f.height * k * 10).rounded() / 10)) }
    }
}

/// A large button with a little drawing of what it does.
private struct ToolCard: View {
    enum Art { case photo, line }
    @Environment(\.accent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(AppModel.self) private var model
    var title: String
    var text: String
    var art: Art
    var action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                drawing.frame(width: 104, height: 62)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Theme.strong)
                    Text(text).font(Theme.small).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14).frame(maxWidth: 286, minHeight: 104, maxHeight: .infinity)
            .background(hovered ? Theme.fill2 : Theme.fill, in: .rect(cornerRadius: 10)).contentShape(.rect)
        }
        .buttonStyle(.plain).offset(y: hovered && !reduce ? -3 : 0)
        .onHover { hovered = $0 }.animation(Motion.move(reduce: reduce), value: hovered)
        .accessibilityElement(children: .combine)
    }

    private var drawing: some View {
        Canvas { ctx, size in
            let layout = model.stage.layout, k = min(size.width / layout.size.width, (size.height - 14) / layout.size.height), top = (size.height - layout.size.height * k) / 2
            for r in layout.rects.values {
                let f = CGRect(x: r.minX * k, y: top + r.minY * k, width: r.width * k, height: r.height * k).insetBy(dx: 1, dy: 1)
                ctx.fill(Path(roundedRect: f, cornerRadius: 2), with: .color(accent.fill.opacity(0.18)))
                ctx.stroke(Path(roundedRect: f, cornerRadius: 2), with: .foreground, lineWidth: 1.6)
                if art == .photo {
                    for c in [CGPoint(x: f.minX + 3, y: f.minY + 3), CGPoint(x: f.maxX - 8, y: f.minY + 3), CGPoint(x: f.minX + 3, y: f.maxY - 8), CGPoint(x: f.maxX - 8, y: f.maxY - 8)] {
                        ctx.fill(Path(CGRect(origin: c, size: CGSize(width: 5, height: 5))), with: .foreground)
                    }
                }
            }
            if art == .line {
                var p = Path(); p.move(to: CGPoint(x: 0, y: size.height / 2)); p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                ctx.stroke(p, with: .color(accent.fill), lineWidth: 2)
            }
        }
        .accessibilityHidden(true)
    }
}
