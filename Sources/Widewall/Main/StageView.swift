import SwiftUI
import WidewallCore

/// Your own desk, to scale: the displays the way they stand, the wallpaper on them, their light on the wall and their reflection in the desk.
struct StageView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accent) private var accent
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("showSharpness") private var showSharpness = true
    /// Room above the highest display, for its label and the bar.
    var room: CGFloat = 98
    /// The pills that set the gap between displays.
    var gaps = true
    /// The hour in the sky, in Rotations.
    var hour: Int?

    /// Where the light falls on the glass, in percent.
    @State private var shine: CGFloat = 38
    @State private var on = false
    @State private var last = CGSize.zero
    @State private var grabbed: String?
    @State private var stuck = false
    @State private var pinch: CGFloat = 1
    @State private var pulse = false
    @State private var wheel: Any?
    @State private var frame = CGRect.zero

    private var stage: Stage { model.stage }

    var body: some View {
        GeometryReader { geo in
            let layout = stage.layout, frames = stage.frames, fit = StageGeometry(size: geo.size, layout: layout, room: room)
            let g = stage.held.map { h in h.geometry.moved(from: h.setup.box, to: stage.trial?.box ?? h.setup.box) } ?? fit
            ZStack(alignment: .topLeading) {
                Theme.wall
                if let hour { Sky(hour: hour, size: geo.size) }
                ForEach(layout.screens, id: \.id) { s in
                    if let mm = layout.rects[s.id] { glow(g.rect(mm), frames[s.id], mm, g.scale) }
                }
                desk(layout, g, frames, geo.size)
                ForEach(Array(stands(layout).enumerated()), id: \.offset) { _, part in stand(part, g) }
                if stage.dragging { ghosts(frames, g).clipped() }
                ForEach(Array(layout.screens.enumerated()), id: \.element.id) { i, s in
                    if let mm = layout.rects[s.id] { display(s, mm, g, frames[s.id], layout).modifier(SwitchOn(on: on, order: i)) }
                }
                ForEach(layout.screens, id: \.id) { s in
                    if let mm = layout.rects[s.id], !stage.editing { label(s, g.rect(mm), g.scale) }
                }
                if gaps, let setup = stage.trial ?? model.setup {
                    ForEach(setup.seams) { GapPill(seam: $0, setup: setup, layout: layout, g: g) }
                }
            }
            .animation(stage.dragging || stage.held != nil || reduce ? nil : Motion.mode, value: g)
            .animation(stage.dragging || reduce ? nil : Motion.mode, value: frames)
            .contentShape(.rect)
            .gesture(move(layout, g))
            .simultaneousGesture(MagnifyGesture().onChanged { v in
                stage.zoom(to: stage.zoom * v.magnification / pinch, on: nearest(v.startLocation, layout, g)); pinch = v.magnification
            }.onEnded { _ in pinch = 1; stage.keepEdits() })
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): shine = 10 + 75 * p.x / max(geo.size.width, 1)
                case .ended: withAnimation(Motion.move(reduce: reduce)) { shine = 38 }
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onAppear { installWheel(); if reduce { on = true } else { DispatchQueue.main.async { on = true } } }
            .onDisappear { if let wheel { NSEvent.removeMonitor(wheel) }; wheel = nil }
            .onChange(of: stage.sets) {
                guard !reduce else { return }
                withAnimation(.easeOut(duration: 0.35)) { pulse = true } completion: { withAnimation(.easeInOut(duration: 0.85)) { pulse = false } }
            }
        }
        .clipped()
        .focusable().focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], action: nudge)
        .onKeyPress(characters: CharacterSet(charactersIn: "+=-")) { k in
            if stage.editing { return .ignored }
            stage.zoom(to: stage.zoom + (k.characters == "-" ? -0.05 : 0.05), on: stage.selected, keep: true); return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your desk with \(stage.shown?.name ?? "no wallpaper")")
    }

    // MARK: - Parts

    private func glow(_ r: CGRect, _ f: PictureFrame?, _ mm: CGRect, _ k: CGFloat) -> some View {
        Crop(images: stage.small, frame: f, mm: mm, k: k)
            .scaleEffect(x: 1.18, y: 1.28)
            .frame(width: r.width * 1.18, height: r.height * 1.28)
            .clipShape(.rect(cornerRadius: 30))
            .saturation(1.9).blur(radius: 44)
            .opacity(on ? (pulse ? 1 : scheme == .dark ? 0.9 : 0.74) : 0)
            .offset(x: r.minX - r.width * 0.09, y: r.minY - r.height * 0.13)
            .animation(reduce ? nil : .easeOut(duration: 0.9), value: on)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func desk(_ layout: CanvasLayout, _ g: StageGeometry, _ frames: [String: PictureFrame], _ size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Theme.desk
            ForEach(layout.screens, id: \.id) { s in
                if let mm = layout.rects[s.id] {
                    let r = g.rect(mm)
                    Crop(images: stage.small, frame: frames[s.id], mm: mm, k: g.scale)
                        .scaleEffect(y: -1).saturation(1.5).blur(radius: 9).opacity(on ? 0.6 : 0)
                        .offset(x: r.minX)
                }
            }
            LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 3)
        }
        .frame(width: size.width, height: StageGeometry.band, alignment: .topLeading)
        .clipped()
        .offset(y: g.deskY)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    @ViewBuilder
    private func stand(_ part: StandPart, _ g: StageGeometry) -> some View {
        let r = g.rect(part.rect)
        Group {
            switch part.kind {
            case .neck: Rectangle().fill(Theme.tube).overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom).frame(height: min(18, r.height)) }
            case .foot: RoundedRectangle(cornerRadius: 3).fill(Theme.metal).shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            case .base: UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 7, bottomTrailingRadius: 7, topTrailingRadius: 2).fill(Theme.metal).shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            }
        }
        .frame(width: r.width, height: max(2, r.height)).offset(x: r.minX, y: part.kind == .foot ? min(r.minY, g.deskY - max(2, r.height)) : r.minY)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func display(_ s: ScreenSpec, _ mm: CGRect, _ g: StageGeometry, _ f: PictureFrame?, _ layout: CanvasLayout) -> some View {
        let r = g.rect(mm), b = max(2, (s.isBuiltin ? 5 : 8) * g.scale)
        // The picked display: what position, zoom and another wallpaper are about.
        let picked = stage.editing ? stage.selected == s.id : gaps && stage.shown != nil && stage.shown?.mode != .spread && stage.active?.id == s.id
        let outer: CGFloat = s.isBuiltin ? 9 : 5, inner: CGFloat = s.isBuiltin ? 5 : 1
        return ZStack {
            if stage.editing {
                Crop(images: stage.small, frame: f, mm: mm, k: g.scale).saturation(1.5).brightness(-0.12).blur(radius: 26, opaque: true).scaleEffect(1.2)
                size(s, mm, r.width)
            } else {
                Crop(images: stage.images, frame: f, mm: mm, k: g.scale)
            }
        }
            .frame(width: r.width, height: r.height).clipped()
            .background(Color(white: 0.07))
            .overlay { Glass(at: shine) }
            .overlay { Streak(run: stage.sets, rect: mm, desk: layout.size, k: g.scale) }
            .overlay { RoundedRectangle(cornerRadius: inner).strokeBorder(.white.opacity(0.07)) }
            .clipShape(.rect(cornerRadius: inner))
            .padding(b)
            .background {
                RoundedRectangle(cornerRadius: outer).fill(Theme.bezel)
                    .overlay { RoundedRectangle(cornerRadius: outer).strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom)) }
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
                    .shadow(color: .black.opacity(0.42), radius: 20, y: 24)
            }
            .overlay {
                RoundedRectangle(cornerRadius: outer + 4).strokeBorder(accent.fill, lineWidth: 3).padding(-6).opacity(picked ? 1 : 0)
                RoundedRectangle(cornerRadius: outer + 2).strokeBorder(Theme.panel, lineWidth: 3).padding(-3).opacity(picked ? 1 : 0)
            }
            .offset(x: r.minX - b, y: r.minY - b)
            .onTapGesture { withAnimation(Motion.fade) { stage.selected = stage.editing && picked ? nil : s.id } }
            .gesture(arrange(s, g), isEnabled: stage.editing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(s.name).accessibilityValue(stage.report.first { $0.screenID == s.id }?.level.word ?? "")
            .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { stage.selected = s.id }
    }

    /// In the setup editor every display says how large it really is.
    private func size(_ s: ScreenSpec, _ mm: CGRect, _ width: CGFloat) -> some View {
        VStack(spacing: 2) {
            if width > 110 { Text(s.name).font(.system(size: 14, weight: .semibold)) }
            Text(inches(mm.size)).font(Theme.display(min(58, width * 0.17))).tracking(-1)
            if width > 110 { Text(verbatim: "\(Int(mm.width.rounded())) × \(Int(mm.height.rounded())) mm").monospacedDigit() }
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.45), radius: 4, y: 1).lineLimit(1)
    }

    private func label(_ s: ScreenSpec, _ r: CGRect, _ k: CGFloat) -> some View {
        HStack(spacing: 5) {
            Text(s.name).fontWeight(.semibold).foregroundStyle(Theme.ink).padding(.trailing, showSharpness ? 3 : 0)
            if showSharpness, let l = stage.report.first(where: { $0.screenID == s.id })?.level {
                SharpDot(level: l)
                Text(l.word).foregroundStyle(Theme.level(l))
            }
        }
        .font(Theme.small).lineLimit(1).fixedSize()
        .padding(.horizontal, 8).frame(height: 22)
        .background(Theme.panel, in: .rect(cornerRadius: 6))
        .offset(x: r.minX - max(2, (s.isBuiltin ? 5 : 8) * k), y: r.minY - max(2, 8 * k) - 29)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// The whole picture, half see-through, while you drag it.
    private func ghosts(_ frames: [String: PictureFrame], _ g: StageGeometry) -> some View {
        let all = stage.shown?.mode == .spread ? Array(frames.values.prefix(1)) : grabbed.flatMap { frames[$0] }.map { [$0] } ?? []
        return ForEach(all, id: \.path) { f in
            if let img = stage.images[f.path] {
                let r = g.rect(f.rect)
                Image(decorative: img, scale: 1).resizable().frame(width: r.width, height: r.height).opacity(0.5).offset(x: r.minX, y: r.minY)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Moving the picture

    private func nearest(_ p: CGPoint, _ layout: CanvasLayout, _ g: StageGeometry) -> String? {
        layout.rects.min { a, b in distance(g.rect(a.value), p) < distance(g.rect(b.value), p) }?.key
    }

    private func distance(_ r: CGRect, _ p: CGPoint) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }

    /// In the setup editor you drag the displays themselves. They click into line with each other; with Option they do not.
    private func arrange(_ s: ScreenSpec, _ g: StageGeometry) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { v in
                guard let now = stage.trial else { return }
                let h = stage.held ?? (now, g)
                stage.held = h; stage.selected = s.id
                guard let from = h.setup.frames[s.id] else { return }
                let to = CGPoint(x: from.minX + v.translation.width / g.scale, y: from.minY - v.translation.height / g.scale)
                let next = h.setup.moved(s.id, to: to, snap: NSEvent.modifierFlags.contains(.option) ? 0 : 9 / g.scale)
                // A tick in the trackpad when it clicks into line.
                if let f = next.frames[s.id], let old = now.frames[s.id], f != old, abs(f.minX - to.x) + abs(f.minY - to.y) > 0.01, abs(old.minY - f.minY) + abs(old.minX - f.minX) > 1 {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
                stage.trial = next
            }
            .onEnded { _ in withAnimation(Motion.move(reduce: reduce)) { stage.release() } }
    }

    private func move(_ layout: CanvasLayout, _ g: StageGeometry) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                if stage.editing { return }
                if !stage.dragging {
                    grabbed = nearest(v.startLocation, layout, g); last = .zero
                    if stage.shown?.mode != .spread { stage.selected = grabbed }
                    stage.dragging = true
                }
                let free = stage.drag(grabbed, by: CGSize(width: (v.translation.width - last.width) / g.scale, height: (v.translation.height - last.height) / g.scale))
                last = v.translation
                // One tick in the trackpad when the picture runs into its edge.
                if !free, !stuck { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                stuck = !free
            }
            .onEnded { _ in withAnimation(Motion.fade) { stage.dragging = false }; stuck = false; stage.keepEdits() }
    }

    private func nudge(_ k: KeyPress) -> KeyPress.Result {
        if stage.editing {
            guard let id = stage.selected, let f = stage.trial?.frames[id] else { return .ignored }
            let step: CGFloat = k.modifiers.contains(.shift) ? 1 : 10
            let by: CGPoint = switch k.key { case .leftArrow: CGPoint(x: -step, y: 0); case .rightArrow: CGPoint(x: step, y: 0); case .upArrow: CGPoint(x: 0, y: step); default: CGPoint(x: 0, y: -step) }
            stage.change { $0 = $0.moved(id, to: CGPoint(x: f.minX + by.x, y: f.minY + by.y), snap: 0) }
            return .handled
        }
        let d: CGSize = switch k.key { case .leftArrow: CGSize(width: -5, height: 0); case .rightArrow: CGSize(width: 5, height: 0); case .upArrow: CGSize(width: 0, height: -5); default: CGSize(width: 0, height: 5) }
        _ = stage.drag(stage.active?.id, by: d)
        stage.keepEdits()
        return .handled
    }

    /// Command-scroll over the desk zooms. SwiftUI has no gesture for the wheel.
    private func installWheel() {
        guard wheel == nil else { return }
        wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            guard e.modifierFlags.contains(.command), let view = e.window?.contentView else { return e }
            let p = view.convert(e.locationInWindow, from: nil), at = CGPoint(x: p.x, y: view.isFlipped ? p.y : view.bounds.height - p.y)
            guard frame.contains(at), !stage.editing else { return e }
            stage.zoom(to: stage.zoom * exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.005 : 0.05)), on: stage.selected)
            if !e.hasPreciseScrollingDeltas || e.phase == .ended || e.momentumPhase == .ended { stage.keepEdits() }
            return nil
        }
    }
}

/// The part of a picture that belongs on one display. A new picture fades in over the old one; the same picture moves.
struct Crop: View {
    var images: [String: CGImage]
    var frame: PictureFrame?
    var mm: CGRect
    var k: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let f = frame, let img = images[f.path] {
                Image(decorative: img, scale: 1).resizable().interpolation(.high)
                    .frame(width: f.rect.width * k, height: f.rect.height * k)
                    .offset(x: (f.rect.minX - mm.minX) * k, y: (f.rect.minY - mm.minY) * k)
                    .id(f.path).transition(.opacity)
            }
        }
        .frame(width: mm.width * k, height: mm.height * k, alignment: .topLeading)
        .clipped()
        .animation(.easeInOut(duration: 0.35), value: frame?.path)
    }
}

/// Displays switch on one after another when the window opens.
private struct SwitchOn: ViewModifier {
    var on: Bool
    var order: Int
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content.brightness(on || reduce ? 0 : 0.7).opacity(on ? 1 : 0)
            .animation(reduce ? Motion.fade : .timingCurve(0.22, 0.9, 0.24, 1, duration: 0.9).delay(0.14 * Double(order)), value: on)
    }
}

/// Light on the glass; it follows the pointer.
private struct Glass: View, Animatable {
    var at: CGFloat
    nonisolated var animatableData: CGFloat { get { at } set { at = newValue } }

    var body: some View {
        GeometryReader { geo in
            let dx = 0.927, dy = 0.375, half = (geo.size.width * dx + geo.size.height * dy) / 2, w = max(geo.size.width, 1), h = max(geo.size.height, 1)
            LinearGradient(stops: [.init(color: .white.opacity(0), location: (at - 26) / 100), .init(color: .white.opacity(0.15), location: at / 100),
                                   .init(color: .white.opacity(0.03), location: (at + 0.4) / 100), .init(color: .white.opacity(0), location: (at + 30) / 100)],
                           startPoint: UnitPoint(x: 0.5 - dx * half / w, y: 0.5 - dy * half / h), endPoint: UnitPoint(x: 0.5 + dx * half / w, y: 0.5 + dy * half / h))
        }
        .allowsHitTesting(false)
    }
}

/// The same streak as on the real desk, at the same moment.
private struct Streak: View {
    var run: Int
    var rect: CGRect
    var desk: CGSize
    var k: CGFloat
    @State private var at = Sweep.to
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        LinearGradient(stops: Sweep.light.map { .init(color: .white.opacity($0.alpha), location: 0.5 + $0.at / 4) }, startPoint: .leading, endPoint: .trailing)
            .frame(width: 400, height: 100)
            .scaleEffect(x: 4 * desk.width * k / 400, y: 2 * (desk.width + desk.height) * k / 100)
            .rotationEffect(.degrees(12))
            .position(x: (at * desk.width - rect.minX) * k, y: (desk.height / 2 - rect.minY) * k)
            .allowsHitTesting(false)
            .onChange(of: run) {
                guard !reduce else { return }
                at = Sweep.from
                let t = Sweep.timing
                withAnimation(.timingCurve(Double(t.0), Double(t.1), Double(t.2), Double(t.3), duration: Sweep.duration)) { at = Sweep.to }
            }
    }
}

/// The sun by day, the moon by night, on the wall behind the desk.
private struct Sky: View {
    var hour: Int
    var size: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        let day = Appearance.isLight(at: hour) && (6..<20).contains(hour)
        let q = min(1, max(0, day ? (Double(hour) - 5.5) / 14 : (Double((hour + 24 - 19) % 24)) / 11)), high = sin(.pi * q)
        let low = day && high < 0.45
        let color = !day ? Color(red: 0.87, green: 0.9, blue: 1) : low ? Color(red: 1, green: 0.6, blue: 0.48) : .white
        ZStack {
            RadialGradient(colors: [color.opacity(day ? 0.75 : 0.22), color.opacity(0)], center: .center, startRadius: 0, endRadius: 620).frame(width: 1240, height: 1240)
            if day { Circle().fill(color).frame(width: 100, height: 100) } else { Image(systemName: "moon.fill").font(.system(size: 88)).foregroundStyle(color) }
        }
        .position(x: 40 + (size.width - 80) * min(0.96, max(0.04, q)), y: size.height * 0.6 + (66 - size.height * 0.6) * high.squareRoot())
        .animation(reduce ? nil : Motion.curve(0.7), value: hour)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// "31.5″", from the size in mm.
func inches(_ mm: CGSize) -> String { NumberBox.string(hypot(mm.width, mm.height) / 25.4) + "″" }

/// How far two displays stand apart. Drag it, or use the arrow keys.
private struct GapPill: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accent) private var accent
    var seam: Seam
    var setup: Setup
    var layout: CanvasLayout
    var g: StageGeometry
    @State private var dragging = false
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        if let a = layout.rects[seam.a].map(g.rect), let b = layout.rects[seam.b].map(g.rect) {
            let hot = hovered || focused || dragging, y = seam.stacked ? (a.minY + b.maxY) / 2 : g.deskY + StageGeometry.band / 2
            let x = seam.stacked ? (max(a.minX, b.minX) + min(a.maxX, b.maxX)) / 2 : (a.maxX + b.minX) / 2
            ZStack(alignment: .topLeading) {
                if !seam.stacked {
                    ForEach([(a.maxX, a.maxY), (b.minX, b.maxY)], id: \.0) { px, from in
                        Rectangle().fill(hot ? accent.fill : Theme.ink.opacity(0.3)).frame(width: 1, height: max(0, y - 10 - from)).offset(x: px, y: from + 9 * g.scale)
                    }
                }
                HStack(spacing: 7) {
                    Image(systemName: seam.stacked ? "chevron.up.chevron.down" : "chevron.left.chevron.right").font(.system(size: 10, weight: .bold))
                    Text("\(Int(seam.gap.rounded())) mm").font(Theme.strong).monospacedDigit()
                }
                .foregroundStyle(hot ? accent.text : Theme.ink)
                .padding(.horizontal, 11).frame(height: 28).fixedSize()
                .background(hot ? accent.fill : Theme.panel, in: .capsule)
                .overlay { Capsule().strokeBorder(Theme.line) }
                .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
                .contentShape(.capsule)
                .onHover { hovered = $0 }
                .pointerStyle(.frameResize(position: seam.stacked ? .bottom : .trailing))
                .focusable().focused($focused).focusEffectDisabled()
                .onKeyPress(keys: [.leftArrow, .downArrow]) { _ in commit(seam.gap - 1); return .handled }
                .onKeyPress(keys: [.rightArrow, .upArrow]) { _ in commit(seam.gap + 1); return .handled }
                .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { v in
                    let h = model.stage.held ?? (setup, g)
                    model.stage.held = h; dragging = true
                    guard let from = h.setup.seams.first(where: { $0.id == seam.id }) else { return }
                    var s = h.setup
                    s.setGap(from, to: (from.gap + (seam.stacked ? -v.translation.height : v.translation.width) / g.scale).rounded())
                    model.stage.trial = s
                }.onEnded { _ in dragging = false; withAnimation(Motion.move) { model.stage.release() } })
                .animation(Motion.fade, value: hot)
                .accessibilityElement().accessibilityLabel("Gap between \(ScreenSpec.screenName(ofID: seam.a)) and \(ScreenSpec.screenName(ofID: seam.b))")
                .accessibilityValue("\(Int(seam.gap.rounded())) millimetres")
                .accessibilityAdjustableAction { commit(seam.gap + ($0 == .increment ? 1 : -1)) }
                .position(x: x, y: y)
            }
        }
    }

    private func commit(_ mm: CGFloat) { model.stage.change { $0.setGap(seam, to: mm) } }
}
