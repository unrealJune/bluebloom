// The menu bar panel, after the macOS Sound menu: volume, then every output with the headphones among them; what the current
// headphones can do opens under their row. Setup steps, updates and the app's own rows are around that.
import BlueBloomEngine
import SwiftUI

struct MenuContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    @AppStorage(HeadphonesRow.expandedKey) private var showsControls = true

    private var showsHeadphones: Bool { model.settings.enabled && model.activeDevice != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VolumeRow()
            SetupCard()
            MenuDivider(inset: MenuMetrics.gutter).padding(.top, 3)
            outputs
            if let release = model.visibleUpdate {
                UpdateBannerCard(release: release).padding(.horizontal, MenuMetrics.gutter - 4).padding(.top, 8)
            } else if model.shouldShowStarPrompt {
                StarPromptCard().padding(.horizontal, MenuMetrics.gutter - 4).padding(.top, 8)
            }
            // The band under the current headphones ends the outputs by itself
            if !(showsHeadphones && showsControls) { MenuDivider() }
            footer
        }
        .padding(.top, 13)
        .padding(.bottom, 6)
        .frame(width: MenuMetrics.width)
        .task {
            model.menuOpened()
            // The volume keys and other apps change it too
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(400))
                model.refreshVolume()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("Sound").font(.system(size: 13, weight: .bold))
                Spacer(minLength: 8)
                if showsHeadphones { CodecMenu() }
            }
            // With headphones chosen, their row says how they are; only without (off, not authorized, none chosen) is it explained here
            if !showsHeadphones {
                HStack(spacing: 8) {
                    Text(model.headline).font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if !model.settings.enabled {
                        Button("Turn On") { model.setEnabled(true) }.glassButton().controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal, MenuMetrics.gutter)
    }

    // MARK: Outputs

    // Like the Sound menu, headphones that are not connected stay out of the way, except the current ones
    private var listed: [BluetoothDevice] {
        let all = model.devices.devices
        guard model.activeDevice != nil else { return all }
        // The current ones last: what opens under them then runs down to the footer
        return all.filter { $0.isConnected && $0.address != model.settings.activeDevice } + all.filter { $0.address == model.settings.activeDevice }
    }

    private var others: [BluetoothDevice] {
        let shown = Set(listed.map(\.address))
        return model.devices.devices.filter { !shown.contains($0.address) }
    }

    // Room for the current headphones' controls: what the screen leaves besides the other rows; they scroll beyond that
    private var controlsLimit: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(screen - 200 - CGFloat(listed.count + model.outputs.count) * 33, 220)
    }

    private var outputs: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuHeading(title: Text("Output")) { moreMenu }
            ForEach(model.outputs) { output in
                OutputRow(output: output)
            }
            if model.devices.devices.isEmpty {
                Text("No paired Bluetooth headphones yet.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.horizontal, MenuMetrics.gutter).padding(.vertical, 5)
            }
            ForEach(listed) { device in
                HeadphonesRow(device: device, controlsLimit: controlsLimit)
            }
        }
    }

    // What the Sound menu has no place for: headphones that are not connected, pairing, the app itself
    private var moreMenu: some View {
        Menu {
            if !others.isEmpty {
                Section("Other Headphones") {
                    ForEach(others) { device in
                        Button { model.chooseHeadphones(device) } label: { Label(device.name, systemImage: device.symbol) }
                    }
                }
            }
            Button("Add Headphones…") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "pairing")
            }
            Divider()
            Toggle("Enable Blue Bloom", isOn: Binding(get: { model.settings.enabled }, set: { model.setEnabled($0) }))
            Button("Quit Blue Bloom") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .opacity(0.55)
        .help(Text("More"))
        .accessibilityLabel(Text("More"))
        // Shortcuts of a closed menu don't work; ⌘Q does while the panel is open
        .background {
            Button("Quit Blue Bloom") { NSApp.terminate(nil) }.keyboardShortcut("q").buttonStyle(.plain).opacity(0).accessibilityHidden(true)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuTextRow(title: showsHeadphones ? Text("\(model.activeDevice?.name ?? "") Settings…") : Text("Blue Bloom Settings…")) {
                if showsHeadphones { model.settingsTab = .devices }
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            .keyboardShortcut(",")
            MenuTextRow(title: Text("Sound Settings…")) { model.openSoundSettings() }
        }
        .padding(.top, 4)
    }
}

// The volume of the current output. Blue Bloom's own device passes it on to the headphones
struct VolumeRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Button { model.toggleOutputMute() } label: {
                Image(systemName: model.outputMuted ? "speaker.slash.fill" : "speaker.fill")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(width: 16, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text("Mute"))
            .accessibilityLabel(Text("Mute"))
            Slider(value: Binding(get: { model.outputMuted ? 0 : model.outputVolume ?? 0 }, set: { model.setOutputVolume($0) }), in: 0...1)
                .labelsHidden()
                .accessibilityLabel(Text("Volume"))
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 12)).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .disabled(model.outputVolume == nil)
        .padding(.horizontal, MenuMetrics.gutter)
        .padding(.top, 7)
    }
}

// Speakers, displays and whatever else macOS plays to by itself
struct OutputRow: View {
    @Environment(AppModel.self) private var model
    let output: SoundOutput

    var body: some View {
        let chosen = !model.blueBloomIsOutput && output.id == model.outputUID
        Button { model.chooseOutput(output) } label: {
            HStack(spacing: 8) {
                MenuOutputIcon(symbol: output.symbol, chosen: chosen)
                Text(verbatim: output.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
            }
        }
        .buttonStyle(MenuRowStyle(height: 32))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

// Headphones: name, battery or how the connection is; the current ones open to their controls
struct HeadphonesRow: View {
    @Environment(AppModel.self) private var model
    let device: BluetoothDevice
    let controlsLimit: CGFloat
    static let expandedKey = "MenuShowsHeadphoneControls"
    @AppStorage(expandedKey) private var expanded = true

    var body: some View {
        let current = model.settings.enabled && device.address == model.settings.activeDevice
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .trailing) {
                Button { model.chooseHeadphones(device) } label: {
                    HStack(spacing: 8) {
                        MenuOutputIcon(symbol: device.symbol, chosen: model.isOutput(device))
                        VStack(alignment: .leading, spacing: 1) {
                            // Truncated in the middle: names like "Someone's AirPods Pro #2 - Find My" differ only at the end
                            Text(verbatim: device.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                                .help(Text(verbatim: device.name))
                            subtitle(current: current)
                        }
                        Spacer(minLength: current ? 24 : 0)
                    }
                }
                .buttonStyle(MenuRowStyle(height: 32))
                .accessibilityAddTraits(model.isOutput(device) ? .isSelected : [])
                if current {
                    Button { expanded.toggle() } label: {
                        MenuChevron(expanded: expanded).frame(width: 26, height: 26).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, MenuMetrics.gutter - 8)
                    .help(expanded ? Text("Hide controls") : Text("Show controls"))
                    .accessibilityLabel(expanded ? Text("Hide controls") : Text("Show controls"))
                }
            }
            .contextMenu { DeviceMenu(address: device.address) }
            if current, expanded {
                CappedHeight(limit: controlsLimit) {
                    ScrollView {
                        HeadphonesDetail()
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .background(MenuBand())
                .padding(.top, 5)
            }
        }
    }

    @ViewBuilder
    private func subtitle(current: Bool) -> some View {
        if current {
            if model.isConnected || model.status == .system, !model.inCallHandover, let levels = model.battery(for: device) {
                BatteryView(levels: levels, symbol: device.symbol).help(Text(verbatim: model.statusHelp))
            } else {
                HStack(spacing: 5) {
                    if !model.inCallHandover, model.status == .connecting || model.status == .waitingHeadset { ProgressView().controlSize(.mini) }
                    Text(verbatim: model.statusText).lineLimit(1)
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .help(Text(verbatim: model.statusHelp))
            }
        } else if device.isConnected, let levels = model.battery(for: device) {
            BatteryView(levels: levels, symbol: device.symbol)
        } else {
            Text(model.devices.record(device.address).mode == .system ? "Handled by macOS" : device.isConnected ? "Connected" : "Not connected")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

// The darker band behind the current headphones' controls
private struct MenuBand: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View { Color.black.opacity(scheme == .dark ? 0.2 : 0.05) }
}

// What opens under the current headphones: what to do when they are not playing, notices, their controls, the stream
struct HeadphonesDetail: View {
    @Environment(AppModel.self) private var model

    private var streams: Bool { model.configuration != nil && model.isConnected }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ConnectionNotices()
            // How the stream does goes with the rest under "More"; without controls it is all there is
            if model.menuControls.isEmpty {
                HeadsetPluginControlsSection()
                if model.menuShowsPlugins, streams { MenuDivider() }
                if streams { StreamDetails() }
            } else {
                HeadsetPluginControlsSection(extra: streams ? AnyView(StreamDetails()) : nil)
            }
        }
        .padding(.top, 9)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension AppModel {
    // The line below the title
    var headline: String {
        guard settings.enabled else { return String(localized: "Off — macOS handles your headphones") }
        if bluetoothDenied { return String(localized: "Bluetooth access is off for Blue Bloom") }
        if !bluetoothReady { return String(localized: "Waiting for Bluetooth permission…") }
        guard devices.bluetoothOn else { return String(localized: "Bluetooth is off") }
        if driverState != .current { return String(localized: "Finish setup to start") }
        guard let device = activeDevice else { return String(localized: "Choose your headphones below") }
        let name = device.name
        if inCallHandover { return String(localized: "\(name) is in a call through macOS") }
        switch status {
        case .streaming:
            let codec = Format.codecName(configuration?.codec)
            return String(localized: "Streaming \(codec) to \(name)")
        case .idle: return String(localized: "\(name) · paused while silent")
        case .connecting: return String(localized: "Connecting to \(name)…")
        case .waitingHeadset: return String(localized: "Waiting for \(name)…")
        case .failed: return String(localized: "Couldn't connect to \(name)")
        case .busy: return String(localized: "\(name) is in use by another device")
        case .system: return String(localized: "\(name) is using macOS Bluetooth audio")
        case .standby:
            return device.isConnected ? String(localized: "\(name) is using macOS Bluetooth audio") : String(localized: "\(name) isn't connected")
        default:
            return String(localized: "Ready")
        }
    }
}

// MARK: - Items needing user action (driver, Bluetooth, headphones, sound output)

// Compact banner shown when a newer GitHub release is available
struct UpdateBannerCard: View {
    @Environment(AppModel.self) private var model
    let release: ReleaseInfo

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(.blue)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Blue Bloom \(release.version) is available")
                        .font(.system(size: 12, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("Download…") { model.openUpdateDownload() }
                            .controlSize(.small)
                        Button("Skip") { model.skipAvailableUpdate() }
                            .controlSize(.small)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// One-time gentle milestone card after steady use; clicking either button permanently dismisses it
struct StarPromptCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "star.fill")
                    .foregroundStyle(.orange)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enjoying Blue Bloom?")
                            .font(.system(size: 12, weight: .medium))
                        Text("A star on GitHub helps others find it.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        Button("Star on GitHub") { model.openGitHubToStar() }
                            .controlSize(.small)
                        Button("No Thanks") { model.dismissStarPrompt() }
                            .controlSize(.small)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct SetupCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = steps
        if !items.isEmpty {
            Card {
                Label {
                    Text("Finish setting up").font(.system(size: 12, weight: .semibold))
                } icon: {
                    Image(systemName: "sparkles").foregroundStyle(.blue)
                }
                .labelStyle(.compact)
                ForEach(items, id: \.id) { step in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: step.symbol).foregroundStyle(step.tint).frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title).font(.system(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                            Text(step.detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        if let action = step.action {
                            Button(step.button, action: action)
                                .controlSize(.small)
                                .disabled((model.installingDriver && step.id == "driver")
                                          || (model.installingAwdlHelper && step.id == "awdlHelper"))
                        }
                    }
                }
            }
            .padding(.horizontal, MenuMetrics.gutter - 4)
            .padding(.top, 10)
        }
    }

    private struct Step {
        let id: String
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
        let symbol: String
        let tint: Color
        var button: LocalizedStringKey = ""
        var action: (() -> Void)?
    }

    private var steps: [Step] {
        var steps: [Step] = []
        // The headphones aren't taken over until these two are resolved (AppModel startController)
        if model.noticePending {
            steps.append(Step(id: "notice", title: "Read before you start",
                              detail: "Blue Bloom takes your headphones over from macOS while it streams. See what that means.",
                              symbol: "info.circle", tint: .blue, button: "Read…", action: model.openWelcome))
        }
        if model.systemUntested {
            steps.append(Step(id: "system", title: "Not tested on macOS \(Compatibility.versionText)",
                              detail: "Blue Bloom relies on private macOS interfaces that can change between versions. Until you try it, macOS keeps your headphones.",
                              symbol: "exclamationmark.triangle", tint: .orange, button: "Try Anyway", action: model.allowUntestedSystem))
        }
        if model.bluetoothDenied {
            steps.append(Step(id: "permission", title: "Allow Bluetooth access",
                              detail: "Turn on Blue Bloom in Privacy & Security › Bluetooth, then reopen it.",
                              symbol: "hand.raised", tint: .red, button: "Open…", action: model.openBluetoothPrivacy))
        } else if !model.bluetoothReady {
            steps.append(Step(id: "permission", title: "Allow Bluetooth access",
                              detail: "Click Allow in the system prompt so Blue Bloom can reach your headphones.",
                              symbol: "hand.raised", tint: .orange))
        }
        if model.bluetoothReady && !model.devices.bluetoothOn {
            steps.append(Step(id: "bluetooth", title: "Turn on Bluetooth", detail: "Blue Bloom needs Bluetooth to reach your headphones.",
                              symbol: "antenna.radiowaves.left.and.right.slash", tint: .orange, button: "Open…",
                              action: model.openBluetoothSettings))
        }
        switch model.driverState {
        case .missing:
            steps.append(Step(id: "driver", title: "Install the Blue Bloom audio device",
                              detail: "Apps play into it and Blue Bloom streams it to your headphones. Requires an administrator password.",
                              symbol: "hifispeaker.badge.plus", tint: .blue, button: "Install", action: model.installDriver))
        case .outdated:
            steps.append(Step(id: "driver", title: "Update the Blue Bloom audio device",
                              detail: "A newer version comes with this app. Requires an administrator password.",
                              symbol: "arrow.down.circle", tint: .blue, button: "Update", action: model.installDriver))
        case .current:
            break
        }
        // Informational only: an outdated helper keeps suppressing AWDL, so this neither gates the headline nor playback
        if model.settings.pauseAWDLWhileStreaming, model.awdlHelperState == .outdated {
            steps.append(Step(id: "awdlHelper", title: "Update the AWDL helper",
                              detail: "A newer version comes with this app. Requires an administrator password.",
                              symbol: "arrow.down.circle", tint: .blue, button: "Update", action: { model.installAwdlHelper() }))
        }
        if model.settings.enabled, model.activeDevice == nil {
            steps.append(Step(id: "device", title: "Pick your headphones", detail: "Click a device below, or add new headphones.",
                              symbol: "headphones", tint: .purple))
        }
        if model.driverState == .current, model.isConnected, !model.blueBloomIsOutput, !model.settings.autoSwitchOutput {
            steps.append(Step(id: "output", title: "Send sound to Blue Bloom", detail: "Select Blue Bloom as the sound output.",
                              symbol: "speaker.wave.2", tint: .green, button: "Use", action: model.useBlueBloomOutput))
        }
        return steps
    }
}

// MARK: - Notices and the stream

// Why the current headphones are not playing and what to do about it, and what disturbs the stream
struct ConnectionNotices: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let connected = model.configuration != nil && model.isConnected
        let showsFallback = connected && model.fallbackCodec != nil && model.fallbackReason != .none
        let showsVolume = connected && model.isStreaming && model.remoteControlBlocked && model.settings.volumeSync
        let showsDropouts = connected && model.fixedRateDropouts
        let showsWiFi24 = connected && model.wifiOn24GHz
        let showsCoexistence = connected && model.showsCoexistenceNotice
        if connectionHint != nil || model.canConnect || showsFallback || showsVolume || showsDropouts || showsWiFi24 || showsCoexistence {
            VStack(alignment: .leading, spacing: 8) {
                if let hint = connectionHint {
                    Text(hint).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if model.canConnect { ConnectRow() }
                VStack(alignment: .leading, spacing: 6) {
                    if showsFallback, let fallback = model.fallbackCodec {
                        Label {
                            Text(model.fallbackReason.text(codec: Format.codecName(fallback)))
                        } icon: {
                            Image(systemName: "info.circle")
                        }
                        .labelStyle(.compact)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }
                    if showsVolume {
                        Label("Headphone volume isn't synced with the Mac", systemImage: "speaker.badge.exclamationmark")
                            .labelStyle(.compact)
                            .font(.system(size: 11)).foregroundStyle(.orange)
                            .help(Text("The headphones refused Blue Bloom's remote control channel (some only accept it right after connecting), so the Mac volume is applied in software on top of the headphones' own volume. If it sounds too quiet, turn up the headphones. Blue Bloom keeps retrying; if this doesn't go away, reconnect the headphones."))
                    }
                    // Audio was thrown away at a fixed bitrate within the last minute (AppModel.fixedRateDropouts)
                    if showsDropouts {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("The sound dropped out: the Bluetooth link was busy", systemImage: "waveform.badge.exclamationmark")
                                .labelStyle(.compact)
                                .font(.system(size: 11)).foregroundStyle(.orange)
                                .help(Text("A fixed bitrate has no room to step down when macOS uses the same radio, for example when it scans for nearby devices after you come back to the Mac, or when the Sound menu or Control Center opens. Adaptive lowers the bitrate while that happens and raises it again afterwards."))
                            Button("Use Adaptive") { model.useAdaptiveBitrate() }
                                .buttonStyle(.link)
                                .font(.system(size: 11))
                        }
                    }
                    // A Bluetooth LE mouse or keyboard shares the radio and the stream stuttered (AppModel.showsCoexistenceNotice)
                    if showsCoexistence {
                        coexistenceNotice
                    }
                    if showsWiFi24 {
                        Label("Wi-Fi is on 2.4 GHz — switch to 5 GHz for best stability", systemImage: "wifi.exclamationmark")
                            .labelStyle(.compact)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .help(Text("2.4 GHz Wi-Fi shares the same radio band as Bluetooth. Blue Bloom automatically limits packet size to a single slot to reduce interference, which can cap the top bitrate; switching Wi-Fi to 5 GHz or 6 GHz gives Bluetooth the full band."))
                    }
                }
            }
            .padding(.horizontal, MenuMetrics.gutter)
            if model.menuShowsPlugins || connected { MenuDivider() }
        }
    }

    // Bluetooth LE mice and keyboards take the radio ahead of the headphones (GitHub issue #18). Shown only after the stream
    // stuttered with one connected; offers what helps most first: pausing AirDrop/AirPlay discovery (when not on yet), then SBC,
    // which the engine sends in 2-DH3 packets (363 B) while the pointer is connected (not offered when the stream already sends
    // short packets). The tooltip explains the rest. Closing it hides it until Blue Bloom is relaunched
    private var coexistenceNotice: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Label("A Bluetooth mouse or keyboard is competing with the headphones", systemImage: "computermouse")
                    .labelStyle(.compact)
                    .font(.system(size: 11)).foregroundStyle(.orange)
                    .help(Text("Bluetooth LE mice and keyboards get the radio ahead of the headphones, and macOS doesn't give Blue Bloom's stream the priority it gives its own audio. Blue Bloom already sends shorter packets where the codec allows and raises the bitrate more slowly. If the sound still breaks up, switch to SBC, which Blue Bloom then sends in short packets that fit between the mouse's and keyboard's turns on the radio, plug in the USB receiver of a mouse or keyboard that has one to keep LDAC, or let macOS play to these headphones for now."))
                Spacer(minLength: 0)
                Button {
                    model.dismissCoexistenceNotice()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .help(Text("Hide until Blue Bloom restarts"))
                .accessibilityLabel(Text("Close"))
            }
            if !model.settings.pauseAWDLWhileStreaming {
                Button("Pause AirDrop and AirPlay while streaming") { model.setPauseAWDLWhileStreaming(true) }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                    .help(Text("Helps on 5 GHz Wi-Fi too: AirDrop and AirPlay discovery hops to 2.4 GHz now and then."))
            }
            if let codec = model.shortPacketCodec {
                Button(String(localized: "Use \(Format.codecName(codec)) (shorter packets)")) { model.useShortPacketCodec() }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                    .help(Text("Switches these headphones to SBC: its packets are short enough to fit between a Bluetooth mouse's and keyboard's turns on the radio, at a lower bitrate than LDAC or aptX HD."))
            }
        }
    }

    // When it can't connect, explain why and what to do
    private var connectionHint: LocalizedStringKey? {
        if model.inCallHandover { return nil }
        switch model.status {
        // No answer to paging: powered off, or single-connection headphones currently connected to a phone (same when multipoint is full)
        case .waitingHeadset:
            return "The headphones aren't answering. They may be off, or connected only to another device such as your phone — disconnect them there."
        // Connected, but the headphones refuse to set up a stream: multipoint headphones are giving their audio to another device
        case .busy:
            return "The headphones are playing from another device, such as your phone. Pause or disconnect it there, then retry."
        // Waiting for the headphones to connect by themselves: Blue Bloom doesn't connect on its own
        case .standby where model.activeDevice?.isConnected != true:
            return "Blue Bloom takes over when the headphones connect to this Mac, for example when you turn them on."
        default:
            return nil
        }
    }
}

// "Bitrate   943 kbps ›": opens to the last minute's graph and the format apps play in
struct StreamDetails: View {
    @Environment(AppModel.self) private var model
    @AppStorage("MenuShowsBitrateGraph") private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuDisclosureRow(title: Text("Bitrate"), prominent: false, expanded: $expanded) {
                Group {
                    if model.isStreaming { Text(verbatim: Format.kbps(model.liveKbps)).monospacedDigit() } else { Text("Paused") }
                }
                .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            if expanded {
                Sparkline(values: model.bitrateHistory, colors: [.accentColor])
                    .frame(height: 32)
                    .opacity(model.isStreaming ? 1 : 0.35)
                    .padding(.horizontal, MenuMetrics.gutter)
                    .padding(.vertical, 4)
                if let deviceFormat = model.deviceFormat {
                    Text(verbatim: String(localized: "Device \(deviceFormat)"))
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        .help(Text(verbatim: model.formatHelp.joined(separator: "\n")))
                        .padding(.horizontal, MenuMetrics.gutter)
                }
            }
        }
    }
}

extension AppModel {
    var deviceFormat: String? {
        guard isStreaming, deviceRate > 0 else { return nil }
        return Format.deviceFormat(rate: deviceRate, bits: deviceBitDepth, isFloat: deviceFloat)
    }

    // Format chain: source (when following the source and Apple Music is playing) → virtual output device, and why the two differ
    var formatHelp: [String] {
        var lines: [String] = []
        if settings.sampleRateMode == .followSource, sourceRate > 0, isStreaming {
            let source = Format.audioFormat(rate: sourceRate, bits: sourceBitDepth)
            lines.append(String(localized: "Source: \(source) (Apple Music)"))
        }
        if let deviceFormat { lines.append(String(localized: "Virtual output device: \(deviceFormat)")) }
        if let note = resampleNote, isStreaming {
            let codec = Format.codecName(configuration?.codec)
            let source = Format.kHz(note.source)
            let rate = Format.kHz(note.rate)
            if settings.maxSampleRate > 0, note.source > settings.maxSampleRate {
                lines.append(String(localized: "Limited by Maximum sample rate, so macOS resamples to \(rate)."))
            } else {
                lines.append(String(localized: "\(codec) doesn't support \(source), so macOS resamples to \(rate)."))
            }
        }
        return lines
    }

    // Status tooltip: format chain and the playback delay reported by the headphones
    var statusHelp: String {
        var lines = formatHelp
        if isStreaming, headsetDelay > 0 {
            lines.append(String(localized: "Playback delay reported by the headphones: \(Format.milliseconds(headsetDelay))"))
        }
        return lines.joined(separator: "\n")
    }

    var statusText: String {
        if inCallHandover { return String(localized: "In a call through macOS") }
        switch status {
        case .streaming: return String(localized: "Streaming")
        case .idle: return String(localized: "Connected · paused while silent")
        case .connecting: return String(localized: "Connecting…")
        case .waitingHeadset: return String(localized: "Waiting for the headphones")
        case .failed: return String(localized: "Couldn't connect")
        case .busy: return String(localized: "In use by another device")
        case .system: return String(localized: "Connected through macOS")
        case .standby where activeDevice?.isConnected == true: return String(localized: "Connected through macOS")
        default: return String(localized: "Not connected")
        }
    }
}

// Connect (or Retry Now after a failed attempt): Blue Bloom never connects or retries on its own. During a call handover nothing
// failed: Connect takes the headphones back
struct ConnectRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.status == .standby || model.inCallHandover {
                Button("Connect") { model.connectNow() }
            } else {
                Button("Retry Now") { model.connectNow() }
            }
        }
        .glassButton()
        .controlSize(.small)
    }
}

// Right of the title, where the Sound menu says "Stereo": "LDAC · 96 kHz", a menu with the codecs these
// headphones take and the current one's bitrates. Not streaming, the codec chosen for them
struct CodecMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let address = model.settings.activeDevice {
            let configuration = model.isConnected ? model.configuration : nil
            // The system's borderless style: with .plain, clicking the items had no effect (2026-10-14)
            Menu {
                CodecChoices(address: address)
                if let configuration { BitrateChoices(codec: configuration.codec) }
            } label: {
                Text(verbatim: summary(configuration, address: address)).foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .font(.system(size: 13, weight: .medium))
            .fixedSize()
            // The borderless style draws its label in the primary color whatever it is given
            .opacity(0.55)
            .help(Text(verbatim: ([configuration.map { Format.audioFormat(rate: $0.sampleRate, bits: Int($0.bitsPerSample)) }].compactMap { $0 }
                                  + model.formatHelp).joined(separator: "\n")))
            .accessibilityLabel(Text("Codec"))
        }
    }

    private func summary(_ configuration: CodecConfiguration?, address: String) -> String {
        guard let configuration else {
            return model.devices.record(address).availablePreferredCodec.map { CodecInfo.of($0).name } ?? String(localized: "Automatic")
        }
        return [Format.codecName(configuration.codec), Format.kHz(configuration.sampleRate)].joined(separator: " · ")
    }
}

// Codec choice: automatic or a chosen one. Uses a system single choice (inline Picker) so the system draws the checkmark; with "button + checkmark icon" the checkmark didn't show in a grouped menu (2026-10-14)
struct CodecChoices: View {
    @Environment(AppModel.self) private var model
    let address: String

    var body: some View {
        let record = model.devices.record(address)
        let available = model.availableCodecs(for: record)
        Picker(selection: Binding(get: { record.availablePreferredCodec }, set: { model.setPreferredCodec($0, for: address) })) {
            Text("Automatic (best available)").tag(CodecID?.none)
            ForEach(available, id: \.self) { codec in
                Text(verbatim: CodecInfo.of(codec).name).tag(CodecID?.some(codec))
            }
        } label: {
            Text("Codec")
        }
        .pickerStyle(.inline)
        if record.codecs.isEmpty {
            Text("Codecs appear after the first connection")
        }
    }
}

// Bitrate options for the current codec (inside CodecMenu): codecs that declare bitrate tiers list them by tier; AAC and SBC have their own settings; none for fixed-bitrate codecs
struct BitrateChoices: View {
    @Environment(AppModel.self) private var model
    let codec: CodecID

    var body: some View {
        let context = QualityContext(rate: model.configuration?.sampleRate ?? 0, maxKbps: model.activeRecord?.maxKbps[codec.rawValue] ?? 0)
        if let declared = A2DPCodec.codec(id: codec), !declared.presets.isEmpty {
            QualityChoices(codec: declared, context: context)
        } else if codec == .aac {
            AACChoices()
        } else if codec == .sbc {
            SBCChoices()
        }
    }
}

// Codec-declared bitrate tiers: shows the bitrate this stream would actually use (the codec's declared rate for the sample-rate family, capped at the limit recorded for these headphones;
// Settings is global and shows nominal values)
struct QualityChoices: View {
    @Environment(AppModel.self) private var model
    let codec: A2DPCodec
    var context = QualityContext()

    var body: some View {
        let settings = model.settings
        let presets = codec.presets
        Picker(selection: Binding(get: { settings.preset(for: codec)?.identifier ?? codec.defaultPresetID },
                                  set: { settings.codecPresets[codec.identifier] = $0; model.codecSettingsChanged() })) {
            ForEach(presets, id: \.identifier) { preset in
                Text(verbatim: preset.title(in: presets, context: context)).tag(preset.identifier)
            }
        } label: {
            Text("\(codec.displayName) quality")
        }
        .pickerStyle(.inline)
        // A fixed tier at or above what Adaptive reaches (the highest fixed tier, or LHDC V5 900 and 1000 kbps) has no room to step down
        if let adaptive = presets.first(where: \.isAdaptive), let current = settings.preset(for: codec), !current.isAdaptive,
           current.isHighestFixed(in: presets) || current.kbps >= adaptive.kbps {
            Text("Can drop out when the link is busy; Adaptive is steadier")
        }
    }
}

// Context for displaying bitrate tiers: sample rate (0 means unspecified) and the limit recorded for these headphones (0 means none)
struct QualityContext {
    var rate: Double = 0
    var maxKbps: Double = 0
}

// AAC and SBC bitrate has two layers: the adaptive switch plus a bitrate tier (a cap while adaptive is on, with the subtitle changing to "Maximum bitrate"),
// the same settings as the options of the same name under Settings "Codecs". AAC's 320 tier is "automatic" in Settings: the lowest of 320k, the headphones' declared bitrate and what fits the MTU
struct AACChoices: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = model.settings
        Toggle("Adaptive bitrate", isOn: Binding(get: { settings.aacAdaptive }, set: { settings.aacAdaptive = $0; model.codecSettingsChanged() }))
        Picker(selection: Binding(get: { settings.aacBitrate }, set: { settings.aacBitrate = $0; model.codecSettingsChanged() })) {
            Text(verbatim: Format.kbps(320)).tag(0)
            Text(verbatim: Format.kbps(256)).tag(256_000)
            Text(verbatim: Format.kbps(192)).tag(192_000)
            Text(verbatim: Format.kbps(128)).tag(128_000)
        } label: {
            Text(settings.aacAdaptive ? "Maximum bitrate" : "Bitrate")
        }
        .pickerStyle(.inline)
    }
}

struct SBCChoices: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = model.settings
        Toggle("Adaptive bitrate", isOn: Binding(get: { settings.sbcAdaptive }, set: { settings.sbcAdaptive = $0; model.codecSettingsChanged() }))
        Picker(selection: Binding(get: { settings.sbcXQ }, set: { settings.sbcXQ = $0; model.codecSettingsChanged() })) {
            Text("Standard (about 330 kbps)").tag(false)
            Text("SBC XQ (dual channel, about 500 kbps)").tag(true)
        } label: {
            Text(settings.sbcAdaptive ? "Maximum bitrate" : "Bitrate")
        }
        .pickerStyle(.inline)
    }
}

extension CodecPreset {
    // Bitrate this stream would actually use: by sample-rate family, capped at the limit recorded for these headphones (nominal value when the context is empty); nil for the adaptive tier
    func effectiveKbps(_ context: QualityContext) -> Double? {
        guard !isAdaptive else { return nil }
        let nominal = kbps(atSampleRate: context.rate)
        return context.maxKbps > 0 ? min(nominal, context.maxKbps) : nominal
    }

    // Tiers in the codec's declared order: adaptive, highest, middle…, lowest
    func title(in presets: [CodecPreset], context: QualityContext = QualityContext()) -> String {
        guard let kbps = effectiveKbps(context) else { return String(localized: "Adaptive (best effort)") }
        let value = Format.kbps(kbps)
        let fixed = presets.filter { !$0.isAdaptive }.map(\.identifier)
        if fixed.first == identifier { return String(localized: "Quality · \(value)") }
        if fixed.last == identifier { return String(localized: "Connection · \(value)") }
        return String(localized: "Balanced · \(value)")
    }

    func shortTitle(_ context: QualityContext = QualityContext()) -> String {
        effectiveKbps(context).map(Format.kbps) ?? String(localized: "Adaptive")
    }

    // The highest fixed tier has no room to step down, so on a busy link it drops out instead (GitHub issue #4: LDAC at 909 kbps
    // needed about 928 kbps on air, the link drained at most about 935, and every dip lost audio; Adaptive stayed at that rate
    // most of the time and stepped down briefly)
    func isHighestFixed(in presets: [CodecPreset]) -> Bool {
        !isAdaptive && presets.first(where: { !$0.isAdaptive })?.identifier == identifier
    }
}

// Device context menu: connection mode, preferred codec, clear cache
struct DeviceMenu: View {
    @Environment(AppModel.self) private var model
    let address: String

    var body: some View {
        let record = model.devices.record(address)
        Picker(selection: Binding(get: { record.mode }, set: { model.setMode($0, for: address) })) {
            Text("Automatic").tag(DeviceMode.automatic)
            Text("Always use Blue Bloom").tag(DeviceMode.always)
            Text("Leave to macOS").tag(DeviceMode.system)
        } label: {
            Text("Connection")
        }
        let supported = model.availableCodecs(for: record)
        Picker(selection: Binding(get: { record.availablePreferredCodec }, set: { model.setPreferredCodec($0, for: address) })) {
            Text("Automatic").tag(CodecID?.none)
            ForEach(supported, id: \.self) { codec in
                Text(verbatim: CodecInfo.of(codec).name).tag(CodecID?.some(codec))
            }
        } label: {
            Text("Preferred codec")
        }
        Divider()
        Button("Forget Detected Codecs") { model.devices.forgetCodecs(for: address) }
        Button("Bluetooth Settings…") { model.openBluetoothSettings() }
    }
}
