// One control of a plugin in the menu. Prominent ones look like the sections of the macOS Sound menu: a grey heading, then a
// row per option with a check mark; the others are one compact row each (a switch, a pop-up, a slider). What is only there
// under an option ("under") follows that option's row.
//
// What a control shows follows its state (HeadsetControls.h), never more than is known:
//   confirmed   check mark, or the switch in its position
//   unknown     no check mark ("—" for a number)
//   assumed     a dimmed check mark; clicking again resends
//   pending     a small spinner in place of the check mark
//   failed      back to what was known, with the reason below (gone after 12 s, or when the menu closes)
//   unavailable dimmed and disabled, with one line of guidance above (HeadsetPluginControlsCard)
import BlueBloomEngine
import SwiftUI

// What the rows of one card share
struct PluginControlsContext {
    let controls: [HeadsetControl]
    let states: [String: HeadsetControlState]
    let runningActions: Set<String>
    let actionResults: [String: PluginActionResult]
    let actions: PluginControlsActions

    func state(_ control: HeadsetControl) -> HeadsetControlState { states[control.key] ?? .unknown() }

    // The target while writing, otherwise what is known (nothing while unknown)
    func selected(_ control: HeadsetControl) -> String? {
        let state = state(control)
        if state.pending == .writing { return state.pendingTarget as? String }
        return state.known == .unknown ? nil : state.value as? String
    }

    func mark(_ control: HeadsetControl, option: String) -> MenuCheckRow.Mark {
        guard selected(control) == option else { return .none }
        let state = state(control)
        if state.pending == .writing { return .busy }
        return state.known == .confirmed ? .checked : .unconfirmed
    }

    // Shown under this option of the control, now that it is chosen
    func children(of control: HeadsetControl, option: String) -> [HeadsetControl] {
        guard selected(control) == option else { return [] }
        return controls.filter { $0.underControl == control.identifier && $0.underValue == option && Self.plugin($0) == Self.plugin(control) }
    }

    static func plugin(_ control: HeadsetControl) -> Substring { control.key.prefix { $0 != "/" } }
}

struct PluginControlRow: View {
    let control: HeadsetControl
    let context: PluginControlsContext
    // A section of its own; otherwise one compact row
    var section = false

    private var state: HeadsetControlState { context.state(control) }
    private var actions: PluginControlsActions { context.actions }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch control.kind {
            case .choice where section:
                MenuHeading(Text(verbatim: control.name))
                ForEach(control.options, id: \.value) { option in
                    MenuCheckRow(label: option.label, icon: option.icon, mark: context.mark(control, option: option.value)) {
                        actions.setValue(option.value, control)
                    }
                    .help(tooltip)
                    PluginNestedControls(controls: context.children(of: control, option: option.value), context: context)
                }
            case .toggle where section:
                MenuHeading(Text(verbatim: control.name))
                ForEach(control.options, id: \.value) { option in
                    MenuCheckRow(label: PluginToggleControl.label(option), icon: option.icon.isEmpty ? control.icon : option.icon,
                                 iconDimmed: option.value == "off",
                                 mark: context.mark(control, option: option.value)) {
                        actions.setValue(option.value, control)
                    }
                    .help(tooltip)
                    PluginNestedControls(controls: context.children(of: control, option: option.value), context: context)
                }
            case .choice:
                compact {
                    PluginChoiceMenu(control: control, selected: context.selected(control)) { actions.setValue($0, control) }
                }
                if let value = context.selected(control) {
                    PluginNestedControls(controls: context.children(of: control, option: value), context: context)
                }
            case .toggle:
                compact {
                    PluginToggleControl(control: control, state: state) { actions.setValue($0, control) }
                }
                if let value = context.selected(control) {
                    PluginNestedControls(controls: context.children(of: control, option: value), context: context)
                }
            case .slider, .stepper:
                PluginSliderControl(control: control, state: state) { actions.setValue($0, control) }
                    .padding(.horizontal, MenuMetrics.gutter)
                    .padding(.vertical, 3)
            case .action:
                PluginActionButton(control: control, isRunning: context.runningActions.contains(control.key),
                                   result: context.actionResults[control.key]) { actions.runAction(control) }
                    .padding(.horizontal, MenuMetrics.gutter)
            @unknown default:
                EmptyView()
            }
            if let failure {
                PluginInlineErrorHint(
                    reason: PluginText.reason(failure.kind),
                    id: failure.id,
                    retry: { retry() },
                    dismiss: { actions.clearError(control.key) }
                )
                .padding(.horizontal, MenuMetrics.gutter)
                .padding(.vertical, 3)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var tooltip: Text { Text(verbatim: PluginText.stateTooltip(state, control: control) ?? "") }

    private func compact<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            PluginControlLabel(control: control, state: state)
            Spacer(minLength: 8)
            content()
        }
        .frame(minHeight: 26)
        .padding(.horizontal, MenuMetrics.gutter)
    }

    // The failure shown under the control: a control's last error, or how an action's last run failed
    private var failure: (kind: HeadsetFailureKind, id: String)? {
        if let error = state.error {
            return (error.kind, "\(control.key)@\(error.at)")
        }
        // Not run (the headphones away, no link for it) is as much a failure to the user who pressed it
        if let result = context.actionResults[control.key], result.outcome == .failed || result.outcome == .notRun {
            return (result.failure, "\(control.key)@\(result.date.timeIntervalSinceReferenceDate)")
        }
        return nil
    }

    private func retry() {
        if control.kind == .action {
            actions.clearError(control.key)
            actions.runAction(control)
        } else {
            actions.retryControl(control)
        }
    }
}

// The controls under a chosen option: sliders of one group side by side (an equalizer), a lone slider between two symbols as
// in the Sound menu, the rest as compact rows; set in to the option's label
struct PluginNestedControls: View {
    let controls: [HeadsetControl]
    let context: PluginControlsContext

    private var bands: [HeadsetControl] {
        let grouped = controls.filter { $0.kind == .slider && !$0.group.isEmpty }
        return grouped.count >= 3 ? grouped : []
    }

    var body: some View {
        let bands = bands
        if !controls.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if !bands.isEmpty { PluginEqualizerBands(bands: bands, context: context) }
                ForEach(controls.filter { control in !bands.contains { $0 === control } }, id: \.key) { control in
                    Group {
                        if control.kind == .slider {
                            PluginSliderControl(control: control, state: context.state(control), symbols: true) { context.actions.setValue($0, control) }
                                .padding(.trailing, MenuMetrics.gutter)
                                .padding(.vertical, 4)
                            if let error = context.state(control).error {
                                PluginInlineErrorHint(reason: PluginText.reason(error.kind), id: "\(control.key)@\(error.at)",
                                                      retry: { context.actions.retryControl(control) },
                                                      dismiss: { context.actions.clearError(control.key) })
                                    .padding(.trailing, MenuMetrics.gutter)
                            }
                        } else {
                            PluginControlRow(control: control, context: context).padding(.leading, -MenuMetrics.gutter)
                        }
                    }
                    .padding(.leading, MenuMetrics.iconStart)
                }
            }
        }
    }
}

// A pop-up with the options of a choice
struct PluginChoiceMenu: View {
    let control: HeadsetControl
    let selected: String?
    let onSelect: (String) -> Void

    var body: some View {
        Picker(selection: Binding(get: { selected }, set: { if let value = $0 { onSelect(value) } })) {
            if selected == nil { Text(verbatim: "—").tag(String?.none) }
            ForEach(control.options, id: \.value) { option in
                Text(verbatim: option.label).tag(String?.some(option.value))
            }
        } label: {
            Text(verbatim: control.name)
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .buttonStyle(.borderless)
        .controlSize(.small)
        .fixedSize()
    }
}

// Upright sliders next to each other, one per band, each with its value above and its frequency below
struct PluginEqualizerBands: View {
    let bands: [HeadsetControl]
    let context: PluginControlsContext

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(bands, id: \.key) { band in
                    PluginEqualizerBand(control: band, state: context.state(band)) { context.actions.setValue($0, band) }
                        .frame(maxWidth: .infinity)
                }
            }
            if let failed = bands.first(where: { context.state($0).error != nil }), let error = context.state(failed).error {
                PluginInlineErrorHint(reason: PluginText.reason(error.kind), id: "\(failed.key)@\(error.at)",
                                      retry: { context.actions.retryControl(failed) }, dismiss: { context.actions.clearError(failed.key) })
            }
        }
        .padding(.horizontal, MenuMetrics.gutter - 4)
        .padding(.vertical, 4)
    }
}

private struct PluginEqualizerBand: View {
    let control: HeadsetControl
    let state: HeadsetControlState
    let onSetValue: (Any) -> Void
    // Under the pointer, not sent yet
    @State private var draft: Double?

    private static let height: CGFloat = 84
    private static let knob: CGFloat = 12

    private var value: Double? {
        if let draft { return draft }
        if state.pending == .writing, let target = state.pendingTarget as? NSNumber { return target.doubleValue }
        return state.known == .unknown ? nil : (state.value as? NSNumber)?.doubleValue
    }

    private var span: Double { max(control.maximum - control.minimum, 1) }

    // "2.5 kHz" → "2.5k": ten of them share the menu's width
    private var label: String {
        control.name.replacingOccurrences(of: " kHz", with: "k").replacingOccurrences(of: " Hz", with: "")
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(verbatim: value.map { $0 > 0 ? "+\(Int($0))" : "\(Int($0))" } ?? "—")
                .font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary)
            track
            Text(verbatim: label).font(.system(size: 9)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: control.name))
        .accessibilityValue(Text(verbatim: PluginText.stateDescription(state, control: control)))
        .accessibilityAdjustableAction { direction in
            let step = max(control.step, 1)
            onSetValue(NSNumber(value: clamp((value ?? 0) + (direction == .increment ? step : -step))))
        }
    }

    private var track: some View {
        let travel = Self.height - Self.knob
        let position = CGFloat(((value ?? 0) - control.minimum) / span)
        let zero = CGFloat((clamp(0) - control.minimum) / span)
        return ZStack(alignment: .bottom) {
            Capsule().fill(Color.primary.opacity(0.12)).frame(width: 4)
            // From 0 dB to the value
            Capsule().fill(Color.accentColor)
                .frame(width: 4, height: abs(position - zero) * travel)
                .offset(y: -(min(position, zero) * travel + Self.knob / 2))
            Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                .frame(width: Self.knob, height: Self.knob)
                .offset(y: -position * travel)
                .opacity(value == nil ? 0.4 : 1)
        }
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in
                draft = clamp(control.minimum + Double(1 - (drag.location.y - Self.knob / 2) / travel) * span)
            }
            .onEnded { _ in
                if let draft { onSetValue(NSNumber(value: draft)) }
                draft = nil
            })
    }

    private func clamp(_ value: Double) -> Double {
        let step = control.step > 0 ? control.step : 1
        let stepped = control.minimum + ((value - control.minimum) / step).rounded() * step
        return min(max(stepped, control.minimum), control.maximum)
    }
}

// Clean control title with optional trailing figure and a mini spinner while writing or reading.
// Leading icons and trailing paperplanes are omitted; honesty stays in tooltips and VoiceOver.
struct PluginControlLabel: View {
    let control: HeadsetControl
    let state: HeadsetControlState
    var trailing: String?

    var body: some View {
        HStack(spacing: 5) {
            Text(verbatim: control.name)
                .font(.system(size: 13))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if state.pending == .writing {
                ProgressView().controlSize(.mini).accessibilityHidden(true)
            }
            if let trailing {
                Spacer(minLength: 6)
                Text(verbatim: trailing)
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(state.known == .confirmed || state.pending == .writing ? .primary : .secondary)
                    .lineLimit(1)
            }
        }
        .help(Text(verbatim: PluginText.stateTooltip(state, control: control) ?? ""))
    }
}

// The quiet line under a control after a failure: reason, Retry, ×. It goes after 12 s without a touch; the card clears
// the rest when the menu closes
struct PluginInlineErrorHint: View {
    let reason: String
    // Changes with each failure, so a new one gets its own 12 s
    let id: String
    let retry: () -> Void
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(verbatim: reason)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Retry", action: retry)
                .buttonStyle(.link)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help(Text("Dismiss"))
            .accessibilityLabel(Text("Dismiss"))
        }
        .font(.system(size: 11))
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
        .task(id: id) {
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            dismiss()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: reason))
    }
}

// Borderless soft-track segments (height 22 pt) distinguishing three states by fill intensity:
//   confirmed  solid accent fill + white semibold text
//   assumed    accent.opacity(0.16) fill + accent text (clickable again to resend)
//   pending    accent.opacity(0.20) fill + accent text
//   unknown    no active pill, muted secondary text
// When equalWidth is true (choice controls), segments share equal widths filling the full available width, and report
// their natural equal-slot width if they exceed the proposal so ViewThatFits can cleanly fall back to a Menu.
struct PluginSegments: View {
    struct Segment: Identifiable {
        let value: String
        let label: String
        var id: String { value }
    }

    enum Emphasis {
        case confirmed, pending, assumed
    }

    let segments: [Segment]
    let selected: String?
    let emphasis: Emphasis
    var equalWidth: Bool = false
    var tooltip: String? = nil
    let onSelect: (String) -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled

    static let height: CGFloat = 22
    private static let trackPadding: CGFloat = 2
    private static let itemHeight: CGFloat = height - trackPadding * 2

    var body: some View {
        Group {
            if equalWidth {
                EqualWidthHStack(spacing: 2) {
                    segmentButtons
                }
            } else {
                HStack(spacing: 2) {
                    segmentButtons
                }
            }
        }
        .padding(Self.trackPadding)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(contrast == .increased ? 0.10 : 0.055)))
        .opacity(isEnabled ? 1 : 0.6)
        .help(Text(verbatim: tooltip ?? ""))
    }

    @ViewBuilder
    private var segmentButtons: some View {
        ForEach(segments) { segment in
            let chosen = segment.value == selected
            Button {
                onSelect(segment.value)
            } label: {
                Text(verbatim: segment.label)
                    .font(.system(size: 11, weight: chosen ? (emphasis == .confirmed ? .semibold : .medium) : .regular))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 9)
                    .frame(minWidth: equalWidth ? nil : 36, maxWidth: equalWidth ? .infinity : nil, minHeight: Self.itemHeight, maxHeight: Self.itemHeight)
                    .foregroundStyle(foreground(chosen: chosen))
                    .background { if chosen { chosenBackground } }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }

    private func foreground(chosen: Bool) -> AnyShapeStyle {
        guard chosen else { return AnyShapeStyle(.secondary) }
        switch emphasis {
        case .confirmed: return AnyShapeStyle(.white)
        case .pending, .assumed: return AnyShapeStyle(Color.accentColor)
        }
    }

    static func emphasis(of state: HeadsetControlState) -> Emphasis {
        if state.pending == .writing { return .pending }
        return state.known == .confirmed ? .confirmed : .assumed
    }

    @ViewBuilder
    private var chosenBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        switch emphasis {
        case .confirmed:
            shape.fill(Color.accentColor)
        case .pending:
            shape.fill(Color.accentColor.opacity(contrast == .increased ? 0.30 : 0.20))
        case .assumed:
            shape.fill(Color.accentColor.opacity(contrast == .increased ? 0.26 : 0.16))
        }
    }
}

// Equal-width horizontal layout that fills the proposed width when every item fits in an equal slot, and reports its
// required width when any item would overflow so ViewThatFits falls back to a Menu cleanly.
private struct EqualWidthHStack: Layout {
    var spacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let maxItemWidth = sizes.map(\.width).max() ?? 0
        let maxHeight = sizes.map(\.height).max() ?? 0
        let totalSpacing = spacing * CGFloat(max(subviews.count - 1, 0))
        let requiredWidth = maxItemWidth * CGFloat(subviews.count) + totalSpacing
        if let proposedWidth = proposal.width, proposedWidth.isFinite, requiredWidth <= proposedWidth {
            return CGSize(width: proposedWidth, height: maxHeight)
        }
        return CGSize(width: requiredWidth, height: maxHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let totalSpacing = spacing * CGFloat(max(subviews.count - 1, 0))
        let slotWidth = max((bounds.width - totalSpacing) / CGFloat(subviews.count), 0)
        var x = bounds.minX
        for subview in subviews {
            subview.place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: slotWidth, height: bounds.height)
            )
            x += slotWidth + spacing
        }
    }
}
