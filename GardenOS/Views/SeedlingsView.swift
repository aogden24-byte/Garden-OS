import SwiftUI
import SwiftData

/// Everything sown in pots and not yet in the garden: when each will sprout, what the sprout looks like,
/// when to look at the water, and when it wants a bigger pot.
struct SeedlingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @Query(sort: \SeedTray.dateSown, order: .reverse) private var allTrays: [SeedTray]

    private var trays: [SeedTray] { allTrays.filter { $0.isGrowing && !$0.isPotted } }
    private var waiting: [SeedTray] {
        trays.filter { !$0.isCutting && $0.sproutedAt == nil }.sorted { ($0.sproutFrom ?? .distantFuture, $0.displayName) < ($1.sproutFrom ?? .distantFuture, $1.displayName) }
    }
    private var up: [SeedTray] {
        trays.filter { !$0.isCutting && $0.sproutedAt != nil }.sorted { ($0.potUpFrom ?? $0.setOutFrom, $0.displayName) < ($1.potUpFrom ?? $1.setOutFrom, $1.displayName) }
    }
    private var cuttings: [SeedTray] { trays.filter(\.isCutting).sorted { $0.dateSown < $1.dateSown } }
    private var thirsty: [SeedTray] { trays.filter(\.waterDue) }

    /// `-uiSeedlingsOpen YES` leaves out the top of the page so the cards fit in a screen capture.
    private var cardsOnly: Bool {
        #if DEBUG
        return UISnapshots.requested && UserDefaults.standard.bool(forKey: "uiSeedlingsOpen")
        #else
        return false
        #endif
    }

    private let columns = [GridItem(.adaptive(minimum: 430), spacing: Theme.gap, alignment: .top)]

    var body: some View {
        // The clock is redrawn every minute so the countdowns keep moving while the window is open.
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            Page {
                PageHeader("Seedlings", subtitle: "Seeds you have sown in pots: when each should sprout, when to look at the water, and when it needs a bigger pot.") {
                    Button { app.startPlanting() } label: { Label("Start More Seeds", systemImage: "plus") }
                        .help("Open the Plant window and choose Start Seeds Inside")
                }
                if trays.isEmpty {
                    EmptyHint(title: "Nothing sown yet", symbol: "leaf.circle",
                              message: "Press Plant, then Start Seeds Inside. Each pot you sow shows here with a countdown to the day it should sprout.")
                        .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    if !cardsOnly {
                        summary(now: clock.date)
                        if !thirsty.isEmpty { waterCard }
                    }
                    if !waiting.isEmpty {
                        heading("Waiting to sprout", "Soonest first. Press Sprouted the day the first green shows.")
                        LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.gap) {
                            ForEach(waiting) { SeedlingCard(tray: $0, now: clock.date) }
                        }
                    }
                    if !up.isEmpty {
                        heading("Up and growing", "Soonest to need a bigger pot first.")
                        LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.gap) {
                            ForEach(up) { SeedlingCard(tray: $0, now: clock.date) }
                        }
                    }
                    if !cuttings.isEmpty {
                        heading("Cuttings rooting", "Roots usually show between day 10 and day 28.")
                        LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.gap) {
                            ForEach(cuttings) { CuttingCard(tray: $0, now: clock.date) }
                        }
                    }
                    Text("Sprouting times assume damp mix at the warmth each seed likes. In a cool room everything runs slower, so treat the dates as the earliest likely.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func heading(_ title: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(note).font(.callout).foregroundStyle(.secondary)
        }
        .padding(.top, 6)
    }

    private func summary(now: Date) -> some View {
        let next = waiting.first
        let nextPot = (waiting + up).filter { $0.pottedUpAt == nil && $0.potUpFrom != nil }.min { ($0.potUpFrom ?? .distantFuture) < ($1.potUpFrom ?? .distantFuture) }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
            StatTile(title: "Waiting to sprout", value: "\(waiting.count)", caption: up.isEmpty ? "None up yet" : "\(up.count) already up", symbol: "hourglass", tint: .green)
            StatTile(title: "Next to sprout", value: next.map { SeedlingClock.short(to: $0.sproutFrom ?? now, now: now) } ?? "None",
                     caption: next.map { "\($0.displayName), from \(($0.sproutFrom ?? now).formatted(.dateTime.weekday(.abbreviated).month().day()))" } ?? "", symbol: "leaf.fill", tint: .green)
            StatTile(title: "Water to check today", value: "\(thirsty.count)", caption: thirsty.isEmpty ? "All looked at recently" : thirsty.map(\.displayName).joined(separator: ", "),
                     symbol: "drop.fill", tint: thirsty.isEmpty ? .primary : .blue)
            StatTile(title: "Next bigger pot", value: nextPot.map { SeedlingClock.short(to: $0.potUpFrom ?? now, now: now) } ?? "None",
                     caption: nextPot.map { "\($0.displayName), about \(($0.potUpFrom ?? now).formatted(.dateTime.month().day()))" } ?? "", symbol: "arrow.up.right.square", tint: .orange)
        }
    }

    private var waterCard: some View {
        Card("Check the water today", symbol: "drop.fill", tint: .blue) {
            ForEach(thirsty) { t in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.displayName).font(.body.weight(.medium))
                        Text(t.waterHow).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Watered") { t.lastWateredAt = .now; try? context.save() }
                        .help("Records that you watered or checked it today, and sets the next reminder")
                }
            }
            if thirsty.count > 1 {
                Button("Mark All as Watered") { for t in thirsty { t.lastWateredAt = .now }; try? context.save() }
            }
        }
    }
}

/// Words for a countdown: "3 days 4 hours", "5 hours", "now".
enum SeedlingClock {
    static func parts(to date: Date, now: Date) -> (days: Int, hours: Int) {
        let s = max(0, date.timeIntervalSince(now))
        return (Int(s / 86_400), Int(s.truncatingRemainder(dividingBy: 86_400) / 3600))
    }
    static func long(to date: Date, now: Date) -> String {
        let p = parts(to: date, now: now)
        if p.days == 0 && p.hours == 0 { return date > now ? "under an hour" : "now" }
        let d = p.days == 1 ? "1 day" : "\(p.days) days", h = p.hours == 1 ? "1 hour" : "\(p.hours) hours"
        return p.days == 0 ? h : p.hours == 0 ? d : "\(d) \(h)"
    }
    static func short(to date: Date, now: Date) -> String {
        let p = parts(to: date, now: now)
        if date <= now { return "Now" }
        return p.days == 0 ? "\(max(p.hours, 1)) h" : "\(p.days) d \(p.hours) h"
    }
    static func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).month().day()) }
}

/// One sowing: the countdown, the picture of its sprout, water, the bigger pot, and what to do.
private struct SeedlingCard: View {
    @Bindable var tray: SeedTray
    let now: Date
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @State private var showHow = false

    private var guide: SproutGuide? { tray.sproutGuide }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tray.displayName).font(.title3.weight(.semibold))
                    Text("\(tray.count) \(tray.count == 1 ? "pot or cell" : "pots or cells") \(tray.place.short) · sown \(SeedlingClock.day(tray.dateSown))")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Details") { app.open(.bed(tray.persistentModelID)) }.controlSize(.small)
                    .help("Open this sowing in Beds to change its date, count or place")
            }
            if tray.sproutedAt == nil { countdown } else { sprouted }
            HStack(alignment: .top, spacing: 12) {
                SproutPicture(cropID: tray.cropID)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tray.sproutedAt == nil ? "What to look for" : "What it looks like").font(.subheadline.weight(.semibold))
                    Text(guide?.looksLike ?? "").font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            waterRow
            potRow
            Divider()
            DisclosureGroup(isExpanded: $showHow) {
                VStack(alignment: .leading, spacing: 10) {
                    if tray.sproutedAt == nil {
                        Text("To make sure it sprouts").font(.subheadline.weight(.semibold))
                        Bullets(items: guide?.beforeSprouting ?? [])
                        Text("The day it sprouts").font(.subheadline.weight(.semibold))
                    }
                    Bullets(items: guide?.afterSprouting ?? [])
                }
                .padding(.top, 6)
            } label: {
                Text(tray.sproutedAt == nil ? "How to make sure it sprouts, and what to do when it does" : "What to do now that it is up").font(.callout.weight(.medium))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.fill.quaternary, in: Theme.shape)
        .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
        #if DEBUG
        .onAppear { if UISnapshots.requested, UserDefaults.standard.bool(forKey: "uiSeedlingsOpen") { showHow = true } }
        #endif
    }

    // MARK: Before it shows

    @ViewBuilder private var countdown: some View {
        if let from = tray.sproutFrom, let by = tray.sproutBy, let g = guide {
            let total = max(1, by.timeIntervalSince(Calendar.current.startOfDay(for: tray.dateSown)))
            let done = min(1, max(0, now.timeIntervalSince(Calendar.current.startOfDay(for: tray.dateSown)) / total))
            VStack(alignment: .leading, spacing: 6) {
                if now < from {
                    Text("First sprouts in").font(.subheadline).foregroundStyle(.secondary)
                    Text(SeedlingClock.long(to: from, now: now)).font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit().foregroundStyle(.green)
                    Text("Expected \(SeedlingClock.day(from)) to \(SeedlingClock.day(by)) (\(g.days.lowerBound) to \(g.days.upperBound) days after sowing).").font(.callout)
                } else if !tray.sproutOverdue {
                    Text("Sprouts are due").font(.subheadline).foregroundStyle(.secondary)
                    Text("Any day now").font(.system(.largeTitle, design: .rounded).weight(.semibold)).foregroundStyle(.green)
                    Text("Day \(tray.daysOld) of \(g.days.lowerBound) to \(g.days.upperBound). Look every morning; the last should be up by \(SeedlingClock.day(by)).").font(.callout)
                } else {
                    Text("Later than expected").font(.subheadline).foregroundStyle(.secondary)
                    Text("Day \(tray.daysOld), nothing yet").font(.system(.title, design: .rounded).weight(.semibold)).foregroundStyle(.orange)
                    Text("It was due by \(SeedlingClock.day(by)). Too cool is the usual cause: move it somewhere warmer and give it another week. If the mix dried out or stayed soggy, sow again.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                ProgressView(value: done).tint(tray.sproutOverdue ? .orange : .green)
                    .accessibilityLabel("Time passed toward sprouting")
                HStack {
                    Label("Sown \(g.depth)", systemImage: "arrow.down.to.line").font(.caption).foregroundStyle(.secondary)
                    Label(g.warmth, systemImage: "thermometer.medium").font(.caption).foregroundStyle(.secondary)
                    if g.needsLight { Label("Needs light", systemImage: "sun.max.fill").font(.caption).foregroundStyle(.orange) }
                    Spacer()
                    Button("Sprouted") { tray.sproutedAt = .now; try? context.save() }
                        .buttonStyle(.borderedProminent)
                        .help("Press this the day the first green shows. The card then turns to what to do next")
                }
            }
        }
    }

    // MARK: After it shows

    private var sprouted: some View {
        let day = tray.sproutedAt ?? now
        let since = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: day), to: Calendar.current.startOfDay(for: now)).day ?? 0)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(since == 0 ? "Sprouted today" : since == 1 ? "Sprouted yesterday" : "Sprouted \(since) days ago", systemImage: "checkmark.circle.fill")
                    .font(.title3.weight(.semibold)).foregroundStyle(.green)
                Spacer()
                Button("Not Sprouted After All") { tray.sproutedAt = nil; try? context.save() }.controlSize(.small)
            }
            Text(tray.stageAdvice).font(.callout).fixedSize(horizontal: false, vertical: true)
            Text("Plant out in the garden \(SeedlingClock.day(tray.setOutFrom)) to \(SeedlingClock.day(tray.setOutBy)).").font(.callout).foregroundStyle(.secondary)
        }
    }

    // MARK: Water and pots

    private var waterRow: some View {
        HStack(alignment: .top) {
            Image(systemName: "drop.fill").foregroundStyle(.blue).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tray.waterDue ? "Check the water today" : "Next water check: \(SeedlingClock.day(tray.nextWaterCheck))")
                    .font(.callout.weight(.medium)).foregroundStyle(tray.waterDue ? .blue : .primary)
                Text(tray.waterHow).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let last = tray.lastWateredAt {
                    Text("Last watered \(last.formatted(.dateTime.weekday(.abbreviated).month().day().hour().minute())).").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Watered") { tray.lastWateredAt = .now; try? context.save() }.controlSize(.small)
                .help("Records that you watered or checked it, and sets the next reminder")
        }
    }

    @ViewBuilder private var potRow: some View {
        HStack(alignment: .top) {
            Image(systemName: "arrow.up.right.square").foregroundStyle(.orange).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if let moved = tray.pottedUpAt {
                    Text("Moved to a bigger pot \(SeedlingClock.day(moved))").font(.callout.weight(.medium))
                } else if let from = tray.potUpFrom, let by = tray.potUpBy {
                    Text(now < from ? "Bigger pot in about \(SeedlingClock.long(to: from, now: now))" : now <= by ? "Ready for a bigger pot now" : "Overdue for a bigger pot")
                        .font(.callout.weight(.medium)).foregroundStyle(now < from ? Color.primary : .orange)
                    Text("\(SeedlingClock.day(from)) to \(SeedlingClock.day(by)). \(guide?.potUpNote ?? "")").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("No bigger pot for this one").font(.callout.weight(.medium))
                    Text(guide?.potUpNote ?? "").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if tray.potUpFrom != nil {
                if tray.pottedUpAt == nil {
                    Button("Moved") { tray.pottedUpAt = .now; try? context.save() }.controlSize(.small)
                        .help("Records that you moved it into a bigger pot")
                } else {
                    Button("Undo") { tray.pottedUpAt = nil; try? context.save() }.controlSize(.small)
                }
            }
        }
    }
}

/// A cutting has no sprout to wait for: it counts toward roots instead.
private struct CuttingCard: View {
    @Bindable var tray: SeedTray
    let now: Date
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app

    var body: some View {
        let start = Calendar.current.startOfDay(for: tray.dateSown)
        let from = Calendar.current.date(byAdding: .day, value: 10, to: start) ?? start
        let by = Calendar.current.date(byAdding: .day, value: 28, to: start) ?? start
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tray.displayName).font(.title3.weight(.semibold))
                    Text(tray.statusLine).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Details") { app.open(.bed(tray.persistentModelID)) }.controlSize(.small)
            }
            if tray.hasRoots {
                Label("Rooted", systemImage: "checkmark.circle.fill").font(.title3.weight(.semibold)).foregroundStyle(.green)
                Text("Plant out \(SeedlingClock.day(tray.setOutFrom)) to \(SeedlingClock.day(tray.setOutBy)).").font(.callout)
            } else {
                Text(now < from ? "Roots could show in" : "Roots are due").font(.subheadline).foregroundStyle(.secondary)
                Text(now < from ? SeedlingClock.long(to: from, now: now) : now <= by ? "Any day now" : "Day \(tray.daysOld), none yet")
                    .font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit().foregroundStyle(now <= by ? .green : .orange)
                Text("Expected \(SeedlingClock.day(from)) to \(SeedlingClock.day(by)).").font(.callout)
                ProgressView(value: min(1, max(0, now.timeIntervalSince(start) / by.timeIntervalSince(start)))).tint(now <= by ? .green : .orange)
                    .accessibilityLabel("Time passed toward rooting")
                Button("Mark as Rooted") { tray.rootedAt = .now; try? context.save() }
                    .help("Press this the day you first see roots")
            }
            Text(tray.stageAdvice).font(.callout).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack(alignment: .top) {
                Image(systemName: "drop.fill").foregroundStyle(.blue).frame(width: 22).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tray.waterDue ? "Check the water today" : "Next water check: \(SeedlingClock.day(tray.nextWaterCheck))")
                        .font(.callout.weight(.medium)).foregroundStyle(tray.waterDue ? .blue : .primary)
                    Text(tray.waterHow).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Watered") { tray.lastWateredAt = .now; try? context.save() }.controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.fill.quaternary, in: Theme.shape)
        .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
    }
}

/// The photo of a crop's brand-new sprout, with its credit, or a plain placeholder when there is none.
struct SproutPicture: View {
    let cropID: String
    var size: CGFloat = 150

    var body: some View {
        if let p = SproutPhotos.photo(cropID) {
            VStack(alignment: .leading, spacing: 3) {
                Image("sprout-\(cropID)")
                    .resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel(p.shows)
                    .help(p.shows)
                if let url = URL(string: p.source) {
                    Link("Photo: \(p.author), \(p.license)", destination: url).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        .frame(width: size, alignment: .leading)
                        .help("Open the original picture and its license on Wikimedia Commons")
                }
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "leaf.fill").font(.largeTitle).foregroundStyle(.green.opacity(0.6)).accessibilityHidden(true)
                Text("No photo yet").font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: size, height: size)
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}
