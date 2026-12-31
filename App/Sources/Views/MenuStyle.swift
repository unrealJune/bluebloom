// The pieces the menu panel is made of, after the macOS Sound menu: grey headings, rows with a check mark column, round
// icons that fill with the accent color when chosen, and a band a little darker than the panel for what belongs to the
// headphones above it. No cards or borders: the panel's own Liquid Glass is the only surface.
import SwiftUI

enum MenuMetrics {
    static let width: CGFloat = 308
    // Text and icons start here; highlights reach out to rowInset
    static let gutter: CGFloat = 14
    static let rowInset: CGFloat = 5
    // Check marks sit under the round icons, symbols under the headphones' name
    static let checkColumn: CGFloat = 26
    static let iconColumn: CGFloat = 20
    static let iconStart: CGFloat = 47
    static let labelStart: CGFloat = 74
}

struct MenuHeading<Trailing: View>: View {
    let title: Text
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 6) {
            title.font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            trailing
        }
        .frame(height: 23)
        .padding(.horizontal, MenuMetrics.gutter)
    }
}

extension MenuHeading where Trailing == EmptyView {
    init(_ title: Text) {
        self.title = title
        self.trailing = EmptyView()
    }
}

struct MenuDivider: View {
    // Between sections the line runs almost to the edges
    var inset: CGFloat = MenuMetrics.rowInset

    var body: some View {
        Divider().padding(.horizontal, inset).padding(.vertical, 5)
    }
}

// A row that highlights under the pointer, as menu items do
struct MenuRowStyle: ButtonStyle {
    var height: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, height: height) }

    private struct Row: View {
        let configuration: Configuration
        let height: CGFloat
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .padding(.horizontal, MenuMetrics.gutter - MenuMetrics.rowInset)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(!isEnabled ? 0 : configuration.isPressed ? 0.14 : hovering ? 0.08 : 0))
                }
                .contentShape(Rectangle())
                .padding(.horizontal, MenuMetrics.rowInset)
                .onHover { hovering = $0 }
        }
    }
}

// "✓ icon  Label": one of several, with what is known about it
struct MenuCheckRow: View {
    enum Mark { case none, checked, unconfirmed, busy }

    let label: String
    var icon: String = ""
    // Draws a symbol's waves faint, as the Sound menu does for "Off"
    var iconDimmed = false
    let mark: Mark
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Group {
                    switch mark {
                    case .none: Color.clear
                    case .busy: ProgressView().controlSize(.mini)
                    case .checked: Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
                    case .unconfirmed: Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                    }
                }
                .frame(width: MenuMetrics.checkColumn, height: 14)
                if PluginText.symbolExists(icon) {
                    Image(systemName: icon, variableValue: iconDimmed ? 0 : 1).font(.system(size: 13)).foregroundStyle(.secondary)
                        .frame(width: MenuMetrics.iconColumn)
                        .accessibilityHidden(true)
                }
                Text(verbatim: label).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
            }
        }
        .buttonStyle(MenuRowStyle())
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(mark == .none ? [] : .isSelected)
    }
}

// A line of text that does something: "Sound Settings…"
struct MenuTextRow: View {
    let title: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) { title.font(.system(size: 13)).lineLimit(1).truncationMode(.middle) }
            .buttonStyle(MenuRowStyle())
    }
}

// Opens and closes what is under it
struct MenuDisclosureRow<Trailing: View>: View {
    let title: Text
    // As a heading; otherwise like the rows around it
    var prominent = true
    @Binding var expanded: Bool
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing: 6) {
                if prominent {
                    title.font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                } else {
                    title.font(.system(size: 13))
                }
                Spacer(minLength: 4)
                trailing
                MenuChevron(expanded: expanded)
            }
        }
        .buttonStyle(MenuRowStyle())
        .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
    }
}

struct MenuChevron: View {
    let expanded: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(expanded ? 90 : 0))
    }
}

// A slider as wide as the row, the chosen option's symbol on its thumb, a symbol at either end
struct MenuPillSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let symbol: String
    let known: Bool
    let onCommit: (Double) -> Void
    @Environment(\.colorScheme) private var scheme

    static let height: CGFloat = 24
    private static let thumb: CGFloat = 40

    var body: some View {
        GeometryReader { geometry in
            let travel = max(geometry.size.width - Self.thumb, 1)
            let span = max(range.upperBound - range.lowerBound, .ulpOfOne)
            let position = CGFloat((min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                HStack {
                    Image(systemName: "circle")
                    Spacer()
                    Image(systemName: "circle.dotted")
                }
                .font(.system(size: 11)).padding(.horizontal, 15).accessibilityHidden(true)
                Capsule().fill(scheme == .dark ? Color(white: 0.85) : .white)
                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
                    .overlay(Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(.black))
                    .frame(width: Self.thumb)
                    .opacity(known ? 1 : 0.5)
                    .offset(x: position * travel)
            }
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value = at($0.location.x, travel: travel, span: span) }
                .onEnded { onCommit(at($0.location.x, travel: travel, span: span)) })
        }
        .frame(height: Self.height)
    }

    private func at(_ x: CGFloat, travel: CGFloat, span: Double) -> Double {
        let raw = Double(min(max((x - Self.thumb / 2) / travel, 0), 1)) * span
        let step = step > 0 ? step : 1
        return min(range.lowerBound + (raw / step).rounded() * step, range.upperBound)
    }
}

// Round icon of an output, filled with the accent color when sound goes there
struct MenuOutputIcon: View {
    let symbol: String
    let chosen: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(chosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(width: 26, height: 26)
            .background(Circle().fill(chosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.1))))
            .accessibilityHidden(true)
    }
}

// As tall as its content, up to a limit; a scroll view in it scrolls from there on
struct CappedHeight: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) else { return .zero }
        return CGSize(width: size.width, height: min(size.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

extension View {
    // The system's glass button where there is one
    @ViewBuilder
    func glassButton() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }
}
