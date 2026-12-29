import Charts
import SwiftUI

/// Reports where a finger taps or slides sideways. A swipe up or down is left for the page to scroll,
/// which a SwiftUI drag gesture in a scrolling page would block.
private struct BarPicker: UIViewRepresentable {
    let choose: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(choose: choose) }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let finger = context.coordinator
        view.addGestureRecognizer(UITapGestureRecognizer(target: finger, action: #selector(Coordinator.moved)))
        let slide = UIPanGestureRecognizer(target: finger, action: #selector(Coordinator.moved))
        slide.delegate = finger
        view.addGestureRecognizer(slide)
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.choose = choose }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var choose: (CGFloat) -> Void
        init(choose: @escaping (CGFloat) -> Void) { self.choose = choose }
        @objc func moved(_ gesture: UIGestureRecognizer) {
            guard [.began, .changed, .ended].contains(gesture.state) else { return }
            choose(gesture.location(in: gesture.view).x)
        }
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let slide = gesture as? UIPanGestureRecognizer else { return true }
            let speed = slide.velocity(in: slide.view)
            return abs(speed.x) > abs(speed.y)
        }
    }
}

@MainActor
struct ActivityView: View {
    @EnvironmentObject private var store: AppStore
    @State private var period = ActivityPeriod.week
    @State private var offset = 0
    @State private var filter: UUID?
    @State private var chartMode = 0
    @State private var selected: Double?
    @State private var share = false
    @State private var edit: KnittingSession?

    init(projectID: UUID? = nil) { _filter = State(initialValue: projectID) }

    private func report(_ now: Date) -> ActivityReport {
        let date = Calendar.current.date(byAdding: period.component, value: offset, to: now) ?? now
        return ActivityReport(data: store.data, period: period, date: date, projectID: filter, now: now)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let summary = report(context.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    HStack {
                        Text("Knitting journal").balletHeading(36, relativeTo: .title)
                        Spacer()
                        Button {
                            share = true
                        } label: {
                            Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44).background(
                                PurlTheme.blush, in: Circle())
                        }.accessibilityLabel("Create story")
                    }
                    Picker("Projects", selection: $filter) {
                        Text("All projects").tag(UUID?.none)
                        ForEach(store.data.projects) { p in Text(p.name).tag(Optional(p.id)) }
                    }.pickerStyle(.menu)
                    Picker("Period", selection: $period) {
                        ForEach(ActivityPeriod.allCases, id: \.self) { p in Text(p.rawValue).tag(p) }
                    }.pickerStyle(.segmented)
                    HStack {
                        Button {
                            offset -= 1
                        } label: {
                            Image(systemName: "chevron.left").frame(width: 40, height: 40)
                        }.accessibilityLabel("Previous period")
                        Spacer()
                        Button(summary.label) { offset = 0 }.font(.faunBold(18, relativeTo: .subheadline))
                            .multilineTextAlignment(.center)
                        Spacer()
                        Button {
                            offset += 1
                        } label: {
                            Image(systemName: "chevron.right").frame(width: 40, height: 40)
                        }.accessibilityLabel("Next period").disabled(offset == 0)
                    }
                    bars(summary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 11) {
                        metric("Rows", String(summary.rows), "number")
                        metric("Time", summary.duration, "clock")
                        metric("Projects worked on", String(summary.projects), "folder")
                        metric("Sessions", String(summary.sessions), "timer")
                        metric("Knitting days", String(summary.days), "heart")
                        metric(
                            period == .day ? "Best hour" : "Best day", summary.best.map { stamp($0.start) } ?? "—",
                            "star")
                    }
                    if let id = filter { paceCard(id, now: context.date) }
                    if period == .month { month(summary) }
                    if let last = store.data.latestSession(for: filter) {
                        Button {
                            edit = last
                        } label: {
                            SessionLabel(session: last, name: store.project(last.projectID)?.name)
                        }.buttonStyle(.plain)
                    }
                    NavigationLink {
                        SessionHistoryView(projectID: filter)
                    } label: {
                        Label("Manage sessions", systemImage: "clock.arrow.circlepath")
                    }
                    Button {
                        share = true
                    } label: {
                        Label("Share this \(period.rawValue.lowercased())", systemImage: "square.and.arrow.up").frame(
                            maxWidth: .infinity)
                    }.buttonStyle(PurlPrimaryButtonStyle())
                    Text(
                        "\(store.data.projects.count) project\(store.data.projects.count == 1 ? "" : "s") in your collection. Figures above count projects with recorded time or rows. Weeks run Monday to Sunday."
                    ).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                    if let since = store.data.statisticsSince {
                        Text(
                            "Detailed records begin \(since.formatted(date:.abbreviated,time:.omitted)). Earlier hours are included in your project totals."
                        ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                    }
                }.padding(18)
            }
        }.background(PurlTheme.background)
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: period) { _, _ in
                offset = 0
                selected = nil
            }
            .onChange(of: offset) { _, _ in selected = nil }
            .onChange(of: filter) { _, _ in selected = nil }
            .onChange(of: store.data.projects.map(\.id)) { _, ids in
                if let id = filter, !ids.contains(id) { filter = nil }
            }
            .sheet(item: $edit) { SessionEditor(original: $0) }
            .sheet(isPresented: $share) { StoryStudio(projectID: filter, report: report(Date())) }
    }

    private func stamp(_ date: Date) -> String {
        period == .day ? date.formatted(.dateTime.hour()) : date.formatted(.dateTime.day().month(.abbreviated))
    }
    private func axis(_ index: Int, report: ActivityReport) -> String {
        guard report.buckets.indices.contains(index) else { return "" }
        let date = report.buckets[index].start
        switch period {
        case .day: return String(Calendar.current.component(.hour, from: date)) + "h"
        case .week: return date.formatted(.dateTime.weekday(.narrow))
        case .month: return String(Calendar.current.component(.day, from: date))
        }
    }
    private func value(_ item: ActivityBucket) -> Double {
        if chartMode == 1 { return Double(max(0, item.rows)) }
        if chartMode == 2 { return Double(item.projects.count) }
        return item.seconds / 60
    }
    /// Stands out from the other bars by being darker, or lighter on a dark background.
    private var chosenBar: Color { PurlTheme.adaptive(Look.palette.deep, dark: Look.palette.inkDark) }
    private func bars(_ summary: ActivityReport) -> some View {
        let tick = period == .week ? 1 : period == .month ? 5 : 4
        let ticks = Array(stride(from: 0, to: summary.buckets.count, by: tick)).map(Double.init)
        let selection = selected.map { Int($0.rounded()) }
        return PurlCard {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Measure", selection: $chartMode) {
                    Text("Minutes").tag(0)
                    Text("Rows").tag(1)
                    Text("Projects").tag(2)
                }.pickerStyle(.segmented)
                Text(
                    chartMode == 0
                        ? summary.duration : chartMode == 1 ? counted(summary.rows, "row") : counted(summary.projects, "project")
                )
                .font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                Chart {
                    ForEach(Array(summary.buckets.enumerated()), id: \.offset) { index, bucket in
                        BarMark(x: .value("Interval", Double(index)), y: .value("Amount", value(bucket)))
                            .cornerRadius(4)
                            .foregroundStyle(selection == index ? chosenBar : PurlTheme.medium)
                            .accessibilityLabel(Text(stamp(bucket.start)))
                            .accessibilityValue(Text("\(ActivityReport.duration(bucket.seconds)), \(counted(bucket.rows, "row"))"))
                    }
                }
                .chartXScale(domain: -0.5...(Double(summary.buckets.count) - 0.5))
                .chartXAxis {
                    AxisMarks(values: ticks) { tickValue in
                        AxisValueLabel { if let n = tickValue.as(Double.self) { Text(axis(Int(n), report: summary)) } }
                    }
                }
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
                .chartOverlay { chart in
                    GeometryReader { area in
                        let choose = { (x: CGFloat) in
                            guard let plot = chart.plotFrame,
                                let bar = chart.value(atX: x - area[plot].minX, as: Double.self)
                            else { return }
                            selected = min(Double(summary.buckets.count - 1), max(0, bar))
                        }
                        BarPicker(choose: choose)
                    }.accessibilityHidden(true)
                }
                .frame(height: 170)
                if let selected = selection, summary.buckets.indices.contains(selected) {
                    let bin = summary.buckets[selected]
                    Text(
                        "\(stamp(bin.start))  ·  \(ActivityReport.duration(bin.seconds))  ·  \(counted(bin.rows, "row"))  ·  \(counted(bin.projects.count, "project"))"
                    ).font(.faunBold(15, relativeTo: .caption))
                } else {
                    Text(period == .day ? "Tap or drag to an hour to see its totals." : "Tap or drag to a day to see its totals.").font(
                        .caption
                    ).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func metric(_ label: String, _ number: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(label, systemImage: symbol).font(.faunBold(15, relativeTo: .caption)).foregroundStyle(PurlTheme.ink).lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(number).font(.system(.title2, design: .rounded, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(15).background(
            PurlTheme.blush, in: RoundedRectangle(cornerRadius: 17))
    }
    @ViewBuilder
    private func paceCard(_ id: UUID, now: Date) -> some View {
        let pace = store.data.recentPace(projectID: id, now: now)
        // A finished project without a pace has no use for the hint.
        if pace != nil || store.project(id)?.review?.completedAt == nil {
            VStack(alignment: .leading, spacing: 9) {
                Label("Recent pace", systemImage: "gauge").font(.faunBold(15, relativeTo: .caption))
                if let pace {
                    Text(pace.label).font(.system(.title3, design: .rounded, weight: .bold))
                }
                Text(
                    pace == nil
                        ? "Keep the timer running and tap after each row. Your pace appears here after a little knitting."
                        : "From your latest rows counted with the timer running. Long breaks are left out."
                ).font(.faun(15, relativeTo: .caption))
            }.foregroundStyle(PurlTheme.ink).frame(maxWidth: .infinity, alignment: .leading).padding(15).background(
                PurlTheme.blush, in: RoundedRectangle(cornerRadius: 17)
            ).accessibilityElement(children: .combine)
        }
    }
    private func month(_ summary: ActivityReport) -> some View {
        let skip = (Calendar.current.component(.weekday, from: summary.interval.start) + 5) % 7
        return PurlCard {
            VStack(spacing: 12) {
                Text("Days on the needles").balletHeading(29)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 9) {
                    ForEach(0..<7, id: \.self) { i in
                        Text(["M", "T", "W", "T", "F", "S", "S"][i]).font(.faunBold(14, relativeTo: .caption2))
                    }
                    ForEach(0..<skip, id: \.self) { _ in Color.clear.frame(height: 24) }
                    ForEach(summary.buckets) { bin in
                        let active = bin.seconds > 0 || bin.rows > 0
                        ZStack {
                            if active {
                                Image(systemName: "heart.fill").font(.system(size: 28)).foregroundStyle(
                                    PurlTheme.babyPink)
                            }
                            Text(bin.start, format: .dateTime.day()).font(.faunBold(15, relativeTo: .caption)).foregroundStyle(
                                active ? PurlTheme.onSoft : PurlTheme.ink)
                        }.frame(height: 29)
                    }
                }
            }
        }
    }
}

extension ActivityReport {
    var label: String {
        switch period {
        case .month: return interval.start.formatted(.dateTime.month(.wide).year())
        case .day: return interval.start.formatted(date: .abbreviated, time: .omitted)
        case .week:
            return interval.start.formatted(.dateTime.day().month(.abbreviated)) + " – "
                + interval.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted)
        }
    }
}

@MainActor
struct SessionLabel: View {
    var session: KnittingSession
    var name: String? = nil
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
            VStack(alignment: .leading, spacing: 5) {
                Text(name.map { "Last session  ·  \($0)" } ?? "Last session").font(.faunBold(18, relativeTo: .subheadline)).lineLimit(1)
                Text(
                    session.start.formatted(date: .abbreviated, time: .shortened) + " – "
                        + session.end.formatted(
                            date: Calendar.current.isDate(session.start, inSameDayAs: session.end)
                                ? .omitted : .abbreviated, time: .shortened)
                ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
            }
            Spacer()
            Text(KnittingClock.formatted(session.duration)).monospacedDigit().font(.faunBold(18, relativeTo: .subheadline))
            Image(systemName: "chevron.right").font(.faun(15, relativeTo: .caption))
        }.padding(14).background(PurlTheme.blush, in: RoundedRectangle(cornerRadius: 17))
    }
}

@MainActor
struct SessionHistoryView: View {
    @EnvironmentObject private var store: AppStore
    var projectID: UUID? = nil
    @State private var editing: KnittingSession?
    var body: some View {
        let history = (store.data.sessions ?? []).filter { projectID == nil || $0.projectID == projectID }.sorted {
            $0.end > $1.end
        }
        List {
            if history.isEmpty { Text("Pause a project timer to record your first session.") }
            ForEach(history) { s in
                Button {
                    editing = s
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(store.project(s.projectID)?.name ?? "Previous project").font(.faunBold(21, relativeTo: .headline))
                        Text(s.start.formatted() + " – " + s.end.formatted()).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                        Text(KnittingClock.formatted(s.duration)).monospacedDigit()
                    }
                }
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle("Sessions").sheet(item: $editing) { SessionEditor(original: $0) }
    }
}

@MainActor
struct SessionEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let original: KnittingSession
    @State private var draft: KnittingSession
    @State private var removing = false
    @State private var issue: String?
    init(original: KnittingSession) {
        self.original = original
        _draft = State(initialValue: original)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Started", selection: $draft.start, in: ...Date())
                    DatePicker("Paused", selection: $draft.end, in: ...Date())
                    LabeledContent("Duration", value: KnittingClock.formatted(draft.duration))
                    if draft.end <= draft.start { Text("The pause must be after the start.").foregroundStyle(.red) }
                    if let issue { Text(issue).foregroundStyle(.red) }
                } footer: {
                    Text(
                        "Changes adjust your project time and activity charts. Knitted rows, notes and stitch counts stay in place."
                    )
                }
                Button("Delete session", role: .destructive) { removing = true }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle("Edit session").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { apply(draft) }.disabled(draft.end <= draft.start || draft.end > Date())
                    }
                }
                .confirmationDialog(
                    "Remove \(KnittingClock.formatted(original.duration)) from your knitting time?",
                    isPresented: $removing, titleVisibility: .visible
                ) {
                    Button("Delete session", role: .destructive) { apply(nil) }
                }
        }
    }
    private func apply(_ value: KnittingSession?) {
        do {
            try store.changeData { try $0.correct(original, replacement: value) }
            dismiss()
        } catch { issue = error.localizedDescription }
    }
}
