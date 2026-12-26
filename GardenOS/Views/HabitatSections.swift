import SwiftUI
import SwiftData

/// The grow-light part of a seedling habitat's panel: which switch, on/off now, what the seedlings need, and the daily schedule.
struct HabitatSections: View {
    @Environment(HASync.self) private var haSync
    @Environment(\.modelContext) private var context
    @Bindable var habitat: Obstruction
    @Query(sort: \SeedTray.dateSown, order: .reverse) private var allTrays: [SeedTray]

    @State private var switches: [HASync.SwitchInfo] = []
    @State private var isOn: Bool?
    @State private var busy = false
    @State private var problem: String?
    @State private var said: String?

    private var entity: String { habitat.lightEntity ?? "" }
    private var advice: GrowLightAdvisor.Advice { GrowLightAdvisor.advice(for: habitat.trays) }
    private var onMinute: Int { habitat.lightOnMinute ?? GrowLightAdvisor.defaultOnMinute }
    private var hours: Double { habitat.lightHours ?? (advice.hours > 0 ? advice.hours : 16) }
    private var loose: [SeedTray] { allTrays.filter { $0.isGrowing && $0.habitat == nil } }
    private var changed: Bool { habitat.lightScheduleOn != onMinute || habitat.lightScheduleHours != hours }

    var body: some View {
        Section {
            if habitat.growingTrays.isEmpty { Text("No seedlings or cuttings here yet.").foregroundStyle(.secondary) }
            ForEach(habitat.growingTrays) { t in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.displayName)
                        Text(t.isCutting ? t.statusLine : "\(t.count) cells or pots · \(t.daysOld) days old").font(.caption).foregroundStyle(.secondary)
                        if let c = t.crop { TraitTags(traits: .of(c), compact: true) }
                    }
                    Spacer()
                    Button("Take Out") { t.habitat = nil; try? context.save() }.controlSize(.small).help("These seedlings are no longer in this habitat")
                }
            }
            if !loose.isEmpty {
                Menu("Add Seedlings Already Started") {
                    ForEach(loose) { t in Button("\(t.displayName), sown \(t.dateSown.formatted(.dateTime.month().day()))") { t.habitat = habitat; try? context.save() } }
                }
            }
        } header: {
            Text("Seedlings in this habitat")
        } footer: {
            Text("New ones are added from Plant → Start Seeds Inside.")
        }

        Section {
            if !switches.isEmpty {
                Picker("Switch in Home Assistant", selection: Binding(get: { entity }, set: { habitat.lightEntity = $0.isEmpty ? nil : $0; Task { await refresh() } })) {
                    Text("None chosen").tag("")
                    ForEach(switches) { s in Text("\(s.name) (\(s.id))").tag(s.id) }
                    if !entity.isEmpty, !switches.contains(where: { $0.id == entity }) { Text(entity).tag(entity) }
                }
            }
            TextField("Entity id", text: Binding(get: { entity }, set: { habitat.lightEntity = $0.isEmpty ? nil : $0 }), prompt: Text("switch.grow_light"))
                .help("The smart plug or switch the grow light is plugged into, as Home Assistant names it")
            if !haSync.isUp {
                Text("Home Assistant isn't connected, so the light can't be switched or scheduled from here right now.").font(.callout).foregroundStyle(.orange)
            } else if !entity.isEmpty {
                HStack {
                    Label(isOn == nil ? "Home Assistant doesn't know this switch" : isOn == true ? "The light is on" : "The light is off",
                          systemImage: isOn == true ? "lightbulb.fill" : "lightbulb").foregroundStyle(isOn == true ? .yellow : .secondary)
                    Spacer()
                    Button(isOn == true ? "Turn Off" : "Turn On") { Task { await flip(!(isOn ?? false)) } }.disabled(busy || isOn == nil)
                }
            }
        } header: {
            Text("Grow light")
        } footer: {
            Text("Plug the grow light into a smart plug that Home Assistant can switch, then choose that plug here.")
        }

        Section {
            Label(advice.headline, systemImage: "sun.max.fill").font(.headline)
            Text(advice.why).font(.callout).fixedSize(horizontal: false, vertical: true)
            ForEach(advice.tips, id: \.self) { tip in
                Text("• " + tip).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("What these seedlings need")
        }

        Section {
            DatePicker("Comes on at", selection: Binding(
                get: { Calendar.current.date(bySettingHour: onMinute / 60, minute: onMinute % 60, second: 0, of: .now) ?? .now },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); habitat.lightOnMinute = (c.hour ?? 6) * 60 + (c.minute ?? 0) }),
                displayedComponents: .hourAndMinute)
            Stepper("Stays on \(hours.formatted()) hours", value: Binding(get: { hours }, set: { habitat.lightHours = $0 }), in: 1...18, step: 1)
            LabeledContent("So it runs", value: GrowLightAdvisor.span(on: onMinute, hours: hours))
            if advice.hours > 0, hours != advice.hours {
                Button("Use the Advised \(Int(advice.hours)) Hours") { habitat.lightHours = advice.hours }
            }
            if let saved = habitat.savedScheduleText {
                Label("In Home Assistant now: \(saved)", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
            } else {
                Label("No schedule is set in Home Assistant yet.", systemImage: "circle.dashed").foregroundStyle(.secondary).font(.callout)
            }
            HStack {
                Button(habitat.lightScheduleOn == nil ? "Set This Schedule" : "Change the Schedule") { Task { await saveSchedule() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || entity.isEmpty || !haSync.isUp || !changed)
                    .help("Save this daily schedule into Home Assistant. It keeps running when this Mac is asleep")
                if habitat.lightScheduleOn != nil {
                    Button("Remove the Schedule") { Task { await removeSchedule() } }.disabled(busy || !haSync.isUp)
                }
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            if let said { Text(said).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        } header: {
            Text("Daily schedule")
        } footer: {
            Text("The schedule is saved inside Home Assistant as an automation named “Garden OS: \(habitat.name) grow light”, so the light keeps its hours whether or not Garden OS is open.")
        }
        .task(id: haSync.isUp) { await refresh() }
    }

    private func refresh() async {
        guard haSync.isUp else { return }
        if switches.isEmpty { switches = (try? await haSync.lightSwitches()) ?? [] }
        isOn = entity.isEmpty ? nil : (try? await haSync.isOn(entity)) ?? nil
    }

    private func flip(_ on: Bool) async {
        busy = true; problem = nil; said = nil
        defer { busy = false }
        do {
            try await haSync.setValve(entity, on: on)
            try? await Task.sleep(for: .milliseconds(700))
            await refresh()
        } catch { problem = "Couldn't switch the light: \(error.localizedDescription)" }
    }

    private func saveSchedule() async {
        busy = true; problem = nil; said = nil
        defer { busy = false }
        do {
            try await haSync.saveLightSchedule(id: habitat.scheduleID, name: habitat.name, entity: entity, onMinute: onMinute, hours: hours)
            habitat.lightOnMinute = onMinute; habitat.lightHours = hours
            habitat.lightScheduleOn = onMinute; habitat.lightScheduleHours = hours
            try? context.save()
            // Put the light where the new schedule says it should be right now.
            let want = GrowLightAdvisor.shouldBeOn(on: onMinute, hours: hours)
            try? await haSync.setValve(entity, on: want)
            try? await Task.sleep(for: .milliseconds(700))
            await refresh()
            said = "Saved. The light is \(want ? "on" : "off") now and follows the schedule from here."
        } catch { problem = error.localizedDescription }
    }

    private func removeSchedule() async {
        busy = true; problem = nil; said = nil
        defer { busy = false }
        do {
            try await haSync.removeLightSchedule(id: habitat.scheduleID)
            habitat.lightScheduleOn = nil; habitat.lightScheduleHours = nil
            try? context.save()
            said = "Schedule removed. The light stays as it is until you switch it."
        } catch { problem = error.localizedDescription }
    }
}
