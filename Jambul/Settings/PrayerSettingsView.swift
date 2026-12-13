import SwiftUI

struct PrayerSettingsView: View {
    @Bindable var preferences: Preferences
    let activity: PrayerActivity?
    @State private var changingCity = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $preferences.prayer.enabled) {
                    SettingsLabel("Prayer times", symbol: PrayerActivity.symbol,
                                  detail: Text("Show a Prayer tab and a short reminder at each prayer time."))
                }
                Text("When on, Jambul contacts EQuran.id for the area list and monthly prayer times. EQuran.id sees your IP address, the area you choose and the month requested. Schedules are saved on this Mac. No Location Services access is needed.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link("Bimas Islam via EQuran.id", destination: URL(string: "https://equran.id/apidev/shalat")!)
            }
            if preferences.prayer.enabled, let activity {
                Section("Location") {
                    if let region = preferences.prayer.region {
                        LabeledContent {
                            Button(changingCity ? "Cancel" : "Change…") { changingCity.toggle() }
                        } label: {
                            Text(region.city)
                            Text("\(region.province) · \(region.zone.label)")
                        }
                        if activity.needsRegion {
                            Text("This area is unavailable. Choose a city or regency again.").foregroundStyle(.orange)
                        } else if !activity.isLoading && activity.today.isEmpty {
                            LabeledContent("Schedule unavailable") { Button("Retry", action: activity.refresh) }
                        }
                    }
                    if preferences.prayer.region == nil || changingCity {
                        PrayerLocationPicker(store: activity.store) { region in
                            let reselected = preferences.prayer.region == region
                            preferences.prayer.region = region
                            if reselected { activity.configure(preferences.prayer.settings, reselected: true) }
                            changingCity = false
                        }
                    }
                }
            }
            if preferences.prayer.enabled, preferences.prayer.region != nil, !changingCity {
                Section("Reminders") {
                    Picker("Countdown", selection: $preferences.prayer.countdown) {
                        Text("Off").tag(PrayerActivity.Settings.Countdown.off)
                        Text("5 min").tag(PrayerActivity.Settings.Countdown.five)
                        Text("10 min").tag(PrayerActivity.Settings.Countdown.ten)
                        Text("15 min").tag(PrayerActivity.Settings.Countdown.fifteen)
                    }
                    .pickerStyle(.segmented)
                    Toggle(isOn: $preferences.prayer.fasting) {
                        SettingsLabel("Fasting", symbol: "sun.horizon",
                                      detail: Text("Add Imsak and mark Maghrib as Iftar."))
                    }
                    Toggle("Play a sound at prayer times", isOn: $preferences.prayer.sound)
                }
            }
        }
        .onChange(of: preferences.prayer.enabled) { changingCity = false }
        .formStyle(.grouped)
        .frame(width: SettingsLayout.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The search stays local. Only the chosen province goes to the directory endpoint.
private struct PrayerLocationPicker: View {
    let store: PrayerStore
    let choose: (PrayerRegion) -> Void
    @State private var province: String?
    @State private var query = ""
    @State private var names: [String] = []
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let province {
                Button { changeProvince(nil) } label: { Label(province, systemImage: "chevron.left") }
                    .buttonStyle(.link)
            }
            TextField(province == nil ? "Find a province" : "Find a city or regency", text: $query)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if failed {
                        Text("Couldn’t load locations.")
                        Button("Retry") { attempt += 1 }
                    } else if names.isEmpty {
                        Text("Loading locations…").foregroundStyle(.secondary)
                    } else {
                        let matches = names.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
                        if matches.isEmpty { Text("No matches").foregroundStyle(.secondary) }
                        ForEach(matches, id: \.self) { name in
                            Button {
                                if let province, let region = PrayerRegion(province: province, city: name) {
                                    choose(region)
                                } else {
                                    changeProvince(name)
                                }
                            } label: {
                                HStack {
                                    Text(name)
                                    Spacer()
                                    Image(systemName: province == nil ? "chevron.right" : "plus.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                                .padding(.trailing, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(height: 104)
        }
        .task(id: attempt) {
            failed = false
            do {
                let result = try await store.places(in: province)
                guard !Task.isCancelled else { return }
                names = result
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private func changeProvince(_ name: String?) {
        province = name
        names = []
        query = ""
        attempt += 1
    }
}
