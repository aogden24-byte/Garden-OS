import SwiftUI
import SwiftData

/// Moving a crop that is already in the ground to another bed: whether it is worth it, where it would do better, and the move itself.
@MainActor
enum Transplanter {
    struct Place: Identifiable {
        let bed: GardenBed
        let verdict: AutoPlanner.Verdict
        /// How many of this crop the bed has room for.
        let room: Int
        var id: PersistentIdentifier { bed.persistentModelID }
        /// The reasons that matter for a move: sun, soil and neighbors, not where the seed came from.
        var good: [String] { verdict.good.filter { !$0.hasPrefix("You ") } }
        var warn: [String] { verdict.warn.filter { !$0.hasPrefix("Out of season") } }
    }

    struct Assessment {
        let here: Place?
        /// Other beds with room, best first.
        let others: [Place]
        /// The bed to move it to, when moving is worth it.
        let recommended: Place?
        let headline: String
        let detail: String
        /// How this crop takes being moved, and how to do it.
        let tips: [String]
    }

    /// Crops that grow from one deep root, or are sown where they stay, sulk or die when lifted.
    static func resentsMoving(_ crop: Crop) -> Bool { crop.method == .direct || CuttingNotes.taproot.contains(crop.id) }

    static func assess(_ p: Planting, beds: [GardenBed], seeds: [SeedPacket], casters: [ShadeCaster], forecast: [DailyWeather]) -> Assessment? {
        guard let crop = p.crop else { return nil }
        func place(_ bed: GardenBed) -> Place {
            let site = AutoPlanner.Site(bed: bed, seeds: seeds, casters: casters, forecast: forecast)
            let room = bed.isTower ? (crop.spacingIn <= 18 ? bed.freeSlots.count : 0) : Int(site.freeSqFt / pow(Double(crop.spacingIn) / 12, 2))
            return Place(bed: bed, verdict: AutoPlanner.judge(crop, at: site), room: room)
        }
        let here = p.bed.map(place)
        var others: [Place] = []
        for b in beds where b.persistentModelID != p.bed?.persistentModelID {
            let pl = place(b)
            if pl.room >= 1 { others.append(pl) }
        }
        others.sort { a, b in a.verdict.score != b.verdict.score ? a.verdict.score > b.verdict.score : a.bed.name < b.bed.name }

        let name = PlantingAdvisor.shortName(crop).lowercased()
        let fragile = resentsMoving(crop)
        let grown = Double(p.daysSincePlanting) / Double(max(1, crop.daysToMaturity.lowerBound))
        var tips: [String] = []
        if fragile {
            tips.append("\(PlantingAdvisor.shortName(crop)) dislikes being moved: it grows from one deep root, or is sown where it stays. Lift it with a deep, wide ball of soil and expect it to sulk for a week or two. Some will not make it.")
        } else {
            tips.append("\(PlantingAdvisor.shortName(crop)) takes moving well, the younger the better.")
        }
        if grown > 0.6 { tips.append("It is well along (day \(p.daysSincePlanting)). A move now sets back the harvest; pick what is ready first.") }
        if crop.frostTender, let low = forecast.map(\.lowF).min(), low <= 45 {
            tips.append("A cold night is coming (\(Int(low))°F). Wait until it has passed: a freshly moved plant takes cold badly.")
        }
        tips.append("Move it late in the afternoon or on a cloudy day. Water it well an hour before, dig wide and keep the soil on the roots, replant at the same depth, water it in, and shade it for three days.")

        // Worth moving when it lacks sun or sits by a bad neighbor here, and somewhere else fixes that; or when another bed is clearly better.
        let best = others.first
        let hereBad = here.map { !$0.verdict.fitsSun || $0.verdict.warn.contains { $0.hasPrefix("Keep apart") } } ?? true
        var recommended: Place?
        if let best, best.verdict.fitsSun, !best.verdict.warn.contains(where: { $0.hasPrefix("Keep apart") }) {
            let gain = best.verdict.score - (here?.verdict.score ?? -10)
            if hereBad || gain >= (fragile ? 3 : 1.5) { recommended = best }
        }
        // Nowhere is right for it, but one bed is clearly less wrong than where it sits.
        var lesser = false
        if recommended == nil, hereBad, let best, !best.verdict.warn.contains(where: { $0.hasPrefix("Keep apart") }),
           best.verdict.score - (here?.verdict.score ?? -10) >= (fragile ? 3 : 1.5) {
            recommended = best; lesser = true
        }
        let headline: String, detail: String
        if let r = recommended, lesser {
            headline = "\(r.bed.name) would be better, though still not ideal"
            detail = (here?.warn.first.map { "Where it is now: \($0.prefix(1).lowercased() + $0.dropFirst()). " } ?? "")
                + (r.warn.first.map { "In \(r.bed.name): \($0.prefix(1).lowercased() + $0.dropFirst()). " } ?? "")
                + "None of your beds fully suits \(name) right now."
        } else if let r = recommended {
            headline = "Moving it to \(r.bed.name) is recommended"
            let why = here?.warn.first.map { "Where it is now: \($0.prefix(1).lowercased() + $0.dropFirst())." } ?? "\(r.bed.name) suits it better."
            detail = why + (fragile ? " But \(name) is risky to move, so only do it if the plant is struggling." : "")
        } else if hereBad {
            headline = "It is struggling here, but no other bed is better"
            detail = (here?.warn.first.map { "\($0). " } ?? "") + "None of your other beds has both the room and the sun for it. A new bed in a brighter spot would."
        } else {
            headline = "It is fine where it is"
            detail = "No other bed would suit \(name) clearly better. You can still move it."
        }
        return Assessment(here: here, others: others, recommended: recommended, headline: headline, detail: detail, tips: tips)
    }

    /// Moves `count` plants of a planting into another bed. Moving some of them leaves the rest where they are.
    /// Returns the plantings now in the new bed.
    @discardableResult
    static func move(_ p: Planting, to bed: GardenBed, count: Int, date: Date = .now, context: ModelContext) -> [Planting] {
        let from = p.bed?.name ?? "its old place"
        let n = max(1, min(count, p.quantity))
        let note = "Moved from \(from) to \(bed.name) on \(date.formatted(date: .abbreviated, time: .omitted))."
        func arrive(_ m: Planting) {
            m.bed = bed
            m.slot = bed.isTower ? bed.freeSlots.first : nil
            m.notes = m.notes.isEmpty ? note : m.notes + " " + note
            context.insert(CareEvent(kind: .note, date: date, note: note, bed: bed, planting: m))
        }
        func piece(_ q: Int) -> Planting {
            let m = Planting(cropID: p.cropID, variety: p.variety, datePlanted: p.datePlanted, quantity: q, bed: nil)
            m.notes = p.notes
            context.insert(m)
            return m
        }
        var moved: [Planting] = []
        if bed.isTower {
            // A tower pocket holds one plant, so each plant becomes its own entry.
            let fit = min(n, bed.freeSlots.count)
            for i in 0..<fit {
                let whole = i == fit - 1 && p.quantity == 1
                let m = whole ? p : piece(1)
                if !whole { p.quantity -= 1 }
                arrive(m); moved.append(m)
            }
        } else if n >= p.quantity {
            arrive(p); moved.append(p)
        } else {
            p.quantity -= n
            let m = piece(n)
            arrive(m); moved.append(m)
        }
        try? context.save()
        return moved
    }
}

struct TransplantSheet: View {
    @Environment(AppState.self) private var app
    @Environment(WeatherService.self) private var weather
    @Environment(\.modelContext) private var context
    @Query(sort: \GardenBed.name) private var beds: [GardenBed]
    @Query private var obstructions: [Obstruction]
    @Query private var yardPlants: [YardPlant]
    @Query private var seeds: [SeedPacket]
    @Query(filter: #Predicate<Planting> { $0.isActive }, sort: \Planting.datePlanted) private var plantings: [Planting]

    @State private var plantingID: PersistentIdentifier?
    @State private var result: Transplanter.Assessment?
    @State private var targetID: PersistentIdentifier?
    @State private var count = 1
    @State private var date = Date()

    private var planting: Planting? { plantings.first { $0.persistentModelID == plantingID } }
    private var target: Transplanter.Place? { result?.others.first { $0.id == targetID } }
    private var movable: [Planting] { plantings.filter { $0.bed != nil } }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Transplant").font(.title2.weight(.semibold))
                Text("Move a plant that is already growing to another bed. Garden OS says whether it is worth it and where it would do best.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            Divider()
            Form {
                Section("Which plant") {
                    if movable.isEmpty {
                        Text("Nothing is planted yet.").foregroundStyle(.secondary)
                    } else {
                        Picker("Plant", selection: $plantingID) {
                            Text("Choose…").tag(PersistentIdentifier?.none)
                            ForEach(movable) { p in
                                Text("\(p.crop?.name ?? p.cropID)\(p.variety.isEmpty ? "" : " (\(p.variety))") in \(p.bed?.name ?? "?") · \(p.quantity) · day \(p.daysSincePlanting)")
                                    .tag(Optional(p.persistentModelID))
                            }
                        }
                    }
                }
                if let p = planting, let r = result {
                    Section("Should you move it?") {
                        Label(r.headline, systemImage: r.recommended != nil ? "arrow.triangle.swap" : r.headline.hasPrefix("It is struggling") ? "exclamationmark.triangle" : "checkmark.circle")
                            .font(.headline).foregroundStyle(r.recommended != nil ? Color.orange : Color.primary)
                        Text(r.detail).font(.callout).fixedSize(horizontal: false, vertical: true)
                        if let here = r.here {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Where it is now: \(here.bed.name)").font(.callout.weight(.semibold))
                                reasons(here)
                            }
                        }
                    }
                    Section("Where to move it") {
                        if r.others.isEmpty {
                            Text("No other bed has room for it. Add a bed in the 3D Yard, or mark a finished planting done to free some space.")
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(r.others) { o in
                            Button { targetID = o.id; count = min(max(1, count), o.room, p.quantity) } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: targetID == o.id ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(targetID == o.id ? Color.accentColor : Color.secondary).accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text(o.bed.name + (o.bed.isTower ? " (planter tower)" : "")).fontWeight(.semibold)
                                            if r.recommended?.id == o.id { Badge(text: "Recommended", color: .green) }
                                            Spacer()
                                            Text("room for \(o.room)").font(.caption).foregroundStyle(.secondary)
                                        }
                                        reasons(o)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(targetID == o.id ? .isSelected : [])
                            .help("Move it to \(o.bed.name)")
                        }
                    }
                    if let t = target {
                        Section("The move") {
                            if p.quantity > 1 {
                                Stepper("Move \(count) of \(p.quantity)", value: $count, in: 1...max(1, min(p.quantity, t.room)))
                                    .help("Moving only some leaves the rest where they are")
                            }
                            DatePicker("Date moved", selection: $date, in: ...Date.now, displayedComponents: .date)
                        }
                    }
                    Section("How to move it") {
                        ForEach(r.tips, id: \.self) { Text($0).font(.callout).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Cancel") { app.finishTransplant() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(target.map { "Transplant to \($0.bed.name)" } ?? "Transplant") {
                    guard let p = planting, let t = target else { return }
                    Transplanter.move(p, to: t.bed, count: count, date: date, context: context)
                    app.finishTransplant()
                    app.open(.bed(t.bed.persistentModelID))
                }
                .keyboardShortcut(.defaultAction)
                .disabled(planting == nil || target == nil)
            }
            .padding(16)
        }
        .frame(width: 640, height: 660)
        .task(id: plantingID) {
            if plantingID == nil { plantingID = app.transplantID }
            #if DEBUG
            // Screen captures only (the throwaway copy of the garden): a sample crop in the shadiest bed.
            if plantingID == nil, UISnapshots.requested, UserDefaults.standard.bool(forKey: "uiTransplant") {
                if movable.isEmpty, let b = beds.first(where: { $0.name == "Bed 3" }) ?? beds.first {
                    let sample = Planting(cropID: UserDefaults.standard.string(forKey: "uiPlantCrop") ?? "tomato", datePlanted: .now.addingTimeInterval(-20 * 86400), quantity: 4, bed: b)
                    context.insert(sample); try? context.save()
                    plantingID = sample.persistentModelID
                } else { plantingID = movable.first?.persistentModelID }
            }
            #endif
            result = nil; targetID = nil
            guard let p = planting else { return }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let r = Transplanter.assess(p, beds: beds, seeds: seeds, casters: ShadeCaster.all(obstructions, yardPlants, frame: Home.frame), forecast: weather.forecast)
            result = r
            let pick = r?.recommended ?? r?.others.first
            targetID = pick?.id
            count = max(1, min(p.quantity, pick?.room ?? p.quantity))
        }
    }

    @ViewBuilder private func reasons(_ place: Transplanter.Place) -> some View {
        ForEach(place.good, id: \.self) { Text("• \($0)").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        ForEach(place.warn, id: \.self) { Text("• \($0)").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
    }
}
