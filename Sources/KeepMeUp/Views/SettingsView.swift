import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let size = NSSize(width: 480, height: 600)
            let hosting = NSHostingView(rootView: SettingsView())
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.sizingOptions = []
            let newWindow = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            newWindow.title = "KeepMeUp Settings"
            newWindow.titlebarAppearsTransparent = true
            newWindow.isMovableByWindowBackground = true
            newWindow.isReleasedWhenClosed = false
            let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
            effect.material = .popover
            effect.blendingMode = .behindWindow
            effect.state = .active
            hosting.frame = effect.bounds
            hosting.autoresizingMask = [.width, .height]
            effect.addSubview(hosting)
            newWindow.isOpaque = false
            newWindow.backgroundColor = .clear
            newWindow.contentView = effect
            newWindow.center()
            window = newWindow
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

final class SettingsRouter: ObservableObject {
    static let shared = SettingsRouter()
    @Published var tab: SettingsView.Tab = .general
}

struct SettingsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case general = "General"
        case telegram = "Telegram"
        case commands = "Commands"
        case about = "About"
        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .general: return "gearshape.fill"
            case .telegram: return "paperplane.fill"
            case .commands: return "terminal.fill"
            case .about: return "info.circle.fill"
            }
        }
    }

    @ObservedObject private var router = SettingsRouter.shared

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                Group {
                    switch router.tab {
                    case .general: GeneralSettingsView()
                    case .telegram: TelegramSettingsView()
                    case .commands: CommandsSettingsView()
                    case .about: ScrollView { AboutView().padding(.bottom, 70) }
                    }
                }
                .id(router.tab)
                .transition(.opacity.combined(with: .offset(y: 8)))
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)

                FloatingTabs(selection: $router.tab)
                    .padding(.bottom, 16)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .noFocusRing()
    }
}

struct FloatingTabs: View {
    @Binding var selection: SettingsView.Tab
    @Namespace private var namespace
    @State private var hovered: SettingsView.Tab?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsView.Tab.allCases) { tab in
                let selected = tab == selection
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { selection = tab }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 11, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                    }
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background {
                        if selected {
                            Capsule()
                                .fill(Color.primary.opacity(0.14))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                                .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                                .matchedGeometryEffect(id: "pill", in: namespace)
                        } else if hovered == tab {
                            Capsule().fill(Color.primary.opacity(0.05))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { inside in hovered = inside ? tab : (hovered == tab ? nil : hovered) }
            }
        }
        .padding(4)
        .floatingBar()
    }
}

extension View {
    @ViewBuilder
    func tabBarClearance() -> some View {
        if #available(macOS 14.0, *) {
            contentMargins(.bottom, 64, for: .scrollContent)
        } else {
            safeAreaInset(edge: .bottom) { Color.clear.frame(height: 64) }
        }
    }

    @ViewBuilder
    func floatingBar() -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: .capsule)
        } else {
            background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        }
    }
}

struct GeneralSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var lid = LidManager.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Launch KeepMeUp at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { value in
                        do {
                            if value {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Toggle("Resume keeping awake after relaunch", isOn: $prefs.restoreOnLaunch)
            } footer: {
                Text("While active, KeepMeUp blocks display sleep, the screensaver and idle system sleep, no matter what Energy or Lock Screen settings say.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                Toggle("Keep running with the lid closed while charging", isOn: Binding(
                    get: { prefs.lidAwakeOnPower },
                    set: { lid.setEnabled($0) }
                ))
                if prefs.lidAwakeOnPower {
                    Toggle("Also on battery", isOn: Binding(
                        get: { prefs.lidOnBattery },
                        set: { lid.setOnBattery($0) }
                    ))
                    Label(lid.sleepDisabled ? "On now: you can close the lid and apps keep running"
                          : lid.batteryLow && prefs.lidOnBattery ? "Battery low: the Mac sleeps when you close the lid"
                          : "Starts when you plug in the charger",
                          systemImage: lid.sleepDisabled ? "checkmark.circle.fill" : "powerplug")
                        .font(.caption)
                        .foregroundStyle(lid.sleepDisabled ? Color.green : Color.secondary)
                }
                if let error = lid.lastError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                if lid.helperInstalled && !prefs.lidAwakeOnPower {
                    Button("Remove lid permission") { lid.removeHelper() }
                }
            } header: {
                Text("Closed lid")
            } footer: {
                Text("While this is active the Mac doesn't sleep at all, so the terminal, downloads and anything else keep running after you close the lid. On battery it sleeps as usual, unless you turn on Also on battery. Then it runs until the battery drops to \(LidManager.batteryFloor)%. A closed Mac that's running gets warm, so don't leave it in a bag. Setup asks for your password once.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if prefs.lidAwakeOnPower && prefs.lidOnBattery {
                LidAppsSection()
            }

            Section {
                Toggle("Low battery warning", isOn: $prefs.batteryAlerts)
                Toggle("Power adapter connected or unplugged", isOn: $prefs.powerAlerts)
                Toggle("“Mac is online” after launch", isOn: $prefs.onlineAlert)
            } header: {
                Text("Telegram alerts")
            } footer: {
                Text("When on, your paired chat gets a message for these events. They need Telegram control turned on.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .tabBarClearance()
    }
}

struct LidAppsSection: View {
    private struct Entry: Identifiable {
        let id: String
        let name: String
        let icon: NSImage?
    }

    @ObservedObject private var prefs = Preferences.shared
    @StateObject private var usage = AppUsage()
    @State private var entries: [Entry] = []
    private let ticker = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    private var suggested: [Entry] {
        entries
            .filter { entry in
                usage.isHeavy(entry.id)
                    && !AppPauser.defaultKeepApps.contains(entry.id)
                    && (!prefs.lidPauseApps || prefs.lidKeepApps.contains(entry.id))
            }
            .sorted { (usage.percent[$0.id] ?? 0) > (usage.percent[$1.id] ?? 0) }
    }

    private func pauseSuggested() {
        let ids = Set(suggested.map(\.id))
        if !prefs.lidPauseApps {
            let others = entries.map(\.id).filter { !prefs.lidKeepApps.contains($0) }
            prefs.lidKeepApps += others
        }
        prefs.lidKeepApps.removeAll { ids.contains($0) }
        prefs.lidPauseApps = true
    }

    private var suggestion: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "bolt.batteryblock.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Using a lot of battery now")
                Text(suggested.map { "\($0.name) (\(Int((usage.percent[$0.id] ?? 0).rounded()))% CPU)" }.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(suggested.count == 1 ? "Pause It" : "Pause These", action: pauseSuggested)
                .help("Pause only when the lid is closed on battery. Your other open apps keep the setting they have now.")
        }
    }

    var body: some View {
        Section {
            if !suggested.isEmpty { suggestion }
            Toggle("Pause other apps to save battery", isOn: $prefs.lidPauseApps)
            if prefs.lidPauseApps {
                ForEach(entries) { entry in
                    Toggle(isOn: Binding(
                        get: { prefs.lidKeepApps.contains(entry.id) },
                        set: { keep in
                            prefs.lidKeepApps.removeAll { $0 == entry.id }
                            if keep { prefs.lidKeepApps.append(entry.id) }
                        }
                    )) {
                        HStack(spacing: 8) {
                            if let icon = entry.icon {
                                Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                            }
                            Text(entry.name)
                            if usage.isHeavy(entry.id) {
                                Text("\(Int((usage.percent[entry.id] ?? 0).rounded()))% CPU")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
                Button("Add App…", action: addApp)
            }
        } header: {
            Text("Apps with the lid closed on battery")
        } footer: {
            Text("Apps that are on keep running. The others are paused 3 seconds after you close the lid and continue when you open it, plug in the charger or connect a display. Paused apps can't download, play or stay connected. Keep your VPN app on if you need it. Menu bar and system apps are never paused. Suggestions are based on CPU use while this window is open.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear {
            reload()
            usage.reset()
            usage.sample()
        }
        .onReceive(ticker) { _ in usage.sample() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in reload() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in reload() }
    }

    private func reload() {
        var found: [String: Entry] = [:]
        for app in AppPauser.pausableApps() {
            guard let id = app.bundleIdentifier else { continue }
            found[id] = Entry(id: id, name: app.localizedName ?? id, icon: app.icon)
        }
        for id in prefs.lidKeepApps where found[id] == nil {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            found[id] = Entry(id: id, name: FileManager.default.displayName(atPath: url.path), icon: NSWorkspace.shared.icon(forFile: url.path))
        }
        entries = found.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Keep Running"
        guard panel.runModal() == .OK else { return }
        for id in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !prefs.lidKeepApps.contains(id) {
            prefs.lidKeepApps.append(id)
        }
        reload()
    }
}

struct TelegramSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var bot = TelegramBot.shared
    @State private var token = TokenStore.read()
    @State private var newChatID = ""
    @State private var revealToken = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Bot token")
                    HStack(spacing: 6) {
                        Group {
                            if revealToken {
                                TextField("", text: $token, prompt: Text("123456789:AAH…"))
                            } else {
                                SecureField("", text: $token, prompt: Text("123456789:AAH…"))
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .labelsHidden()
                        Button {
                            revealToken.toggle()
                        } label: {
                            Image(systemName: revealToken ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.borderless)
                        .help(revealToken ? "Hide token" : "Show token")
                    }
                    Text("Create a bot with [@BotFather](https://t.me/BotFather) and paste its token here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Toggle("Enable Telegram control", isOn: $prefs.botEnabled)
                        .onChange(of: prefs.botEnabled) { enabled in
                            enabled ? saveAndStart() : bot.stop()
                        }
                    Spacer()
                    Button("Save & Connect") { saveAndStart() }
                        .disabled(token.isEmpty)
                }
                statusLine
                if bot.isRunning {
                    HStack(spacing: 10) {
                        Image(systemName: "switch.2")
                            .foregroundStyle(Color.accentColor)
                        Text("Your bot is connected. Choose which commands your chats can use in the Commands tab.")
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button("Open Commands") { SettingsRouter.shared.tab = .commands }
                            .controlSize(.small)
                    }
                }
            }

            if prefs.allowedChats.isEmpty {
                Section("Get started") {
                    onboarding
                }
            }

            Section {
                if prefs.allowedChats.isEmpty {
                    Text("No chats yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(prefs.allowedChats) { chat in
                    ChatRow(chat: chat) {
                        prefs.allowedChats.removeAll { $0.id == chat.id }
                        bot.refreshCommands()
                    }
                }
                HStack {
                    TextField("", text: $newChatID, prompt: Text("Chat ID, e.g. 123456789"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .onSubmit(addChat)
                    Button("Add", action: addChat)
                        .disabled(parsedChatID == nil)
                }
            } header: {
                Text("Allowed chats")
            }

            if !prefs.allowedChats.isEmpty {
                Section {
                    pairAnother
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .tabBarClearance()
    }

    private var parsedChatID: Int64? {
        Int64(newChatID.trimmingCharacters(in: .whitespaces))
    }

    private func addChat() {
        guard let id = parsedChatID else { return }
        if !prefs.isAllowed(id) {
            prefs.upsert(ChatInfo(id: id, type: id > 0 ? "private" : "unknown"))
            bot.lookUp(id)
            bot.refreshCommands()
        }
        newChatID = ""
    }

    @ViewBuilder
    private var onboarding: some View {
        let hasToken = !TokenStore.read().isEmpty
        let running = bot.isRunning
        StepRow(number: 1, done: hasToken && running, title: "Connect your bot", detail: "Paste the token above, turn on Telegram control and click Save & Connect.")
        StepRow(number: 2, done: false, active: running && !bot.awaitingApproval, title: "Start the bot in Telegram", detail: running ? "Open \(bot.botUsername.map { "@\($0)" } ?? "your bot") and tap Start." : "Available once the bot is connected.") {
            if running, let username = bot.botUsername, let url = URL(string: "https://t.me/\(username)?start=pair") {
                Link(destination: url) {
                    Label("Open in Telegram", systemImage: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        StepRow(number: 3, done: false, active: bot.awaitingApproval, title: "Approve on this Mac", detail: bot.awaitingApproval ? "Click Allow in the KeepMeUp window that just appeared." : "KeepMeUp will ask you to allow the chat. Then the bot sends you the list of commands.")
    }

    @ViewBuilder
    private var pairAnother: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let until = bot.pairingOpenUntil, until > Date() {
                    Label("Pairing is open — send /start from the new chat", systemImage: "antenna.radiowaves.left.and.right")
                        .foregroundStyle(.green)
                    Spacer()
                    Button("Close") { bot.closePairing() }
                } else {
                    Button {
                        bot.openPairing()
                    } label: {
                        Label("Pair another chat", systemImage: "plus.circle")
                    }
                }
            }
            Text("After your first chat is paired, KeepMeUp stops accepting new /start requests so strangers who find your bot can't ask for access. This opens pairing for 5 minutes. To add a group, add the bot to it and send /pair there.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch bot.state {
        case .stopped:
            Label("Stopped", systemImage: "circle").foregroundStyle(.secondary)
        case .connecting:
            Label("Connecting…", systemImage: "circle.dotted").foregroundStyle(.orange)
        case .running(let name):
            Label("Running as \(name)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
    }

    private func saveAndStart() {
        TokenStore.save(token)
        if prefs.botEnabled { bot.start() }
    }
}

struct ChatRow: View {
    let chat: ChatInfo
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: chat.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(color))
            VStack(alignment: .leading, spacing: 2) {
                Text(chat.title.isEmpty ? "Chat \(chat.id)" : chat.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(role: .destructive, action: onRemove) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Remove this chat")
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        [chat.username.map { "@\($0)" }, chat.kind, String(chat.id)].compactMap { $0 }.joined(separator: " · ")
    }

    private var color: Color {
        switch chat.type {
        case "private": return .blue
        case "group", "supergroup": return .green
        case "channel": return .orange
        default: return .gray
        }
    }
}

struct StepRow<Accessory: View>: View {
    let number: Int
    let done: Bool
    var active: Bool = false
    let title: String
    let detail: String
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(done ? Color.green : (active ? Color.accentColor : Color.secondary.opacity(0.25)))
                if done {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                } else {
                    Text("\(number)").font(.system(size: 12, weight: .bold)).foregroundStyle(active ? .white : .primary)
                }
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                accessory()
            }
            Spacer(minLength: 0)
        }
    }
}

extension StepRow where Accessory == EmptyView {
    init(number: Int, done: Bool, active: Bool = false, title: String, detail: String) {
        self.init(number: number, done: done, active: active, title: title, detail: detail) { EmptyView() }
    }
}

struct PermissionRow: View {
    let permission: AppPermission
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: permission.symbol)
                .frame(width: 20)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(permission.title).font(.system(size: 12.5, weight: .medium))
                Text(permission.detail).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            let state = permissions.state(permission)
            if state == .granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .labelStyle(.titleAndIcon)
            } else {
                Button(state == .denied ? "Open Settings" : "Grant") {
                    permissions.request(permission)
                }
                .controlSize(.small)
            }
        }
    }
}

struct CommandsSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        Form {
            Section {
                ForEach(AppPermission.allCases) { PermissionRow(permission: $0) }
            } header: {
                Label("Permissions", systemImage: "hand.raised")
            } footer: {
                Text("Grant what the commands you use need. macOS asks you to confirm each one, then adds KeepMeUp to that list in System Settings → Privacy & Security.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Text("Choose what your paired chats can do. Turned-off commands disappear from the bot menu and are refused. Commands marked with a shield can see your screen, read files or run code on this Mac, so turning one on asks for your password or Touch ID.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(BotCommand.Group.allCases) { group in
                Section {
                    ForEach(BotCommand.allCases.filter { $0.group == group }) { command in
                        Toggle(isOn: Binding(
                            get: { prefs.isEnabled(command) },
                            set: { value in
                                guard value, command.isSensitive else {
                                    prefs.setEnabled(command, value)
                                    TelegramBot.shared.refreshCommands()
                                    return
                                }
                                Authenticator.confirm("turn on /\(command.rawValue) for your Telegram chats") { approved in
                                    guard approved else { return }
                                    prefs.setEnabled(command, true)
                                    TelegramBot.shared.refreshCommands()
                                }
                            }
                        )) {
                            HStack(spacing: 6) {
                                Text(command.usage).font(.system(.body, design: .monospaced))
                                if command.isSensitive {
                                    Image(systemName: "checkmark.shield")
                                        .foregroundStyle(.orange)
                                        .help("Sensitive")
                                }
                            }
                            Text(command.summary)
                        }
                    }
                } header: {
                    Label(group.rawValue, systemImage: group.symbol)
                }
            }
            Section {
                TextField("Folder", text: $prefs.claudeFolder, prompt: Text("~/Documents/GitHub/project"))
                Picker("Claude may", selection: $prefs.claudeAccess) {
                    ForEach(ClaudeRemote.Access.allCases) { Text($0.title).tag($0.rawValue) }
                }
            } header: {
                Label("Claude Code from Telegram", systemImage: "sparkles")
            } footer: {
                Text("/claude runs Claude Code in this folder and sends the answer to your chat, and each /claude continues the same conversation until /claudenew. With “Read and answer only”, Claude can't change files or run commands. To drive a Claude session that's already open in Terminal, use /tabs, /tab, /type and /pick instead.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .tabBarClearance()
        .frame(height: 560)
        .onAppear { Permissions.shared.refresh() }
    }
}

struct AboutView: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 144, height: 144)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)

            VStack(spacing: 6) {
                Text("KeepMeUp")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Version \(updater.currentVersion)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }

            Text("A free, open-source menu bar app that keeps your Mac awake for as long as you need: with timers, with the lid closed while charging, and from your phone over Telegram. No accounts, no servers, no tracking.")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)

            HStack(spacing: 10) {
                Button {
                    NSWorkspace.shared.open(URL(string: "https://amirhp.com")!)
                } label: {
                    Label("AmirhpCom", systemImage: "person.crop.circle")
                }
                .compatGlassButton()
                Button {
                    NSWorkspace.shared.open(URL(string: "https://github.com/amirhp-com/KeepMeUp")!)
                } label: {
                    Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .compatGlassButton()
            }
            .controlSize(.large)
            .noFocusRing()

            UpdatePanel()
                .padding(.vertical, 14)
                .padding(.horizontal, 24)
                .frame(maxWidth: 320)
                .glassCard()

            ChangelogCard()

            HStack(spacing: 4) {
                Text("© 2026")
                Link("AmirhpCom", destination: URL(string: "https://amirhp.com")!)
                Text("· Released under the MIT License.")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .noFocusRing()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 24)
    }
}

struct ChangelogCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("What's new", systemImage: "sparkles")
                .font(.system(size: 15, weight: .semibold))
            ForEach(Changelog.entries) { entry in
                VStack(alignment: .leading, spacing: 5) {
                    Text("Version \(entry.version)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(entry.items, id: \.self) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                            Text(item)
                                .font(.system(size: 13))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard()
    }
}

struct UpdatePanel: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        VStack(spacing: 8) {
            switch updater.phase {
            case .available:
                if let latest = updater.latest {
                    Text("Version \(latest.version) is available").font(.headline)
                    HStack {
                        Button("Update & Relaunch") { updater.install() }
                            .buttonStyle(.borderedProminent)
                        Button("Release Notes") { NSWorkspace.shared.open(latest.page) }
                    }
                }
            case .downloading:
                ProgressView().controlSize(.small)
                Text("Downloading the update…").font(.caption).foregroundStyle(.secondary)
            case .checking:
                ProgressView().controlSize(.small)
            case .upToDate:
                Label("You're up to date", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.green)
                Button("Check Again") { updater.check() }
            case .failed(let message):
                Text(message).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
                Button("Try Again") { updater.check() }
            case .idle:
                Button("Check for Updates") { updater.check() }
            }
            Toggle("Check for updates automatically", isOn: $updater.autoCheck)
                .toggleStyle(.checkbox)
                .font(.caption)
        }
    }
}

extension View {
    @ViewBuilder
    func noFocusRing() -> some View {
        if #available(macOS 14.0, *) {
            focusEffectDisabled()
        } else {
            self
        }
    }
}
