import SwiftUI
import WidewallCore

/// The buttons of the design: 28 high, flat, gray, or ink for the one main action of a screen.
struct FlatButton: ButtonStyle {
    var primary = false
    var picked = false
    var height: CGFloat = 28
    var padding: CGFloat = 12

    func makeBody(configuration: Configuration) -> some View { Face(style: self, configuration: configuration) }

    private struct Face: View {
        var style: FlatButton
        var configuration: Configuration
        @State private var hovered = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            let ink = style.primary || style.picked
            configuration.label
                .font(.system(size: 13, weight: .medium)).lineLimit(1)
                .padding(.horizontal, style.padding).frame(minHeight: style.height)
                .foregroundStyle(ink ? Theme.onInk : Theme.ink)
                .background(ink ? Theme.ink : hovered ? Theme.fill2 : Theme.fill, in: .rect(cornerRadius: 7))
                .opacity(enabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .contentShape(.rect(cornerRadius: 7))
                .onHover { hovered = $0 }
                .animation(Motion.fade, value: hovered)
                .animation(Motion.fade, value: configuration.isPressed)
        }
    }
}

/// A row in a list or menu: 30 high, picked = gray (or ink in the menu bar).
struct RowButton: ButtonStyle {
    var picked = false
    var height: CGFloat = 30
    var hoverInk = false

    func makeBody(configuration: Configuration) -> some View { Face(style: self, configuration: configuration) }

    private struct Face: View {
        var style: RowButton
        var configuration: Configuration
        @State private var hovered = false

        var body: some View {
            let ink = style.hoverInk && hovered
            configuration.label
                .font(.system(size: 13, weight: style.picked ? .semibold : .regular))
                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: style.height, alignment: .leading)
                .foregroundStyle(ink ? Theme.onInk : Theme.ink)
                .background(ink ? Theme.ink : style.picked ? Theme.fill2 : hovered ? Theme.fill : .clear, in: .rect(cornerRadius: 7))
                .contentShape(.rect)
                .onHover { hovered = $0 }
        }
    }
}

/// Pick one of a few: gray track, the picked one raised.
struct Segmented<Value: Hashable, Label: View>: View {
    var title: String
    @Binding var selection: Value
    var options: [Value]
    /// Lies on the stage instead of on a panel.
    var floating = false
    var fills = false
    @ViewBuilder var label: (Value) -> Label
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { o in
                Button { withAnimation(Motion.move(reduce: reduce)) { selection = o } } label: {
                    label(o).font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
                        .padding(.horizontal, fills ? 4 : 11).frame(maxWidth: fills ? .infinity : nil).frame(height: 26)
                        .foregroundStyle(selection == o ? Theme.ink : Theme.ink2)
                        .contentShape(.rect)
                        .background {
                            if selection == o {
                                RoundedRectangle(cornerRadius: 7).fill(floating ? Theme.raise : Theme.raiseOnFill).shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "picked", in: space)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == o ? .isSelected : [])
            }
        }
        .padding(2)
        .background(floating ? Theme.panel : Theme.fill, in: .rect(cornerRadius: 9))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// The switch of the design: ink when on.
struct InkSwitch: ToggleStyle {
    /// Without its label: when a heading next to it says it already.
    var bare = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        Button { withAnimation(Motion.move(reduce: reduce)) { configuration.isOn.toggle() } } label: {
            HStack {
                if !bare { configuration.label.font(Theme.body); Spacer(minLength: 12) }
                Capsule().fill(configuration.isOn ? Theme.ink : Theme.fill2).frame(width: 36, height: 22)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Theme.onInk : .white).shadow(color: .black.opacity(0.25), radius: 1, y: 1).padding(2)
                    }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// Zoom: a 4 point track with a narrow thumb.
struct ThinSlider: View {
    var title: String
    @Binding var value: CGFloat
    var range: ClosedRange<CGFloat>
    var onEditing: (Bool) -> Void = { _ in }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - 10, x = (value - range.lowerBound) / (range.upperBound - range.lowerBound) * w
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.fill2).frame(height: 4)
                Capsule().fill(Theme.knob).overlay(Capsule().strokeBorder(Theme.line)).shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    .frame(width: 10, height: 20).offset(x: min(w, max(0, x)))
            }
            .frame(maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                onEditing(true)
                value = min(range.upperBound, max(range.lowerBound, range.lowerBound + (g.location.x - 5) / w * (range.upperBound - range.lowerBound)))
            }.onEnded { _ in onEditing(false) })
        }
        .frame(height: 20)
        .accessibilityRepresentation { Slider(value: $value, in: range) { Text(title) } }
    }
}

/// A number with a unit behind it. Applies on Return or when it loses focus.
struct NumberBox: View {
    var title: String
    var value: Double
    var unit = "mm"
    var set: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField(title, text: $text).textFieldStyle(.plain).labelsHidden().multilineTextAlignment(.trailing).monospacedDigit()
                .focused($focused).font(Theme.body)
                .padding(.horizontal, 10).frame(width: 64, height: 28).background(Theme.fill, in: .rect(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.ink, lineWidth: focused ? 2 : 0) }
                .onSubmit(commit).onChange(of: focused) { if !focused { commit() } }
                .onChange(of: value, initial: true) { text = Self.string(value) }
            Text(unit).font(Theme.body)
        }
    }

    nonisolated static func string(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }

    private func commit() {
        if let v = Double(text.replacingOccurrences(of: ",", with: ".")), v != value { set(v) }
        text = Self.string(value)
    }
}

/// A picture tile. Grows a little inside its frame under the pointer; picked = accent ring.
struct PictureTile<Badge: View>: View {
    var path: String?
    var key: WallpaperKey?
    var remote: URL?
    var width: CGFloat
    var height: CGFloat
    var picked = false
    var dimmed = false
    var label: String
    @ViewBuilder var badge: Badge
    @State private var hovered = false
    @Environment(\.accent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        ZStack {
            if let remote {
                AsyncImage(url: remote, transaction: Transaction(animation: Motion.fade)) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else { Theme.fill }
                }
            } else {
                TileImage(path: path, key: key)
            }
        }
        .frame(width: width, height: height)
        .scaleEffect(hovered && !reduce ? 1.09 : 1)
        .saturation(dimmed ? 0.2 : 1).opacity(dimmed ? 0.6 : 1)
        .clipShape(.rect(cornerRadius: 6))
        .overlay { badge }
        .padding(4)
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(accent.fill, lineWidth: picked ? 3 : 0) }
        .padding(-4)
        .offset(y: hovered && !reduce ? -3 : 0)
        .animation(Motion.move(reduce: reduce), value: hovered)
        .animation(Motion.move(reduce: reduce), value: picked)
        .contentShape(.rect)
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine).accessibilityLabel(label)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }

    /// Width of a tile at this height, for the picture's own shape: never narrower than 4:3 or wider than 3.4:1.
    static func width(_ px: CGSize?, height: CGFloat, widest: CGFloat = 3.4) -> CGFloat {
        let r = px.map { $0.width / max($0.height, 1) } ?? 16 / 9
        return (height * min(widest, max(4 / 3, r))).rounded()
    }
}

/// A thumbnail from the ThumbStore.
struct TileImage: View {
    @Environment(AppModel.self) private var model
    var path: String?
    var key: WallpaperKey?
    @State private var image: CGImage?

    var body: some View {
        // The picture hangs in an overlay: its own shape never pushes the tile out of its frame.
        Theme.fill2.overlay {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFill().transition(.opacity) }
        }
        .clipped()
        .task(id: path) {
            guard let path else { return }
            let img = await model.thumbs.thumbnail(path: path, key: key)
            if !Task.isCancelled { withAnimation(Motion.fade) { image = img } }
        }
    }
}

/// The heart in the corner of a tile.
struct Heart: View {
    var on: Bool
    var action: () -> Void
    @State private var beat = 0

    var body: some View {
        Button { beat += 1; action() } label: {
            Image(systemName: on ? "heart.fill" : "heart").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: beat)
                .frame(width: 28, height: 28).background(Color(red: 14 / 255, green: 15 / 255, blue: 18 / 255).opacity(0.62), in: .circle)
        }
        .buttonStyle(.plain)
        .help(on ? "Remove from Favorites" : "Add to Favorites")
        .accessibilityLabel(on ? "Remove from Favorites" : "Add to Favorites")
    }
}

/// Sharp, soft or blurry: a full, half or nearly empty dot with the word, never the color alone.
struct SharpDot: View {
    var level: Sharpness
    var size: CGFloat = 12
    var body: some View {
        Circle().strokeBorder(lineWidth: 1.4)
            .overlay {
                switch level {
                case .sharp: Circle()
                case .soft: Circle().trim(from: 0.25, to: 0.75).rotation(.degrees(180))
                case .blurry: Circle().frame(width: size / 4, height: size / 4)
                }
            }
            .frame(width: size, height: size).foregroundStyle(Theme.level(level))
            .accessibilityHidden(true)
    }
}

extension Sharpness {
    var word: String { switch self { case .sharp: "Sharp"; case .soft: "Soft"; case .blurry: "Blurry" } }
}

/// Wraps tiles of different widths onto lines, like words.
struct Flow: Layout {
    var spacing: CGFloat = 12
    var line: CGFloat = 14

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? r.size.width, height: r.size.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, p) in zip(subviews, arrange(bounds.width, subviews).points) {
            s.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0, widest: CGFloat = 0, points: [CGPoint] = []
        for s in subviews {
            let d = s.sizeThatFits(.unspecified)
            if x > 0, x + d.width > width { x = 0; y += high + line; high = 0 }
            points.append(CGPoint(x: x, y: y))
            x += d.width + spacing; high = max(high, d.height); widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + high))
    }
}
