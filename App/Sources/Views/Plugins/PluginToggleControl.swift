// A toggle control: a switch once the headphones said how it is set. Until then, and for one they can't be asked about, a
// switch would claim a position nobody knows: a 22 pt [ Off | On ] track instead. Fill intensity distinguishes Unknown (unselected), Assumed (soft accent tint), Pending
// (writing tint), and Confirmed (solid accent fill); clicking the chosen side while assumed resends it.
import BlueBloomEngine
import SwiftUI

struct PluginToggleControl: View {
    let control: HeadsetControl
    let state: HeadsetControlState
    let onSetValue: (Any) -> Void

    // The options of a toggle are "off" and "on" (HeadsetCommands.h); the first and second when a file names them otherwise
    private var off: HeadsetControlOption? { control.option(withValue: "off") ?? control.options.first }
    private var on: HeadsetControlOption? { control.option(withValue: "on") ?? control.options.dropFirst().first }

    var body: some View {
        Group {
            if let off, let on, state.known == .confirmed || (state.basis != .restored && control.canQuery && selected != nil) {
                Toggle(isOn: Binding(get: { selected == on.value }, set: { onSetValue($0 ? on.value : off.value) })) {
                    Text(verbatim: control.name)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
            } else if let off, let on {
                PluginSegments(
                    segments: [.init(value: off.value, label: Self.label(off)), .init(value: on.value, label: Self.label(on))],
                    selected: selected,
                    emphasis: PluginSegments.emphasis(of: state),
                    equalWidth: false,
                    tooltip: PluginText.stateTooltip(state, control: control)
                ) { value in
                    onSetValue(value)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: control.name))
        .accessibilityValue(Text(verbatim: PluginText.stateDescription(state, control: control)))
    }

    // A file that gives no label for "off" and "on" (the shorthand "on": "01", "off": "00") gets the app's own words for them
    static func label(_ option: HeadsetControlOption) -> String {
        guard option.label == option.value else { return option.label }
        switch option.value {
        case "on": return String(localized: "On")
        case "off": return String(localized: "Off")
        default: return option.label
        }
    }

    // The target while writing, otherwise what is known (nothing while unknown)
    private var selected: String? {
        if state.pending == .writing { return state.pendingTarget as? String }
        return state.known == .unknown ? nil : state.value as? String
    }
}
