// The controls of the headphones' plugins in the menu, driven by data alone (shared by the menu bar, Snapshot mode and the
// Plugin Studio preview), plus the thin AppModel shell HeadsetPluginControlsSection.
//
// Top to bottom: a notice when something failed, guidance when the headphones can't be reached, the prominent controls as
// sections, the others folded under "More", then the button commands. Controls the headphones don't answer for, while they
// answer for others, are left out: this model doesn't have them.
import BlueBloomEngine
import SwiftUI

struct HeadsetPluginControlsCard: View {
    let controls: [HeadsetControl]
    var buttonCommands: [PluginCommandButtonItem] = []
    var bannerEvents: [PluginBannerEvent] = []
    var retryingBannerKeys: Set<String> = []
    var readFailure: HeadsetControlError? = nil
    let states: [String: HeadsetControlState]
    var runningActions: Set<String> = []
    var actionResults: [String: PluginActionResult] = [:]
    let available: Bool
    let reachable: Bool
    let canConnect: Bool
    var startsExpanded: Bool = false
    // Shown last under "More"
    var extra: AnyView? = nil
    let actions: PluginControlsActions

    @State private var expanded: Bool

    init(
        controls: [HeadsetControl],
        buttonCommands: [PluginCommandButtonItem] = [],
        bannerEvents: [PluginBannerEvent] = [],
        retryingBannerKeys: Set<String> = [],
        readFailure: HeadsetControlError? = nil,
        states: [String: HeadsetControlState],
        runningActions: Set<String> = [],
        actionResults: [String: PluginActionResult] = [:],
        available: Bool,
        reachable: Bool,
        canConnect: Bool,
        startsExpanded: Bool = false,
        extra: AnyView? = nil,
        actions: PluginControlsActions
    ) {
        self.controls = controls
        self.buttonCommands = buttonCommands
        self.bannerEvents = bannerEvents
        self.retryingBannerKeys = retryingBannerKeys
        self.readFailure = readFailure
        self.states = states
        self.runningActions = runningActions
        self.actionResults = actionResults
        self.available = available
        self.reachable = reachable
        self.canConnect = canConnect
        self.startsExpanded = startsExpanded
        self.extra = extra
        self.actions = actions
        _expanded = State(initialValue: startsExpanded)
    }

    var body: some View {
        if !controls.isEmpty || !buttonCommands.isEmpty {
            let shown = shownControls
            let top = shown.filter { $0.underControl == nil }
            let leading = Self.leading(top)
            let more = top.filter { control in !leading.contains { $0 === control } }
            let context = PluginControlsContext(controls: shown, states: states, runningActions: runningActions,
                                                actionResults: actionResults, actions: actions)
            VStack(alignment: .leading, spacing: 0) {
                notices
                if !controls.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(leading.enumerated()), id: \.element.key) { index, control in
                            let section = Self.isSection(control)
                            // Compact rows follow each other without a line between them
                            if index > 0, section || Self.isSection(leading[index - 1]) { MenuDivider() }
                            PluginControlRow(control: control, context: context, section: section)
                        }
                        if !more.isEmpty || extra != nil {
                            if !leading.isEmpty { MenuDivider() }
                            MenuDisclosureRow(title: Text("More"), expanded: $expanded) { EmptyView() }
                            if expanded {
                                ForEach(more, id: \.key) { PluginControlRow(control: $0, context: context) }
                                extra
                            }
                        }
                    }
                    .disabled(!available)
                    .opacity(available ? 1 : 0.45)
                }
                if !buttonCommands.isEmpty {
                    if !controls.isEmpty { MenuDivider() }
                    PluginCommandButtonsStrip(items: buttonCommands) { command in
                        actions.runButton?(command)
                    }
                    .padding(.horizontal, MenuMetrics.gutter)
                }
            }
            .onDisappear { actions.clearAllErrors() }
        } else if !bannerEvents.isEmpty {
            banner
        }
    }

    // Without those the headphones don't answer for, when the same plugin's others are known
    private var shownControls: [HeadsetControl] {
        func known(_ control: HeadsetControl) -> Bool { (states[control.key]?.known ?? .unknown) != .unknown }
        let answering = Set(controls.filter { $0.canQuery && known($0) }.map(PluginControlsContext.plugin))
        return controls.filter { control in
            !control.canQuery || known(control) || states[control.key]?.pending == .writing
                || !answering.contains(PluginControlsContext.plugin(control))
        }
    }

    // Those in view: what the plugin calls prominent; the first few of a plugin that says nothing about it
    private static func leading(_ controls: [HeadsetControl]) -> [HeadsetControl] {
        let prominent = controls.filter(\.prominent)
        if !prominent.isEmpty { return prominent }
        return controls.count < 5 ? controls : Array(controls.prefix(3))
    }

    private static func isSection(_ control: HeadsetControl) -> Bool {
        switch control.kind {
        case .choice: return control.options.count <= (control.prominent ? 6 : 4)
        case .toggle: return control.prominent
        default: return false
        }
    }

    @ViewBuilder
    private var notices: some View {
        if !bannerEvents.isEmpty {
            banner
            MenuDivider()
        }
        if !controls.isEmpty {
            if !available {
                guidance.padding(.horizontal, MenuMetrics.gutter).padding(.bottom, 8)
            } else if bannerEvents.isEmpty, let readFailure, !states.values.contains(where: { $0.known == .confirmed }) {
                PluginControlReadFailureNoticeView(
                    failure: readFailure,
                    onRetry: { actions.retryControlReadFailure?() },
                    onDismiss: { actions.dismissControlReadFailure?() }
                )
                .padding(.horizontal, MenuMetrics.gutter)
                MenuDivider()
            }
        }
    }

    private var banner: some View {
        PluginAutoCommandBannerView(
            events: bannerEvents,
            retryingKeys: retryingBannerKeys,
            inline: true,
            onRetryAll: { actions.retryAllBannerEvents?() },
            onDismissAll: { actions.dismissAllBannerEvents?() },
            onOpenDetails: { actions.openSettings?() }
        )
        .padding(.horizontal, MenuMetrics.gutter)
    }

    // Why the controls cannot be used now, and Connect when Blue Bloom can connect the headphones
    private var guidance: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "info.circle").foregroundStyle(.secondary).accessibilityHidden(true)
            Text(reachable ? "Waiting for the headphones to answer…" : "Connect the headphones to use their controls.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if canConnect, let connect = actions.connect {
                Button("Connect", action: connect)
                    .controlSize(.small)
            }
        }
        .font(.system(size: 11))
    }
}

// Button-triggered commands (legacy format 2 / manual commands) rendered cleanly at the bottom of the Controls card.
// Grouped commands share a line of their own.
struct PluginCommandButtonsStrip: View {
    let items: [PluginCommandButtonItem]
    let onRun: (HeadsetCommand) -> Void

    private var lines: [[PluginCommandButtonItem]] {
        var order: [String] = []
        for item in items where !order.contains(item.groupKey) { order.append(item.groupKey) }
        return order.sorted { $0.isEmpty && !$1.isEmpty }.map { key in items.filter { $0.groupKey == key } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(lines, id: \.first?.id) { line in
                FlowLayout(spacing: 6) {
                    ForEach(line) { item in
                        button(item)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func button(_ item: PluginCommandButtonItem) -> some View {
        Button {
            onRun(item.command)
        } label: {
            HStack(spacing: 4) {
                if item.isRunning {
                    ProgressView().controlSize(.mini)
                } else if let outcome = item.outcome {
                    Image(systemName: outcome == .failed ? "exclamationmark.triangle"
                        : outcome == .notRun ? "xmark"
                        : outcome == .sent ? "paperplane.fill" : "checkmark")
                } else if PluginText.symbolExists(item.command.icon) {
                    Image(systemName: item.command.icon)
                }
                Text(verbatim: item.command.name).lineLimit(1).truncationMode(.middle)
            }
        }
        .controlSize(.small)
        .disabled(item.isRunning)
    }
}

// Thin AppModel shell for the live menu bar panel and Snapshot scenes
struct HeadsetPluginControlsSection: View {
    var extra: AnyView? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    var startsExpanded: Bool = false

    var body: some View {
        let address = model.settings.activeDevice
        let reachable = model.isConnected || model.status == .system
        let buttonItems: [PluginCommandButtonItem] = {
            guard let address, reachable else { return [] }
            return model.commandButtons(for: address).map { command in
                let key = AppModel.buttonKey(address, command.identifier)
                return PluginCommandButtonItem(
                    command: command,
                    isRunning: model.runningCommands.contains(key),
                    outcome: model.buttonOutcomes[key]
                )
            }
        }()
        HeadsetPluginControlsCard(
            controls: model.menuControls,
            buttonCommands: buttonItems,
            bannerEvents: model.visibleHealthEvents.map(PluginBannerEvent.init),
            retryingBannerKeys: model.retryingHealthKeys,
            readFailure: model.controlReadFailure,
            states: model.controlStates,
            runningActions: model.runningActions,
            actionResults: model.actionResults,
            available: model.controlsAvailable,
            reachable: reachable,
            // The headphones' row above offers Connect
            canConnect: false,
            startsExpanded: startsExpanded,
            extra: extra,
            actions: PluginControlsActions(
                setValue: { value, control in model.setControlValue(value, for: control) },
                runAction: { control in model.runAction(control) },
                retryControl: { control in model.retryControl(control) },
                clearError: { key in model.clearControlError(key) },
                clearAllErrors: { model.clearControlErrors() },
                runButton: { command in
                    if let address { model.runButton(command, on: address) }
                },
                connect: { model.connectNow() },
                openSettings: {
                    model.showPluginSettings()
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                },
                retryAllBannerEvents: { model.retryAllHealthEvents() },
                dismissAllBannerEvents: { model.dismissAllHealthEvents() },
                retryControlReadFailure: { model.retryControlReadFailure() },
                dismissControlReadFailure: { model.dismissControlReadFailure() }
            )
        )
    }
}
