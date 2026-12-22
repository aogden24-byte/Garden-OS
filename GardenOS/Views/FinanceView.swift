import SwiftUI
import SwiftData
import Charts

struct FinanceView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query private var plantings: [Planting]
    @Query private var waterLogs: [WaterLog]
    @State private var tab = 0
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var editing: Expense?

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("Overview").tag(0)
                Text("Expenses").tag(1)
                Text("Crop value & prices").tag(2)
            }
            .pickerStyle(.segmented).frame(width: 440).padding()
            switch tab {
            case 0: overview
            case 1: ledger
            default: CropValueView(plantings: plantings)
            }
        }
        .navigationTitle("Finances")
        .toolbar {
            Button { editing = Expense() } label: { Label("Add expense", systemImage: "plus") }
        }
        .sheet(item: $editing) { ExpenseEditor(expense: $0) }
    }

    // MARK: Overview

    private var overview: some View {
        let s = Finance.summary(expenses: expenses, plantings: plantings, waterLogs: waterLogs, year: year)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                    stat("Total invested", s.totalCost.currency, "Purchases \(s.invested.currency) + est. water \(s.waterCost.currency)", .primary)
                    stat("Harvest value", s.harvestValue.currency, "What it would cost at the grocery store", .green)
                    stat("Net so far", s.net.currency, s.net >= 0 ? "Paid for itself" : "Still paying back", s.net >= 0 ? .green : .orange)
                    stat("Lifetime ROI", s.roi?.percent ?? "—", "Net ÷ total invested", (s.roi ?? 0) >= 0 ? .green : .orange)
                    stat("Projected ROI", s.projectedROI?.percent ?? "—", "Adds \(s.projectedValue.currency) expected from active plantings", .blue)
                }

                Card("\(String(year)) (costs spread over their lifespan)", symbol: "calendar") {
                    HStack {
                        Stepper("Year \(String(year))", value: $year, in: 2020...2100).frame(width: 160)
                        Spacer()
                    }
                    HStack(spacing: 28) {
                        LabeledContent("Annual cost", value: s.yearCost.currency)
                        LabeledContent("Harvest value", value: s.yearValue.currency)
                        LabeledContent("Annual ROI", value: s.yearROI?.percent ?? "—")
                    }
                    Text("A $400 bed frame with a 10-year life counts as $40 a year here. That's the fairer test of whether the garden pays off each season. Lifetime ROI above starts negative because builds are paid for up front.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Card("Invested vs. harvest value over time", symbol: "chart.xyaxis.line") {
                    let points = Finance.cumulative(expenses: expenses, plantings: plantings)
                    if points.isEmpty {
                        Text("Log expenses here and harvests in Beds & Plantings to see the payback curve.").foregroundStyle(.secondary)
                    } else {
                        Chart(points.indices, id: \.self) { i in
                            LineMark(x: .value("Date", points[i].date), y: .value("$", points[i].total))
                                .foregroundStyle(by: .value("Series", points[i].series))
                                .interpolationMethod(.stepEnd)
                        }
                        .chartForegroundStyleScale(["Invested": Color.orange, "Harvest value": Color.green])
                        .frame(height: 220)
                        Text("Payback is where the green line crosses the orange one.").font(.caption).foregroundStyle(.secondary)
                    }
                }

                Card("Spending by category", symbol: "chart.bar.fill") {
                    let byCat = ExpenseCategory.allCases.map { c in (c, expenses.filter { $0.category == c }.reduce(0) { $0 + $1.amount }) }.filter { $0.1 > 0 }
                    if byCat.isEmpty { Text("No expenses yet.").foregroundStyle(.secondary) }
                    else {
                        Chart(byCat, id: \.0) { c, v in
                            BarMark(x: .value("$", v), y: .value("Category", c.label))
                                .annotation(position: .trailing) { Text(v.currency).font(.caption) }
                        }
                        .frame(height: CGFloat(byCat.count) * 30 + 20)
                    }
                    if s.waterCost > 0 {
                        Text("Plus an estimated \(s.waterCost.currency) of irrigation water from your watering log, at \(Finance.waterRatePerKgal.currency) per 1,000 gal.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Card("Top-earning crops so far", symbol: "trophy.fill") {
                    let byCrop = Dictionary(grouping: Finance.harvestEvents(plantings), by: \.cropID)
                        .map { (id, ev) in (CropDatabase.crop(id)?.name ?? id, ev.reduce(0) { $0 + $1.value }) }
                        .sorted { $0.1 > $1.1 }
                    if byCrop.isEmpty { Text("No harvests logged yet.").foregroundStyle(.secondary) }
                    ForEach(byCrop.prefix(8), id: \.0) { name, v in LabeledContent(name, value: v.currency) }
                }

                Card("Ways to raise your return", symbol: "lightbulb.fill") {
                    Bullets(items: [
                        "Give the sunniest beds to high-value crops: herbs (basil, cilantro, parsley), salad greens, cherry tomatoes, peppers, snap peas. The Crop value tab ranks them by $ per sq ft.",
                        "Low-value bulk crops (potatoes, cabbage, onions, watermelon) are cheap at the store. Grow them for flavor, not for money.",
                        "Save seed from open-pollinated varieties and make your own compost. Those are the two biggest recurring costs you can cut to zero.",
                        "Succession-sow so beds never sit empty during Florida's long Sep–May season.",
                        "Use drip and mulch. Every inch of water you don't need to apply saves money, and it lowers disease losses.",
                    ])
                }
            }
            .padding(20)
        }
    }

    private func stat(_ title: String, _ value: String, _ caption: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            Text(value).font(.title.bold().monospacedDigit()).foregroundStyle(color)
            Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: Ledger

    private var ledger: some View {
        Table(expenses) {
            TableColumn("Date") { e in Text(e.date.formatted(date: .abbreviated, time: .omitted)) }.width(100)
            TableColumn("Category") { e in Label(e.category.label, systemImage: e.category.symbol) }.width(200)
            TableColumn("Item") { e in Text(e.item) }
            TableColumn("Vendor") { e in Text(e.vendor) }.width(120)
            TableColumn("Amount") { e in Text(e.amount.currency).monospacedDigit() }.width(90)
            TableColumn("Lifespan") { e in Text(e.lifespanYears == 1 ? "1 season" : "\(e.lifespanYears) yr") }.width(70)
        }
        .contextMenu(forSelectionType: Expense.ID.self) { ids in
            Button("Edit") { editing = expenses.first { $0.id == ids.first } }
            Button("Delete", role: .destructive) { expenses.filter { ids.contains($0.id) }.forEach(context.delete) }
        } primaryAction: { ids in editing = expenses.first { $0.id == ids.first } }
        .overlay {
            if expenses.isEmpty {
                EmptyHint(title: "No expenses yet", symbol: "dollarsign.circle", message: "Add everything you've put into the garden: lumber, soil, irrigation, seeds, transplants, fertilizer, tools. Double-click a row to edit.")
            }
        }
    }
}

struct ExpenseEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var expense: Expense

    var body: some View {
        Form {
            DatePicker("Date", selection: $expense.date, displayedComponents: .date)
            Picker("Category", selection: Binding(get: { expense.category }, set: {
                expense.category = $0; expense.lifespanYears = $0.defaultLifespanYears
            })) {
                ForEach(ExpenseCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
            }
            TextField("Item", text: $expense.item, prompt: Text("e.g. 4×8 cedar bed kit"))
            TextField("Vendor", text: $expense.vendor)
            TextField("Amount ($)", value: $expense.amount, format: .number.precision(.fractionLength(2)))
            Stepper("Lasts \(expense.lifespanYears) \(expense.lifespanYears == 1 ? "season (consumable)" : "years")", value: $expense.lifespanYears, in: 1...30)
            Text("Lifespan spreads the cost across years in the annual ROI. Lumber beds last about 7–10 yr, drip kits about 5 yr, seeds and soil 1 season.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Notes", text: $expense.notes, axis: .vertical).lineLimit(2...4)
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if expense.modelContext != nil { context.rollback() }; dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if expense.modelContext == nil { context.insert(expense) }
                    try? context.save()
                    dismiss()
                }
                .disabled(expense.amount <= 0)
            }
        }
    }
}

struct CropValueView: View {
    let plantings: [Planting]
    @State private var overrides = Finance.priceOverrides
    @AppStorage("waterRatePerKgal") private var waterRate = Finance.defaultWaterRatePerKgal
    @State private var sortByMonth = true

    struct Row: Identifiable {
        let crop: Crop
        let perSqFt: Double
        let perMonth: Double
        var id: String { crop.id }
    }

    private var rows: [Row] {
        CropDatabase.all.map { c in let d = Finance.valueDensity(c); return Row(crop: c, perSqFt: d.perSqFt, perMonth: d.perSqFtMonth) }
            .sorted { sortByMonth ? $0.perMonth > $1.perMonth : $0.perSqFt > $1.perSqFt }
    }

    var body: some View {
        let _ = overrides // re-render when prices change
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Rank by", selection: $sortByMonth) {
                    Text("$ / sq ft / month").tag(true)
                    Text("$ / sq ft / season").tag(false)
                }
                .frame(width: 280)
                Spacer()
                Text("Water rate")
                TextField("$/1,000 gal", value: $waterRate, format: .number).frame(width: 60)
                Text("$ per 1,000 gal").foregroundStyle(.secondary)
            }
            Table(rows) {
                TableColumn("Crop") { r in
                    HStack {
                        Text(r.crop.name)
                        if plantings.contains(where: { $0.cropID == r.crop.id }) { Image(systemName: "leaf.fill").foregroundStyle(.green).help("You've grown this") }
                    }
                }
                TableColumn("Price $/lb") { r in
                    TextField("", value: Binding(get: { Finance.price(r.crop.id) }, set: { v in
                        var o = Finance.priceOverrides; o[r.crop.id] = v; Finance.priceOverrides = o; overrides = o
                    }), format: .number.precision(.fractionLength(2)))
                    .foregroundStyle(overrides[r.crop.id] != nil ? Color.accentColor : .primary)
                }.width(80)
                TableColumn("Yield/plant") { r in Text("\((Finance.yieldPerPlantLbs[r.crop.id] ?? 1).formatted()) lb") }.width(80)
                TableColumn("$/sq ft/season") { r in Text(r.perSqFt.currency).monospacedDigit() }.width(100)
                TableColumn("$/sq ft/month") { r in Text(r.perMonth.currency).monospacedDigit().bold() }.width(100)
            }
            Text("Prices are rough 2026 grocery estimates and yields are typical home-garden numbers. Edit any price (blue = your override). $/sq ft/month accounts for how long a crop holds the bed, which is the best guide to filling sunny space.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Reset all prices to defaults") { Finance.priceOverrides = [:]; overrides = [:] }.disabled(overrides.isEmpty)
        }
        .padding()
    }
}
