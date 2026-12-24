import SwiftUI

struct LidAppsView: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var usage = AppUsage.shared

    private let rowHeight: CGFloat = 28
    private let visibleRows = 6

    private var suggested: [AppUsage.Entry] {
        usage.entries
            .filter { entry in
                usage.isHeavy(entry.id)
                    && !AppPauser.defaultKeepApps.contains(entry.id)
                    && (!prefs.lidPauseApps || keeps(entry))
            }
            .sorted { (usage.percent[$0.id] ?? 0) > (usage.percent[$1.id] ?? 0) }
    }

    private func keeps(_ entry: AppUsage.Entry) -> Bool { prefs.lidKeepApps.contains(entry.id) }

    private func cpuText(_ entry: AppUsage.Entry) -> String { "\(Int((usage.percent[entry.id] ?? 0).rounded()))% CPU" }

    private func toggle(_ entry: AppUsage.Entry) {
        if keeps(entry) {
            prefs.lidKeepApps.removeAll { $0 == entry.id }
        } else {
            prefs.lidKeepApps.append(entry.id)
        }
    }

    private func pauseSuggested() {
        let ids = Set(suggested.map(\.id))
        if !prefs.lidPauseApps {
            prefs.lidKeepApps += usage.entries.filter { !keeps($0) }.map(\.id)
        }
        prefs.lidKeepApps.removeAll { ids.contains($0) }
        prefs.lidPauseApps = true
    }

    private var subtitle: String {
        guard prefs.lidPauseApps else { return "Off · every app keeps running" }
        let count = usage.entries.filter { !keeps($0) }.count
        return count == 1 ? "1 app pauses when you close the lid" : "\(count) apps pause when you close the lid"
    }

    var body: some View {
        VStack(spacing: 0) {
            pauseRow
            if !suggested.isEmpty { suggestion }
            if prefs.lidPauseApps { appList }
        }
    }

    private var pauseRow: some View {
        Button {
            prefs.lidPauseApps.toggle()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "pause.circle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(prefs.lidPauseApps ? Color.accentColor : Color.secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Pause apps on battery")
                        .font(.system(size: 12, weight: .medium))
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                SwitchKnob(isOn: prefs.lidPauseApps, width: 32, height: 18)
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Paused apps use no CPU, and can't download, play or stay connected. They continue when you open the lid, plug in the charger or use an external display. If that display is off or nobody touches the Mac for 5 minutes, apps pause again, unless a video is playing. Menu bar and system apps are never paused.")
    }

    private var suggestion: some View {
        HStack(spacing: 10) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.orange)
                .frame(width: 28)
            Text("Using a lot of battery: " + suggested.map { "\($0.name) (\(cpuText($0)))" }.joined(separator: ", "))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(suggested.count == 1 ? "Pause It" : "Pause These", action: pauseSuggested)
                .controlSize(.small)
                .compatGlassButton()
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private var appList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(usage.entries) { entry in appRow(entry) }
            }
        }
        .frame(height: CGFloat(min(usage.entries.count, visibleRows)) * rowHeight)
        .padding(.bottom, 8)
    }

    private func appRow(_ entry: AppUsage.Entry) -> some View {
        Button {
            toggle(entry)
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let icon = entry.icon {
                        Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                    }
                }
                .frame(width: 28)
                .opacity(keeps(entry) ? 1 : 0.55)
                Text(entry.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                if usage.isHeavy(entry.id) {
                    Text(cpuText(entry))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Label(keeps(entry) ? "Keeps running" : "Pauses", systemImage: keeps(entry) ? "play.fill" : "pause.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(keeps(entry) ? Color.green : Color.orange)
            }
            .padding(.horizontal, 10)
            .frame(height: rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(keeps(entry) ? "Click to pause it when the lid is closed on battery" : "Click to keep it running")
    }
}
