import SwiftUI

struct MenuView: View {
    @ObservedObject private var awake = AwakeManager.shared
    @ObservedObject private var scheduler = Scheduler.shared
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var bot = TelegramBot.shared
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var lid = LidManager.shared

    @State private var action: PowerAction = .stopAwake
    @State private var customText = ""

    private let presets: [(String, TimeInterval)] = [("15m", 900), ("30m", 1800), ("1h", 3600), ("2h", 7200)]

    var body: some View {
        VStack(spacing: 12) {
            header
            if let remaining = scheduler.remaining, let current = scheduler.action {
                countdown(remaining: remaining, action: current)
            } else {
                timerCard
            }
            if updater.updateAvailable, let latest = updater.latest {
                updateBanner(latest)
            }
            lidToggle
            footer
            if prefs.botEnabled {
                telegramStatus
            }
        }
        .padding(14)
        .frame(width: 360)
        .noFocusRing()
    }

    private var header: some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { awake.toggle() }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(awake.isActive
                              ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.31, green: 0.27, blue: 0.9), Color(red: 0.13, green: 0.83, blue: 0.93)], startPoint: .topLeading, endPoint: .bottomTrailing))
                              : AnyShapeStyle(Color.secondary.opacity(0.18)))
                    Image(systemName: awake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(awake.isActive ? Color.white : Color.secondary)
                }
                .frame(width: 46, height: 46)
                .shadow(color: awake.isActive ? Color.cyan.opacity(0.35) : .clear, radius: 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(awake.isActive ? (awake.linkedApp.map { "Awake for \($0)" } ?? "Staying awake") : "Sleep as usual")
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Text(awake.isActive ? "Sleep & screensaver are blocked" : "Click to keep your Mac awake")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                SwitchKnob(isOn: awake.isActive)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard(cornerRadius: 18)
    }

    private func countdown(remaining: TimeInterval, action: PowerAction) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.accentColor.opacity(0.18), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: scheduler.progress)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: scheduler.progress)
                Image(systemName: action.symbol)
                    .font(.system(size: 17, weight: .medium))
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text(action.countdownTitle).font(.caption).foregroundStyle(.secondary)
                Text(DurationText.format(remaining))
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(action.countdownDetail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            Button("Cancel") { scheduler.cancel() }
                .compatGlassButton()
                .fixedSize()
        }
        .padding(12)
        .glassCard()
    }

    private var timerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Timer", systemImage: "timer")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Menu {
                    ForEach(PowerAction.allCases) { item in
                        Button {
                            action = item
                        } label: {
                            Label(item.title, systemImage: item.symbol)
                        }
                    }
                } label: {
                    Label(action.title, systemImage: action.symbol)
                        .font(.caption)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            HStack(spacing: 6) {
                ForEach(presets, id: \.0) { preset in
                    Button {
                        start(preset.1)
                    } label: {
                        Text(preset.0)
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .compatGlassButton()
                }
            }
            HStack(spacing: 6) {
                TextField("", text: $customText, prompt: Text("Custom: 45m, 1h30m, 2:15"))
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                    .onSubmit(startCustom)
                Button(action: startCustom) {
                    Image(systemName: "play.fill")
                }
                .compatGlassButton()
                .disabled(DurationText.parse(customText) == nil)
            }
        }
        .padding(14)
        .glassCard()
    }

    private func updateBanner(_ latest: Updater.Release) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 0) {
                Text("Update available").font(.system(size: 12, weight: .semibold))
                Text("Version \(latest.version)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if updater.phase == .downloading {
                ProgressView().controlSize(.small)
            } else {
                Button("Update") { updater.install() }
                    .compatGlassButton(prominent: true)
            }
        }
        .padding(10)
        .glassCard()
    }

    @ViewBuilder
    private var telegramStatus: some View {
        switch bot.state {
        case .running(let name):
            Label("Connected to Telegram as \(name)", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        case .connecting:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Connecting to Telegram…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 4)
        case .failed(let message):
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Telegram connection lost")
                        .font(.system(size: 12, weight: .semibold))
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Retry") { bot.start() }
                    .compatGlassButton()
            }
            .padding(10)
            .glassCard()
        case .stopped:
            EmptyView()
        }
    }

    private var lidToggle: some View {
        VStack(spacing: 0) {
            lidMainRow
            if prefs.lidAwakeOnPower {
                Divider().padding(.horizontal, 10)
                lidBatteryRow
            }
        }
        .glassCard()
    }

    private var lidBatteryRow: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { lid.setOnBattery(!prefs.lidOnBattery) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "battery.75percent")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(prefs.lidOnBattery ? Color.accentColor : Color.secondary)
                        .frame(width: 28)
                    Text("Also on battery")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if prefs.lidOnBattery {
                Button("Apps…") {
                    StatusItem.shared.close()
                    SettingsRouter.shared.tab = .general
                    SettingsWindow.show()
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(Color.accentColor)
                .help("Choose which apps keep running on battery with the lid closed")
            }
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { lid.setOnBattery(!prefs.lidOnBattery) }
            } label: {
                SwitchKnob(isOn: prefs.lidOnBattery, width: 32, height: 18)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Also on battery")
        }
        .padding(10)
        .help("Keeps the Mac running with the lid closed without the charger. Below \(LidManager.batteryFloor)% it goes to sleep.")
    }

    private var lidMainRow: some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { lid.setEnabled(!prefs.lidAwakeOnPower) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(lid.sleepDisabled ? Color.accentColor : Color.secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Keep running with lid closed")
                        .font(.system(size: 12, weight: .semibold))
                    Text(lidSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                SwitchKnob(isOn: prefs.lidAwakeOnPower, width: 32, height: 18)
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("The Mac won't sleep when you close the lid, so the terminal, downloads and everything else keep running. This works while the charger is connected, and on battery only if you turn on Also on battery.")
    }

    private var lidSubtitle: String {
        if !prefs.lidAwakeOnPower {
            return prefs.lidOnBattery ? "Off · works on charger and battery" : "Off · works only while charging"
        }
        if prefs.lidOnBattery {
            if lid.batteryLow { return "Battery low · closing the lid puts the Mac to sleep" }
            return lid.sleepDisabled ? "On · charger and battery, sleeps at \(LidManager.batteryFloor)%" : "Not active · turn it off and on again"
        }
        return lid.sleepDisabled ? "On while charging · sleeps on battery" : "On battery now · starts when you plug in"
    }

    private var footer: some View {
        HStack {
            Button {
                StatusItem.shared.close()
                SettingsWindow.show()
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
            .compatGlassButton()
            Spacer()
            Text("v\(updater.currentVersion)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power")
            }
            .compatGlassButton()
            .keyboardShortcut("q")
        }
    }

    private func start(_ interval: TimeInterval) {
        awake.enable()
        scheduler.schedule(action, after: interval)
    }

    private func startCustom() {
        guard let interval = DurationText.parse(customText) else { return }
        start(interval)
        customText = ""
    }
}

struct SwitchKnob: View {
    let isOn: Bool
    var width: CGFloat = 38
    var height: CGFloat = 22

    var body: some View {
        Capsule()
            .fill(isOn ? Color.accentColor : Color.secondary.opacity(0.3))
            .frame(width: width, height: height)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(.white).padding(2).shadow(radius: 1)
            }
    }
}

extension View {
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 14) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    @ViewBuilder
    func compatGlassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
    }
}
