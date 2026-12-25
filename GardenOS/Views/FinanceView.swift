import SwiftUI
import SwiftData
import Charts

struct FinanceView: View {
    enum Mode { case overview, expenses, cropValues }
    let mode: Mode
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var app
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query private var plantings: [Planting]
    @Query private var waterLogs: [WaterLog]
    @AppStorage("waterRatePerKgal") private var waterRate = Finance.defaultWaterRatePerKgal
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var editing: ExpenseEditor.Target?
    @State private var selected: Set<Expense.ID> = []
    @State private var sortOrder = [KeyPathComparator(\Expense.date, order: .reverse)]
    @State private var pendingDelete: Set<Expense.ID> = []
    @State private var confirmingDelete = false

    var body: some View {
        Group {
            switch mode {
            case .overview: overview
            case .expenses: ledger
            case .cropValues: CropValueView(plantings: plantings)
            }
        }
        .toolbar {
            if mode != .cropValues {
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = .new } label: { Label("Add Expense", systemImage: "plus") }
                        .help("Record something you bought for the garden")
                }
            }
        }
        .sheet(item: $editing) { ExpenseEditor(target: $0) }
        .onAppear(perform: showTarget)
        .onChange(of: app.target) { showTarget() }
        .confirmDelete(pendingDelete.count == 1 ? "Delete this expense?" : "Delete \(pendingDelete.count) expenses?",
                       message: "This can't be undone.", isPresented: $confirmingDelete) {
            expenses.filter { pendingDelete.contains($0.id) }.forEach(context.delete)
            try? context.save()
            selected.subtract(pendingDelete)
            pendingDelete = []
        }
    }

    // MARK: Overview

    private var overview: some View {
        let s = Finance.summary(expenses: expenses, plantings: plantings, waterLogs: waterLogs, year: year)
        return Page {
            PageHeader("Money", subtitle: "What you've put into the garden, and what it has given back at grocery-store prices.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                StatTile(title: "Total spent", value: s.totalCost.currency, caption: "Purchases \(s.invested.currency) plus about \(s.waterCost.currency) of water")
                StatTile(title: "Harvest value", value: s.harvestValue.currency, caption: "What the same food would cost at the store", tint: .green)
                if s.totalCost == 0 && s.harvestValue == 0 {
                    StatTile(title: "Ahead or behind", value: "—", caption: "Nothing recorded yet")
                } else {
                    StatTile(title: "Ahead or behind", value: s.net.currency, caption: s.net >= 0 ? "The garden has paid for itself" : "Still earning back what you spent",
                             symbol: s.net >= 0 ? "arrow.up.right" : "arrow.down.right", tint: s.net >= 0 ? .green : .orange)
                }
                StatTile(title: "Return so far", value: s.roi?.percent ?? "—", caption: "Gain or loss for each dollar spent",
                         symbol: s.roi.map { $0 >= 0 ? "arrow.up.right" : "arrow.down.right" }, tint: s.roi.map { $0 >= 0 ? Color.green : Color.orange } ?? .primary)
                StatTile(title: "Expected return", value: s.projectedROI?.percent ?? "—", caption: "Counts \(s.projectedValue.currency) still to come from what's growing now", tint: s.projectedROI == nil ? .primary : .blue)
            }

            Card("One year at a time", symbol: "calendar") {
                Stepper(value: $year, in: 2020...2100) {
                    Text("Year: \(String(year))").monospacedDigit()
                }
                .fixedSize()
                HStack(spacing: 28) {
                    LabeledContent("Cost for the year", value: s.yearCost.currency)
                    LabeledContent("Harvest value", value: s.yearValue.currency)
                    LabeledContent("Return for the year", value: s.yearROI?.percent ?? "—")
                }
                Text("Things that last are spread across the years they'll serve: a $400 bed frame that lasts 10 years counts as $40 a year here. That is the fairer test of whether the garden pays off each season. “Return so far” above starts out negative because builds are paid for up front.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Card("Spending and harvest value over time", symbol: "chart.xyaxis.line") {
                let points = Finance.cumulative(expenses: expenses, plantings: plantings)
                if points.isEmpty {
                    Text("Add expenses here, and record harvests under Yard → Beds, to see the two lines.").foregroundStyle(.secondary)
                } else {
                    Chart(points.indices, id: \.self) { i in
                        LineMark(x: .value("Date", points[i].date), y: .value("Dollars", points[i].total))
                            .foregroundStyle(by: .value("Line", points[i].series))
                            .lineStyle(by: .value("Line", points[i].series))
                            .interpolationMethod(.stepEnd)
                    }
                    .chartForegroundStyleScale(["Invested": Color.orange, "Harvest value": Color.green])
                    .frame(height: 220)
                    Text("The garden has paid for itself where the harvest line climbs above the spending line.").font(.caption).foregroundStyle(.secondary)
                }
            }

            Card("Spending by category", symbol: "chart.bar.fill") {
                let byCat = ExpenseCategory.allCases.map { c in (c, expenses.filter { $0.category == c }.reduce(0) { $0 + $1.amount }) }.filter { $0.1 > 0 }
                if byCat.isEmpty {
                    Text("No expenses yet. Use Add Expense in the toolbar.").foregroundStyle(.secondary)
                } else {
                    Chart(byCat, id: \.0) { c, v in
                        BarMark(x: .value("Dollars", v), y: .value("Category", c.label))
                            .annotation(position: .trailing) { Text(v.currency).font(.caption) }
                    }
                    .frame(height: CGFloat(byCat.count) * 30 + 20)
                }
                Divider()
                LabeledContent("Price of water") {
                    HStack(spacing: 6) {
                        Text("$")
                        NumberField("Dollars per 1,000 gallons of water", value: $waterRate, in: 0...100).labelsHidden()
                            .textFieldStyle(.roundedBorder).frame(width: 70)
                        Text("per 1,000 gallons")
                    }
                }
                Text(s.waterCost > 0
                     ? "The waterings you've recorded add up to about \(s.waterCost.currency) at this price. Your utility bill shows the real price; about $6 is typical in Orlando."
                     : "Used to price the water you record under Care → Water. Your utility bill shows the real price; about $6 is typical in Orlando.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Card("Crops that have earned the most", symbol: "trophy.fill") {
                let byCrop = Dictionary(grouping: Finance.harvestEvents(plantings), by: \.cropID)
                    .map { (id, ev) in (CropDatabase.crop(id)?.name ?? id, ev.reduce(0) { $0 + $1.value }) }
                    .sorted { $0.1 > $1.1 }
                if byCrop.isEmpty { Text("No harvests recorded yet.").foregroundStyle(.secondary) }
                ForEach(byCrop.prefix(8), id: \.0) { name, v in LabeledContent(name, value: v.currency) }
            }

            Card("Ways to get more back", symbol: "lightbulb.fill", tint: .orange) {
                Bullets(items: [
                    "Give the sunniest beds to crops that cost the most at the store: herbs (basil, cilantro, parsley), salad greens, cherry tomatoes, peppers and snap peas. Money → Crop Values ranks every crop.",
                    "Potatoes, cabbage, onions and watermelon are cheap to buy. Grow them for flavor, not for savings.",
                    "Save your own seed and make your own compost. Those are the two repeating costs you can cut to zero.",
                    "Replant as soon as a crop finishes, so beds never sit empty during Florida's long September-to-May season.",
                    "Use drip lines and mulch. Every inch of water you don't have to apply saves money and lowers disease.",
                ])
            }
        }
    }

    /// Selects the expense a search result asked for.
    private func showTarget() {
        guard mode == .expenses, case .expense(let id)? = app.target else { return }
        app.target = nil
        selected = [id]
    }

    // MARK: Ledger

    private var ledger: some View {
        let rows = expenses.sorted(using: sortOrder)
        return Table(rows, selection: $selected, sortOrder: $sortOrder) {
            TableColumn("Date", value: \.date) { e in Text(e.date.formatted(date: .abbreviated, time: .omitted)) }.width(min: 90, ideal: 100)
            TableColumn("Category", value: \.categoryRaw) { e in Label(e.category.label, systemImage: e.category.symbol) }.width(min: 150, ideal: 200)
            TableColumn("Item", value: \.item)
            TableColumn("Bought From", value: \.vendor).width(min: 90, ideal: 130)
            TableColumn("Amount", value: \.amount) { e in Text(e.amount.currency).monospacedDigit() }.width(min: 70, ideal: 90)
            TableColumn("Lasts", value: \.lifespanYears) { e in Text(e.lifespanYears == 1 ? "1 season" : "\(e.lifespanYears) years") }.width(min: 60, ideal: 80)
        }
        .contextMenu(forSelectionType: Expense.ID.self) { ids in
            if ids.count == 1 { Button("Edit…") { edit(ids.first) } }
            if !ids.isEmpty { Button("Delete…", role: .destructive) { pendingDelete = ids; confirmingDelete = true } }
        } primaryAction: { ids in edit(ids.first) }
        .onDeleteCommand { if !selected.isEmpty { pendingDelete = selected; confirmingDelete = true } }
        .overlay {
            if expenses.isEmpty {
                EmptyHint(title: "No expenses yet", symbol: "dollarsign.circle", message: "Use Add Expense in the toolbar for everything you've put into the garden: lumber, soil, watering gear, seeds, plants, fertilizer and tools.")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Text("\(expenses.count) expense\(expenses.count == 1 ? "" : "s"), \(expenses.reduce(0) { $0 + $1.amount }.currency) in all")
                Spacer()
                Text("Double-click a row to change it. Select rows and press Delete to remove them.")
            }
            .font(.callout).foregroundStyle(.secondary)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }

    private func edit(_ id: Expense.ID?) {
        if let e = expenses.first(where: { $0.id == id }) { editing = .existing(e) }
    }
}

/// Add or change one expense. Works on a copy, so Cancel leaves the saved expense exactly as it was.
struct ExpenseEditor: View {
    enum Target: Identifiable {
        case new, existing(Expense)
        var id: String {
            switch self { case .new: "new"; case .existing(let e): "\(e.persistentModelID.hashValue)" }
        }
    }

    let target: Target
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    @State private var category = ExpenseCategory.other
    @State private var item = ""
    @State private var vendor = ""
    @State private var amount: Double?
    @State private var lifespan = ExpenseCategory.other.defaultLifespanYears
    @State private var notes = ""

    private var isNew: Bool { if case .new = target { true } else { false } }

    var body: some View {
        Form {
            Section {
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                Picker("Category", selection: $category) {
                    ForEach(ExpenseCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                TextField("What You Bought", text: $item, prompt: Text("4×8 cedar bed kit"))
                TextField("Bought From", text: $vendor, prompt: Text("Optional"))
                NumberField("Amount ($)", optional: $amount, prompt: "0.00")
            }
            Section {
                Stepper(value: $lifespan, in: 1...30) {
                    LabeledContent("How Long It Lasts", value: lifespan == 1 ? "One season" : "\(lifespan) years")
                }
            } footer: {
                Text("The cost is spread over this many years when Garden OS works out each year's return. Wooden beds last about 7–10 years and drip kits about 5. Seeds, soil and fertilizer are used up in one season.")
            }
            Section {
                TextField("Notes", text: $notes, prompt: Text("Optional"), axis: .vertical).lineLimit(2...4)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .navigationTitle(isNew ? "New Expense" : "Edit Expense")
        .onAppear(perform: load)
        .onChange(of: category) { old, new in
            // Follow the new category's usual lifespan, unless you already set your own.
            if lifespan == old.defaultLifespanYears { lifespan = new.defaultLifespanYears }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Add" : "Save", action: save).disabled((amount ?? 0) <= 0)
            }
        }
    }

    private func load() {
        guard case .existing(let e) = target else { return }
        date = e.date; category = e.category; item = e.item; vendor = e.vendor
        amount = e.amount; lifespan = e.lifespanYears; notes = e.notes
    }

    private func save() {
        guard let amount, amount > 0 else { return }
        let e: Expense
        if case .existing(let existing) = target { e = existing } else { e = Expense(); context.insert(e) }
        e.date = date; e.category = category
        e.item = item.trimmingCharacters(in: .whitespaces).isEmpty ? category.label : item
        e.vendor = vendor; e.amount = amount; e.lifespanYears = lifespan; e.notes = notes
        try? context.save()
        dismiss()
    }
}

struct CropValueView: View {
    let plantings: [Planting]
    @State private var overrides = Finance.priceOverrides
    @State private var sortOrder = [KeyPathComparator(\Row.perMonth, order: .reverse)]
    /// Row order is held still while you type a price, so the row you're editing doesn't jump away.
    @State private var order: [String] = []
    @State private var confirmReset = false

    struct Row: Identifiable {
        let crop: Crop
        let name: String
        let price: Double
        let yield: Double
        let perSqFt: Double
        let perMonth: Double
        var id: String { crop.id }
    }

    private func makeRows() -> [Row] {
        CropDatabase.all.map { c in
            let d = Finance.valueDensity(c)
            return Row(crop: c, name: c.name, price: Finance.price(c.id), yield: Finance.yieldPerPlantLbs[c.id] ?? 1, perSqFt: d.perSqFt, perMonth: d.perSqFtMonth)
        }
    }

    var body: some View {
        let _ = overrides // redraw when a price changes
        let byID = Dictionary(makeRows().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = order.compactMap { byID[$0] }
        VStack(alignment: .leading, spacing: 0) {
            PageHeader("Crop Values", subtitle: "What each crop is worth for the bed space it takes. Click a column heading to rank by it. “Per month” counts how long a crop holds its spot, so it is the best guide to filling your sunniest beds.") {
                Button("Reset Prices…") { confirmReset = true }
                    .disabled(overrides.isEmpty)
                    .help("Go back to Garden OS's own price for every crop")
            }
            .padding(.horizontal, Theme.pagePadding).padding(.top, Theme.pagePadding).padding(.bottom, 14)
            Table(rows, sortOrder: $sortOrder) {
                TableColumn("Crop", value: \.name) { r in
                    HStack(spacing: 6) {
                        Text(r.name)
                        if plantings.contains(where: { $0.cropID == r.crop.id }) {
                            Image(systemName: "leaf.fill").foregroundStyle(.green).help("You've grown this").accessibilityLabel("You've grown this")
                        }
                        Spacer(minLength: 4)
                        TraitTags(traits: .of(r.crop), compact: true)
                    }
                }
                TableColumn("Store Price per Pound", value: \.price) { r in
                    HStack(spacing: 4) {
                        Text("$").foregroundStyle(.secondary)
                        NumberField("Price per pound of \(r.name)", value: Binding(get: { Finance.price(r.crop.id) }, set: { v in
                            var o = Finance.priceOverrides; o[r.crop.id] = v; Finance.priceOverrides = o; overrides = o
                        }), in: 0...500)
                        .labelsHidden()
                        if overrides[r.crop.id] != nil {
                            Image(systemName: "pencil.circle.fill").foregroundStyle(Color.accentColor).help("Your own price").accessibilityLabel("Your own price")
                        }
                    }
                }.width(min: 120, ideal: 150)
                TableColumn("Pounds per Plant", value: \.yield) { r in Text(r.yield.formatted()).monospacedDigit() }.width(min: 90, ideal: 120)
                TableColumn("Per Square Foot, Whole Season", value: \.perSqFt) { r in Text(r.perSqFt.currency).monospacedDigit() }.width(min: 120, ideal: 190)
                TableColumn("Per Square Foot, per Month", value: \.perMonth) { r in Text(r.perMonth.currency).monospacedDigit().fontWeight(.semibold) }.width(min: 120, ideal: 180)
            }
            Text("Prices are rough 2026 grocery-store estimates and the pounds per plant are typical for a home garden. Type over any price to use your own; a pencil marks the ones you've changed.")
                .font(.callout).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.bar)
        }
        .onAppear { resort() }
        .onChange(of: sortOrder) { resort() }
        .confirmationDialog("Reset every crop price?", isPresented: $confirmReset) {
            Button("Reset Prices", role: .destructive) { Finance.priceOverrides = [:]; overrides = [:]; resort() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The \(overrides.count) price\(overrides.count == 1 ? "" : "s") you typed in will be replaced with Garden OS's own estimates.")
        }
    }

    private func resort() { order = makeRows().sorted(using: sortOrder).map(\.id) }
}
