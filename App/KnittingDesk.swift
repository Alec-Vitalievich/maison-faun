import SwiftUI

@MainActor
struct KnittingDesk: View {
    @EnvironmentObject private var store: AppStore
    let projectID: UUID
    @State private var frogging: GuideStep?
    @State private var pdfPage: Int?
    @State private var edit: GuideStep?
    @State private var full = false
    @State private var sections = false
    @State private var warn = false
    @State private var session: KnittingSession?
    @State private var notes = false
    @State private var aligning = false
    @State private var choosingSize = false
    @State private var settingRepeats = false
    @State private var repeats = ""
    @State private var betterSections = false
    @AppStorage("readEveryRow") private var readEveryRow = false
    private var reader: RowReader { .shared }

    private var project: KnittingProject? { store.project(projectID) }
    private var charts: [KnittingChart] { project?.charts ?? [] }
    private var active: GuideStep? { project?.pattern?.active }
    var body: some View {
        Group {
            if let p = project, let guide = p.pattern, let step = guide.active {
                VStack(alignment: .leading, spacing: 14) {
                    if betterSections && guide.isDated { rereadCard }
                    header(guide, p, step)
                    if let cast = step.castOn {
                        if !step.instruction.isEmpty { wording(guide.wording(step.instruction)) }
                        CastOnCard(value: cast, suggestedTarget: guide.sizing?.castTarget(step)) { next in
                            change(step.id) {
                                $0.castOn = next
                                $0.lastWorkedAt = Date()
                            }
                        }.disabled(p.review?.completedAt != nil)
                    } else if let c = step.displayChart(in: charts) {
                        // Needle changes and other notes come before the first row.
                        if (step.rowsWorked ?? 0) == 0 && !step.instruction.isEmpty {
                            Text(guide.wording(step.instruction)).font(.faun(20, relativeTo: .body))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        chartArea(step, c)
                    } else {
                        if step.chartID != nil {
                            Label("Chart unavailable · Check Edit section", systemImage: "exclamationmark.triangle")
                        }
                        wording(p.currentInstruction ?? "Open Edit section to add instructions.")
                    }
                    if step.castOn == nil { rowPanel(p, step) }
                    if step.castOn != nil || step.isComplete || p.sectionAtEnd {
                        Button(
                            step.isComplete
                                ? "Choose section" : (guide.steps.last?.id == step.id ? "Finish guide" : "Next section")
                        ) {
                            if step.isComplete { sections = true } else { tryFinish(step) }
                        }.buttonStyle(PurlPrimaryButtonStyle()).disabled(p.review?.completedAt != nil)
                    }
                    deskTools(p, step)
                    if !step.instruction.isEmpty && step.castOn == nil {
                        DisclosureGroup("Full instructions") {
                            Text(guide.wording(step.instruction)).padding(.top, 8).textSelection(.enabled)
                        }
                    }
                    if let tap = step.lastWorkedAt {
                        HStack(spacing: 4) {
                            Text("Last tapped")
                            Text(tap, style: .relative)
                            Text("ago")
                        }.font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                    }
                    if let last = store.data.latestSession(for: projectID) {
                        Button {
                            session = last
                        } label: {
                            SessionLabel(session: last)
                        }.buttonStyle(.plain)
                    }
                    if !p.notes.isEmpty { DisclosureGroup("Project notes") { Text(p.notes).padding(.top, 8) } }
                    Button("Edit section", systemImage: "pencil") { edit = step }
                }.id(step.id)
            }
        }
        .task(id: project?.pattern?.isDated) { await checkSections() }
        .onDisappear { if !full { reader.stop() } }
        .sheet(isPresented: Binding(get: { pdfPage != nil }, set: { if !$0 { pdfPage = nil } })) {
            if let guide = project?.pattern {
                PDFSheet(url: AppStore.patternsDirectory.appendingPathComponent(guide.filename), page: pdfPage ?? 1, projectID: projectID)
            }
        }
        .sheet(item: $frogging) { step in
            FrogSheet(projectID: projectID, step: step)
        }
        .sheet(isPresented: $choosingSize) {
            if let guide = project?.pattern {
                PatternReviewView(projectID: projectID, guide: guide)
            }
        }
        .sheet(isPresented: $sections) { sectionList }
        .sheet(isPresented: $notes) {
            if let c = project?.guideCounter {
                NavigationStack {
                    RowNotesView(projectID: projectID, counterID: c.id)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Close") { notes = false } }
                        }
                }
            }
        }
        .sheet(item: $edit) { step in
            SectionEditor(original: step, charts: charts, pageCount: project?.pattern?.pages.count ?? 1) {
                revised in change(step.id) { $0 = revised }
            }
        }
        .sheet(item: $session) { SessionEditor(original: $0) }
        .alert("How many repeats?", isPresented: $settingRepeats) {
            TextField("Repeats", text: $repeats).keyboardType(.numberPad)
            Button("Save") { if let step = active { change(step.id) { $0.setRepeats(Int(repeats)) } } }
                .disabled(!(1...999).contains(Int(repeats) ?? 0))
            Button("Keep repeating") { if let step = active { change(step.id) { $0.setRepeats(nil) } } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter how many times your pattern works these rows. Choose Keep repeating to go on until you finish the section.")
        }
        .fullScreenCover(isPresented: $full) {
            if let step = active, let c = step.displayChart(in: charts), let guide = project?.pattern {
                VStack(spacing: 8) {
                    HStack {
                        Button("Done") { full = false }
                        Spacer()
                        Text(
                            c.finished
                                ? "Complete" : "Row \(c.currentRow) / \(c.rows)  ·  \(c.rightToLeft ? "←" : "→")"
                        ).font(.faunBold(21, relativeTo: .headline))
                    }.padding(.horizontal)
                    if let p = project, p.sectionAtEnd {
                        stopNote(p, step).padding(.horizontal)
                    } else if let progress = step.repeatProgress(in: charts) {
                        Text("\(progress.title)  ·  \(progress.detail)").font(.faunBold(19, relativeTo: .headline))
                    }
                    GeometryReader { geo in
                        ChartWindow(chart: c, height: geo.size.height).frame(maxHeight: .infinity).id(c.id)
                    }
                    controls(step, guide: guide, expanded: true)
                }.background(PurlTheme.background).modifier(AppNotices(fullScreen: true))
            }
        }
        .confirmationDialog(
            "Finish this section before reaching the target?", isPresented: $warn, titleVisibility: .visible
        ) {
            Button("Finish section") { if let step = active { finish(step) } }
        }
    }

    /// After an update that reads patterns better, offer the new sections for a pattern that is already saved.
    private func checkSections() async {
        betterSections = false
        guard let p = project, let guide = p.pattern, guide.isDated, p.review?.completedAt == nil else { return }
        let charts = charts
        let better = await Task.detached(priority: .userInitiated) { guide.improved(charts: charts) != nil }.value
        guard !Task.isCancelled else { return }
        if better { betterSections = true } else { keepSections() }
    }
    private func keepSections() {
        store.report { try store.changeProject(projectID) { $0.pattern?.builderVersion = GuideBuilder.version } }
    }
    private var rereadCard: some View {
        PurlCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Better instructions are ready", systemImage: "sparkles").font(.faunBold(23, relativeTo: .headline))
                Text(
                    "An earlier version of the app read this pattern, and some sections may be missing or wrong. Update them from your saved pattern. If a photo was added as a chart, or a chart is missing a row, add the pattern again instead."
                ).fixedSize(horizontal: false, vertical: true)
                Text(
                    "Matching sections keep their progress. Check your row and size after updating, especially if a section was split. This replaces section edits. You can restore the old sections in Pattern & guide."
                ).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Update instructions") {
                    store.report {
                        try store.changeProject(projectID) {
                            if let guide = $0.pattern { $0.pattern = guide.rebuilt(charts: $0.charts ?? []) }
                        }
                    }
                }.buttonStyle(PurlPrimaryButtonStyle())
                Button("Keep mine") { keepSections() }.frame(minHeight: 44)
            }
        }
    }

    private func header(_ guide: PatternGuide, _ p: KnittingProject, _ step: GuideStep) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Button {
                    sections = true
                } label: {
                    Label(
                        "Section \((guide.steps.firstIndex(where:{$0.id == step.id}) ?? 0)+1) of \(guide.steps.count)",
                        systemImage: "list.bullet")
                }.font(.faunBold(18, relativeTo: .subheadline))
                Spacer()
                TimerPill(project: p).disabled(p.review?.completedAt != nil)
            }
            HStack {
                Text(guide.wording(step.title)).balletHeading(36, relativeTo: .title).foregroundStyle(
                    PurlTheme.ink)
                Spacer()
                ThreadSketch().frame(width: 98, height: 42).accessibilityHidden(true)
            }
            Button {
                choosingSize = true
            } label: {
                Label(guide.sizing?.selected.map { "Size · " + $0 } ?? "Choose size", systemImage: "ruler")
                    .font(.faunBold(19, relativeTo: .headline))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(PurlTheme.blush, in: Capsule())
            }
            if !guide.sizeNote.isEmpty {
                Text(guide.sizeNote).font(.faun(18, relativeTo: .subheadline)).foregroundStyle(
                    .secondary)
            }
            ProgressView(value: p.completion ?? 0).tint(PurlTheme.thread).accessibilityLabel("Project progress")
            if step.isComplete {
                HStack {
                    Label("Section done", systemImage: "checkmark.seal.fill").foregroundStyle(PurlTheme.sage)
                    Spacer()
                    Button("Reopen") { change(step.id) { $0.isComplete = false } }
                }
            }
        }
    }

    private func chartArea(_ step: GuideStep, _ c: KnittingChart) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if c.name != step.title { Text(c.name).font(.faunBold(21, relativeTo: .headline)) }
            HStack {
                Text(
                    c.finished
                        ? "Chart complete" : "\(c.direction == .round ? "Round" : "Row") \(c.currentRow) of \(c.rows)"
                )
                .font(.faunBold(27, relativeTo: .title2)).fontDesign(.rounded)
                Spacer()
                Button {
                    full = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 42, height: 42)
                }
                .accessibilityLabel("Full screen chart")
            }
            HStack {
                Text(c.rightToLeft ? "← Right to left" : "Left to right →")
                Spacer()
                if let progress = step.repeatProgress(in: charts) { Text(progress.title) }
            }.font(.faunBold(18, relativeTo: .subheadline))
            ChartWindow(chart: c).id(c.id)
            if c.imageFilename != nil {
                Button("Adjust chart", systemImage: "crop") { aligning = true }.sheet(isPresented: $aligning) {
                    ChartAdjustView(chart: c) { crop in
                        var saved = false
                        store.report {
                            try store.changeChart(projectID: projectID, chartID: c.id) {
                                $0.crop = crop
                                $0.alignedOnDesk = true
                            }
                            saved = true
                        }
                        return saved
                    }
                }
            }
            Text("Rose marks your row. Sage shows completed rows. Pinch to zoom or double-tap to reset.").font(
                .faun(15, relativeTo: .caption)
            )
            .foregroundStyle(.secondary)
        }
    }

    private func rowPanel(_ p: KnittingProject, _ step: GuideStep) -> some View {
        VStack(spacing: 6) {
            if p.sectionAtEnd { stopNote(p, step).padding(.bottom, 6) }
            HStack {
                Text(p.sectionAtEnd ? "Section complete" : "Current row")
                    .font(.faunBold(19, relativeTo: .headline))
                Spacer()
                Menu {
                    ForEach(p.counters) { counter in
                        Button {
                            store.report {
                                try store.changeProject(projectID) { $0.linkGuide(to: counter.id) }
                            }
                        } label: {
                            Label(
                                counterTitle(counter, in: p, step: step),
                                systemImage: p.linkRowsToGuide != false && p.guideCounter?.id == counter.id
                                    ? "checkmark" : "number")
                        }
                    }
                } label: {
                    Label(
                        p.linkRowsToGuide == false ? "Link counter" : (p.guideCounter?.name ?? "Counter"),
                        systemImage: "link"
                    )
                    .font(.faunBold(18)).lineLimit(1)
                }.disabled(p.review?.completedAt != nil)
            }
            readingControls(p)
            HStack {
                Button {
                    row(-1, step)
                } label: {
                    Image(systemName: "minus").frame(width: 60, height: 54)
                        .foregroundStyle(PurlTheme.onSoft)
                        .background(PurlTheme.faint, in: Capsule())
                }.disabled((step.rowsWorked ?? 0) == 0).accessibilityLabel("Undo one row")
                Spacer()
                rowAndRepeat(p, step)
                Spacer()
                Button {
                    row(1, step)
                } label: {
                    Image(systemName: "plus").frame(width: 60, height: 54)
                        .foregroundStyle(PurlTheme.onSoft)
                        .background(PurlTheme.medium, in: Capsule())
                }.disabled(p.sectionAtEnd).accessibilityLabel("Complete current row")
                    .accessibilityValue("Row \(step.repeatProgress(in: charts)?.row ?? p.guideRow ?? 1) in \(step.title)")
            }.font(.title2.bold()).buttonStyle(.plain).disabled(p.review?.completedAt != nil || step.isComplete)
            if let progress = step.repeatProgress(in: charts), progress.total != 1, !p.sectionAtEnd {
                VStack(spacing: 3) {
                    if let total = progress.total, total <= 12 {
                        HStack(spacing: 6) {
                            ForEach(0..<total, id: \.self) { n in
                                Circle().fill(n < progress.completed ? PurlTheme.thread : Color.clear)
                                    .overlay(Circle().stroke(PurlTheme.thread, lineWidth: n == progress.completed ? 2.5 : 1))
                                    .frame(width: 11, height: 11)
                            }
                        }.accessibilityHidden(true)
                    }
                    Text("Repeats: \(progress.detail)").font(.faunBold(18, relativeTo: .subheadline))
                }
            }
            if step.target(in: charts) == nil {
                let text = p.pattern?.wording(step.instruction) ?? step.instruction
                if let length = WorkWording.lengthGoal(text) {
                    Label("Knit until it measures \(length), then tap Finish section", systemImage: "ruler")
                        .font(.faunBold(18, relativeTo: .subheadline)).multilineTextAlignment(.center)
                    if let rows = p.rowsForLength {
                        Text("About \(counted(rows, "row")) at your gauge").font(.faunBold(18, relativeTo: .subheadline))
                    }
                } else if let sized = WorkWording.sizedRepeats(text) {
                    Button("Choose your size to count \(sized)", systemImage: "ruler") { choosingSize = true }
                        .font(.faunBold(18, relativeTo: .subheadline))
                }
            }
            if let left = store.data.sectionTimeLeft(projectID: projectID) {
                Text("\(left.text) in this section at your pace")
                    .font(.faunBold(18, relativeTo: .subheadline)).multilineTextAlignment(.center)
                    .accessibilityLabel("\(left.spoken) in this section at your pace")
            }
            HStack {
                Button {
                    store.report { try store.setTimer(projectID: p.id, running: !p.clock.isRunning) }
                } label: {
                    Label(p.clock.isRunning ? "Pause" : (p.clock.elapsed(at: Date()) > 0 ? "Resume" : "Start"),
                          systemImage: p.clock.isRunning ? "pause.fill" : "play.fill")
                        .font(.faunBold(18))
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .foregroundStyle(PurlTheme.onSoft)
                        .background(PurlTheme.pale, in: Capsule())
                }.buttonStyle(.plain).disabled(p.review?.completedAt != nil)
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Total time").font(.faun(15))
                        Text(KnittingClock.formatted(p.clock.elapsed(at: tick.date))).monospacedDigit()
                    }
                }
            }.font(.faun(18))
        }.padding(16).foregroundStyle(PurlTheme.ink)
            .background(PurlTheme.blush, in: RoundedRectangle(cornerRadius: 22))
            .overlay { FaunLace() }
    }

    /// The row on the needles, with the repeat it belongs to beside it.
    @ViewBuilder
    private func rowAndRepeat(_ p: KnittingProject, _ step: GuideStep) -> some View {
        let progress = step.repeatProgress(in: charts)
        let count = p.guideRow ?? 1
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Text(String(progress?.row ?? count)).font(.system(size: 64, weight: .medium, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.45).contentTransition(.numericText())
                    .frame(height: 70)
                if let progress { Text("row of \(progress.rows)").font(.faun(16, relativeTo: .caption)) }
            }.accessibilityElement(children: .ignore)
                .accessibilityLabel(progress.map { "Row \($0.row) of \($0.rows)" } ?? "Row \(count)")
            if let progress {
                Rectangle().fill(PurlTheme.thread.opacity(0.3)).frame(width: 1, height: 62).padding(.top, 8)
                Button {
                    repeats = progress.total.map(String.init) ?? ""
                    settingRepeats = true
                } label: {
                    VStack(spacing: 0) {
                        Text(progress.total.map { "\(progress.current)/\($0)" } ?? String(progress.current))
                            .font(.system(size: 38, weight: .medium, design: .rounded))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.45).contentTransition(.numericText())
                            .frame(height: 70)
                        Label("repeat", systemImage: "pencil").labelStyle(.titleAndIcon).font(.faun(16, relativeTo: .caption))
                    }
                }.accessibilityLabel(progress.title).accessibilityHint("Changes how many repeats this section has")
            }
        }
    }

    /// Says plainly that the section is over, and what comes next.
    private func stopNote(_ p: KnittingProject, _ step: GuideStep) -> some View {
        let progress = step.repeatProgress(in: charts)
        let done = (progress?.completed ?? 0) > 1 ? "all \(progress?.completed ?? 0) repeats done" : "this section is done"
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.seal.fill").font(.title2)
            VStack(alignment: .leading, spacing: 3) {
                Text("Stop here: \(done)").font(.faunBold(21, relativeTo: .headline))
                if let next = p.nextSection, let guide = p.pattern {
                    let stop = next.stopText(in: charts, sizing: guide.sizing)
                    Text("Next: " + guide.wording(next.title) + (stop.map { " · " + $0 } ?? ""))
                        .font(.faun(18, relativeTo: .subheadline))
                }
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(14).foregroundStyle(PurlTheme.onSoft)
            .background(PurlTheme.babyPink, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .combine)
    }

    private func readingControls(_ p: KnittingProject) -> some View {
        HStack {
            Button(reader.speaking ? "Stop" : "Read aloud", systemImage: reader.speaking ? "stop.fill" : "speaker.wave.2") {
                if reader.speaking { reader.stop() } else { reader.say(p.spokenRow()) }
            }
            Spacer()
            Button {
                readEveryRow.toggle()
                if !readEveryRow { reader.stop() }
            } label: {
                Label("Every row", systemImage: readEveryRow ? "checkmark.circle.fill" : "circle")
            }.accessibilityHint("Reads the next row each time you tap plus")
                .accessibilityAddTraits(readEveryRow ? .isSelected : [])
        }.font(.faunBold(18, relativeTo: .subheadline)).buttonStyle(.borderless).frame(minHeight: 44)
    }

    private func counterTitle(_ counter: RowCounter, in p: KnittingProject, step: GuideStep) -> String {
        let shared = p.pattern?.steps.contains { $0.id != step.id && p.dedicatedCounter(for: $0)?.id == counter.id } == true
        return "\(counter.name) · \(counter.value)" + (shared ? " · Shared, separate section rows" : "")
    }

    private func deskTools(_ p: KnittingProject, _ step: GuideStep) -> some View {
        HStack {
            if p.guideCounter != nil {
                Button("Notes", systemImage: "note.text") { notes = true }
                Spacer()
            }
            Button("PDF", systemImage: "doc.text") {
                pdfPage = step.displayChart(in: charts)?.sourcePage ?? step.pageNumber
            }
            if !step.isComplete && step.castOn == nil {
                Spacer()
                Menu("Tools", systemImage: "ellipsis.circle") {
                    Button(step.checkpoint == nil ? "Save checkpoint" : "Replace checkpoint (\(step.checkpoint ?? 0) rows done)") {
                        change(step.id) { $0.checkpoint = $0.rowsWorked ?? 0 }
                    }
                    Button("Frog rows or return to checkpoint", systemImage: "arrow.uturn.backward") { frogging = step }
                        .disabled((step.rowsWorked ?? 0) < 1)
                    if !p.sectionAtEnd {
                        Button("Finish section", systemImage: "checkmark") { tryFinish(step) }
                    }
                }.disabled(p.review?.completedAt != nil)
            }
        }.font(.faunBold(17)).buttonStyle(.borderless)
    }

    private func wording(_ text: String) -> some View {
        Text(text).font(.faun(23, relativeTo: .title3)).lineSpacing(7)
            .multilineTextAlignment(text.count < 220 ? .center : .leading)
            .textSelection(.enabled).padding(22).frame(maxWidth: .infinity, minHeight: 112)
            .background(PurlTheme.blush, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(PurlTheme.thread.opacity(0.6), lineWidth: 1.5))
    }

    private func controls(_ step: GuideStep, guide: PatternGuide, expanded: Bool = false) -> some View {
        let n = step.rowsWorked ?? 0
        let target = step.target(in: charts)
        let complete = target.map { n >= $0 } ?? false
        let last = guide.steps.last?.id == step.id
        return VStack(spacing: 10) {
            if !expanded {
                HStack {
                    Button("Sections", systemImage: "list.bullet") { sections = true }
                    Spacer()
                    if project?.guideCounter != nil {
                        Button("Notes", systemImage: "note.text") { notes = true }
                        Spacer()
                    }
                    Button("PDF", systemImage: "doc.text") {
                        pdfPage = step.displayChart(in: charts)?.sourcePage ?? step.pageNumber
                    }
                }.font(.faunBold(18, relativeTo: .subheadline)).padding(.horizontal, 4)
            }
            HStack(spacing: 9) {
                if step.castOn == nil {
                    Button {
                        row(-1, step)
                    } label: {
                        Image(systemName: "minus").frame(width: 48, height: 48).background(
                            PurlTheme.background, in: Circle())
                    }.disabled(n == 0 || step.isComplete || project?.review?.completedAt != nil).accessibilityLabel("Undo one row")
                }
                if expanded && (step.isComplete || complete) {
                    Button("Back to guide") { full = false }.frame(maxWidth: .infinity).buttonStyle(
                        PurlPrimaryButtonStyle())
                } else if step.isComplete {
                    Button("Choose section") { sections = true }.frame(maxWidth: .infinity).buttonStyle(
                        PurlPrimaryButtonStyle())
                } else if step.castOn != nil || complete {
                    Button {
                        tryFinish(step)
                    } label: {
                        Label(last ? "Finish guide" : "Next section", systemImage: "checkmark").frame(
                            maxWidth: .infinity)
                    }.buttonStyle(PurlPrimaryButtonStyle())
                } else {
                    Button {
                        row(1, step)
                    } label: {
                        Label("Next row", systemImage: "arrow.up").frame(maxWidth: .infinity)
                    }.disabled(project?.review?.completedAt != nil).buttonStyle(PurlPrimaryButtonStyle())
                    if !expanded {
                        Button {
                            tryFinish(step)
                        } label: {
                            Image(systemName: "checkmark").frame(width: 48, height: 48).background(
                                PurlTheme.background, in: Circle())
                        }.accessibilityLabel("Finish section")
                    }
                }
            }
        }.padding(.horizontal, 18).padding(.vertical, 12).background(.regularMaterial)
    }

    private var sectionList: some View {
        NavigationStack {
            List(project?.pattern?.steps ?? []) { step in
                Button {
                    store.report { try store.changeProject(projectID) { $0.pattern?.activeStepID = step.id } }
                    sections = false
                } label: {
                    HStack {
                        Image(
                            systemName: step.isComplete
                                ? "checkmark.circle.fill" : step.id == active?.id ? "circle.inset.filled" : "circle")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(project?.pattern?.wording(step.title) ?? step.title).font(.faunBold(21, relativeTo: .headline))
                            Text(step.castOn.map { "\($0.count) stitch\($0.count == 1 ? "" : "es")" } ?? counted(step.rowsWorked ?? 0, "row")).font(
                                .caption)
                            if let stop = step.stopText(in: charts, sizing: project?.pattern?.sizing) {
                                Text(stop).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if step.chartID != nil { Image(systemName: "square.grid.3x3") }
                    }
                }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle("Sections").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { sections = false } }
        }
    }
    private func change(_ id: UUID, _ update: (inout GuideStep) -> Void) {
        store.report {
            try store.changeProject(projectID) { p in
                if let i = p.pattern?.steps.firstIndex(where: { $0.id == id }) {
                    update(&p.pattern!.steps[i])
                    p.recentUse = Date()
                }
            }
        }
    }
    private func row(_ delta: Int, _ step: GuideStep) {
        store.report { try store.changeData { try $0.workRow(projectID: projectID, stepID: step.id, delta: delta) } }
        if delta > 0, readEveryRow, store.errorMessage == nil { reader.say(project?.spokenRow(afterTap: true)) }
        let before = step.repeatProgress(in: charts)?.completed ?? 0
        let after = active?.repeatProgress(in: charts)?.completed ?? 0
        if delta > 0 && (after > before || project?.sectionAtEnd == true) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }
    private func tryFinish(_ step: GuideStep) {
        if let c = step.castOn, let t = c.target ?? project?.pattern?.sizing?.castTarget(step), c.count != t {
            warn = true
        } else if let t = step.target(in: charts), (step.rowsWorked ?? 0) < t {
            warn = true
        } else {
            finish(step)
        }
    }
    private func finish(_ step: GuideStep) {
        store.report {
            try store.changeProject(projectID) {
                $0.pattern?.finish(step.id)
                $0.recentUse = Date()
            }
        }
    }
}

@MainActor
struct TimerPill: View {
    @EnvironmentObject private var store: AppStore
    let project: KnittingProject
    var body: some View {
        Button {
            store.report { try store.setTimer(projectID: project.id, running: !project.clock.isRunning) }
        } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let time = project.clock.elapsed(at: context.date)
                Label(
                    project.clock.isRunning ? KnittingClock.formatted(time) : (time > 0 ? "Resume timer" : "Start timer"),
                    systemImage: project.clock.isRunning ? "pause.fill" : "play.fill"
                )
                .font(.faunBold(18, relativeTo: .subheadline)).monospacedDigit().lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 14).padding(.vertical, 12).foregroundStyle(PurlTheme.onSoft)
                .background(PurlTheme.babyPink, in: Capsule())
                .accessibilityLabel(project.clock.isRunning ? "Pause timer" : (time > 0 ? "Resume timer" : "Start timer"))
                .accessibilityValue("Total knitting time \(KnittingClock.formatted(time))")
            }
        }
    }
}

private struct ThreadSketch: View {
    var body: some View {
        ZStack(alignment: .trailing) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 29))
                p.addCurve(to: CGPoint(x: 40, y: 22), control1: CGPoint(x: 25, y: 31), control2: CGPoint(x: 27, y: 14))
                p.addCurve(to: CGPoint(x: 19, y: 23), control1: CGPoint(x: 72, y: 45), control2: CGPoint(x: 4, y: 39))
                p.addCurve(to: CGPoint(x: 61, y: 24), control1: CGPoint(x: 28, y: 8), control2: CGPoint(x: 58, y: 27))
            }.stroke(PurlTheme.thread.opacity(0.75), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            FaunPortrait().frame(width: 42, height: 42)
        }
    }
}

private struct FrogSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    let projectID: UUID
    let step: GuideStep
    @State private var count = 1
    @State private var problem: String?
    var body: some View {
        let worked = step.rowsWorked ?? 0
        NavigationStack {
            Form {
                Section(step.title) {
                    Stepper("Undo \(count) rows", value: $count, in: 1...max(1, worked))
                    if let saved = step.checkpoint, saved >= 0, saved < worked {
                        Button("Use checkpoint · \(saved) rows done") { count = worked - saved }
                    }
                    Text("\(worked - count) completed rows will remain. The chart, linked counter, row history and pending reminders will follow.")
                    Button("Undo \(count) rows", role: .destructive) {
                        do {
                            try store.changeData { try $0.rewind(projectID: projectID, section: step.id, from: worked, to: worked - count) }
                            dismiss()
                        } catch { problem = error.localizedDescription }
                    }
                    if let problem { Text(problem) }
                }
            }.navigationTitle("Frog rows")
                .toolbar { Button("Cancel") { dismiss() } }
        }
    }
}
