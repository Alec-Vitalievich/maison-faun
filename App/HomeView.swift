import PhotosUI
import UIKit
import SwiftUI
import UserNotifications

@MainActor
struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @State private var settings = false
    @State private var adding = false
    @State private var importing = false
    @State private var showProject = false
    @State private var created: UUID?
    @State private var appearance: KnittingProject?
    private var current: KnittingProject? {
        store.data.projects.first { $0.clock.isRunning }
            ?? store.data.projects.filter { $0.review?.completedAt == nil && $0.onHold != true }.max {
                $0.lastUsed < $1.lastUsed
            }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                garden
                if let project = current {
                    currentCard(project)
                } else {
                    VStack(spacing: 12) {
                        Text("What shall we knit?").balletHeading(32, relativeTo: .title2)
                        Button {
                            newScan()
                        } label: {
                            Label("Start with a pattern", systemImage: "doc.viewfinder").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PurlPrimaryButtonStyle())
                        Button("Create a blank project") { adding = true }.font(.faunBold(18, relativeTo: .subheadline))
                    }.padding(.vertical, 8)
                }
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let week = ActivityReport(data: store.data, period: .week, date: context.date, now: context.date)
                    VStack(alignment: .leading, spacing: 10) {
                        NavigationLink {
                            ActivityView()
                        } label: {
                            HStack {
                                Text("This week").balletHeading(32, relativeTo: .title2)
                                Spacer()
                                Text("Progress").font(.faun(18, relativeTo: .subheadline))
                                Image(systemName: "chevron.right").font(.faun(15, relativeTo: .caption))
                            }
                        }.buttonStyle(.plain)
                        NavigationLink {
                            ActivityView()
                        } label: {
                            PurlCard {
                                VStack(spacing: 15) {
                                    HStack(spacing: 16) {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(week.duration).font(.system(.title, design: .rounded, weight: .bold))
                                                .lineLimit(1).minimumScaleFactor(0.65)
                                            Text("\(counted(week.rows, "row"))  ·  \(counted(week.projects, "project"))").font(.faun(15, relativeTo: .caption))
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        HStack(alignment: .bottom, spacing: 6) {
                                            ForEach(week.buckets) { bin in
                                                Capsule().fill(
                                                    Calendar.current.isDateInToday(bin.start)
                                                        ? PurlTheme.thread : PurlTheme.babyPink
                                                )
                                                .frame(
                                                    width: 10,
                                                    height: 5 + 44
                                                        * CGFloat(bin.seconds / max(1, week.best?.seconds ?? 0)))
                                            }
                                        }.frame(height: 50, alignment: .bottom)
                                    }
                                    Divider()
                                    HeartWeek(week: week, date: context.date)
                                }
                            }
                        }.buttonStyle(.plain)
                        let t = KnittingStreak.totals(days: store.data.knittingDays ?? [], now: context.date)
                        HStack {
                            Label("\(t.current)-day streak", systemImage: "heart.fill")
                            Spacer()
                            if (store.data.knittingDays ?? []).contains(KnittingStreak.dayKey(context.date)) {
                                Text("Best  ·  \(counted(t.best, "day"))")
                            } else {
                                Button("I knitted today") { store.report { try store.markKnittedToday() } }
                            }
                        }.font(.faunBold(16, relativeTo: .footnote)).padding(.horizontal, 6)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    Button {
                        newScan()
                    } label: {
                        tool("doc.viewfinder", "Scan pattern")
                    }
                    if let p = current {
                        NavigationLink {
                            CastOnView(projectID: p.id)
                        } label: {
                            tool("plus.circle", "Cast on")
                        }
                        NavigationLink(value: p.id) { tool("number", "Counters") }
                    } else {
                        Button {
                            adding = true
                        } label: {
                            tool("plus", "New project")
                        }
                    }
                    NavigationLink {
                        CalculatorView(projectID: current?.id)
                    } label: {
                        tool("ruler", "Calculator")
                    }
                }.buttonStyle(.plain)
                if let last = store.data.latestSession() {
                    NavigationLink {
                        SessionHistoryView()
                    } label: {
                        SessionLabel(session: last, name: store.project(last.projectID)?.name)
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 18).padding(.bottom, 28).padding(.top, 12)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            masthead.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6)
                .background(PurlTheme.background)
        }
        .foregroundStyle(PurlTheme.ink)
        .background(PurlTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $settings) { PreferencesView() }
        .sheet(item: $appearance) { ProjectAppearanceView(projectID: $0.id) }
        .sheet(isPresented: $adding) { NewProjectView() }
        .sheet(isPresented: $importing, onDismiss: { if created != nil { showProject = true } }) {
            PatternSetup(projectID: nil) { created = $0 }
        }
        .navigationDestination(isPresented: $showProject) { if let created { ProjectView(projectID: created) } }
    }

    private func newScan() {
        created = nil
        importing = true
    }
    private var masthead: some View {
        HStack(spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    Text("Atelier de Maison Faun").balletHeading(27, relativeTo: .title)
                    Ribbon().stroke(PurlTheme.thread, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                        .frame(width: 23, height: 16).rotationEffect(.degrees(9))
                }.fixedSize()
                Text("Atelier de Maison Faun").balletHeading(28, relativeTo: .title)
                    .lineLimit(2).minimumScaleFactor(0.72).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            Button {
                adding = true
            } label: {
                Image(systemName: "plus").font(.system(size: 19)).frame(width: 44, height: 44).background(PurlTheme.blush, in: Circle())
            }
            .accessibilityLabel("New project")
            Button {
                settings = true
            } label: {
                Image(systemName: "gearshape").font(.system(size: 19)).frame(width: 44, height: 44).background(
                    PurlTheme.blush, in: Circle())
            }
            .accessibilityLabel("Settings")
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(AppStore.homePhotoKey) private var bannerRevision = ""
    private var garden: some View {
        VStack(spacing: 12) {
            HomeBanner(revision: bannerRevision)
            HStack(spacing: 12) {
                FawnArt().frame(width: 82, height: 82)
                let name = store.data.preferences?.name
                VStack(alignment: .leading, spacing: 4) {
                    TimelineView(.periodic(from: .now, by: 300)) { context in
                        Text(UserPreferences.greeting(hour: Calendar.current.component(.hour, from: context.date), name: name))
                            .balletHeading(32, relativeTo: .headline)
                            .foregroundStyle(PurlTheme.ink).lineLimit(2).minimumScaleFactor(0.78)
                    }
                    if name?.isEmpty ?? true {
                        Button("Add your name") { settings = true }
                            .font(.faun(18, relativeTo: .subheadline))
                            .frame(minHeight: 44)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
    private func place(_ step: GuideStep, in project: KnittingProject) -> String {
        guard let progress = step.repeatProgress(in: project.charts ?? []), progress.total != 1 else {
            return "Row \(project.guideRow ?? 1)"
        }
        return "\(progress.title), row \(progress.row)"
    }
    private func currentCard(_ project: KnittingProject) -> some View {
        // The largest text sizes need the full width, so the photo goes underneath.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 16))
        return VStack(alignment: .leading, spacing: 12) {
            layout {
                VStack(alignment: .leading, spacing: 7) {
                    Text(project.clock.isRunning ? "TIMER RUNNING" : "ON MY NEEDLES").tracking(1.3).font(
                        .caption2.bold())
                    Text(project.name).balletHeading(32, relativeTo: .title2).lineLimit(3).minimumScaleFactor(0.75)
                    if let step = project.pattern?.active {
                        Text(
                            (project.pattern?.wording(step.title) ?? step.title)
                                + (step.castOn == nil
                                    ? "  ·  " + place(step, in: project) : "  ·  \(step.castOn?.count ?? 0) sts")
                        ).font(.faun(18, relativeTo: .subheadline)).lineLimit(2)
                    } else {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text(
                                "\(counted(project.rowCounter?.value ?? 0, "row"))  ·  \(ActivityReport.duration(project.clock.elapsed(at: context.date)))"
                            ).font(.faun(18, relativeTo: .subheadline))
                        }
                    }
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Button {
                    appearance = project
                } label: {
                    Group {
                        if let file = project.coverFilename {
                            SavedPhoto(filename: file, framing: project.framing)
                        } else {
                            ProjectIconView(icon: project.icon ?? .sweater).padding(17).background(PurlTheme.blush)
                        }
                    }.frame(width: 90, height: 90).clipShape(RoundedRectangle(cornerRadius: 18))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "camera.fill").font(.faun(15, relativeTo: .caption)).padding(7).background(
                                PurlTheme.blush, in: Circle()
                            ).offset(x: 3, y: 3)
                        }
                }.accessibilityLabel("Change project photo")
            }
            if let fraction = project.completion {
                HStack {
                    ProgressView(value: fraction).tint(PurlTheme.thread).accessibilityLabel("Project progress")
                    Text(fraction, format: .percent.precision(.fractionLength(0))).font(.faunBold(15, relativeTo: .caption))
                        .monospacedDigit()
                }
            }
            NavigationLink {
                ProjectView(projectID: project.id)
            } label: {
                Label("Continue knitting", systemImage: "play.fill").font(.faunBold(21, relativeTo: .headline)).frame(maxWidth: .infinity).padding(
                    .vertical, 13
                )
                .foregroundStyle(PurlTheme.onDeep).background(PurlTheme.deep, in: Capsule())
            }.buttonStyle(.plain)
        }.padding(20).background(PurlTheme.babyPink.opacity(0.42), in: RoundedRectangle(cornerRadius: 24))
            .overlay(
                RoundedRectangle(cornerRadius: 20).inset(by: 6).stroke(
                    PurlTheme.thread.opacity(0.47), style: StrokeStyle(lineWidth: 1, dash: [3, 4])))
    }
    private func tool(_ symbol: String, _ name: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: symbol).font(.faun(24, relativeTo: .title3)).foregroundStyle(PurlTheme.thread)
            Text(name).font(.faunBold(16, relativeTo: .footnote)).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, minHeight: 81).background(PurlTheme.blush, in: RoundedRectangle(cornerRadius: 17))
    }
}

@MainActor
struct HeartWeek: View {
    @EnvironmentObject private var store: AppStore
    let week: ActivityReport
    let date: Date
    var body: some View {
        HStack(spacing: 2) {
            ForEach(week.buckets) { item in
                let worked = (store.data.knittingDays ?? []).contains(KnittingStreak.dayKey(item.start))
                VStack(spacing: 3) {
                    Text(item.start, format: .dateTime.weekday(.narrow)).font(.faunBold(14, relativeTo: .caption2))
                    ZStack {
                        Image(systemName: worked ? "heart.fill" : "heart").font(.system(size: 28))
                            .foregroundStyle(worked ? PurlTheme.babyPink : PurlTheme.thread.opacity(0.22))
                        Text(item.start, format: .dateTime.day()).font(.faunBold(14, relativeTo: .caption2)).offset(y: -1)
                            .foregroundStyle(worked ? PurlTheme.onSoft : PurlTheme.ink)
                    }.frame(height: 32)
                }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
                    .accessibilityValue(worked ? "Knitted" : "No knitting logged")
            }
        }
    }
}
@MainActor
private struct PreferencesView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppStore.homePhotoKey) private var bannerRevision = ""
    @State private var selection: PhotosPickerItem?
    @State private var name = ""
    @State private var sunday = false
    @State private var loaded = false
    @State private var simple = false
    @State private var saving = false
    @State private var look = Appearance()
    var body: some View {
        NavigationStack {
            Form {
                Section("Make yourself at home") {
                    TextField("Your name (optional)", text: $name)
                    NavigationLink {
                        AppearanceView(look: $look)
                    } label: {
                        Label("Colours & fonts", systemImage: "paintpalette")
                    }
                }
                Section {
                    Toggle("Sunday summary reminder", isOn: $sunday)
                    Text(
                        "An optional reminder each Sunday at 7 pm invites you to open Progress. The current totals are calculated when you open the app."
                    ).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                }
                Section("Home screen photo") {
                    HomeBanner(revision: bannerRevision)
                    let hasPhoto = !bannerRevision.isEmpty
                    PhotosPicker(selection: $selection, matching: .images) {
                        Label(hasPhoto ? "Replace photo" : "Choose photo", systemImage: "photo")
                    }
                    if hasPhoto {
                        Button("Remove photo", role: .destructive) {
                            store.report {
                                if FileManager.default.fileExists(atPath: HomeBanner.url.path) {
                                    try FileManager.default.removeItem(at: HomeBanner.url)
                                }
                                bannerRevision = ""
                                selection = nil
                            }
                        }
                    }
                }.task(id: selection) {
                    guard let selection else { return }
                    do {
                        guard let bytes = try await selection.loadTransferable(type: Data.self) else {
                            throw PurlError.message("Could not read this photo.")
                        }
                        try Task.checkCancellation()
                        let jpeg = try MediaFiles.normalizedJPEG(bytes)
                        try FileManager.default.createDirectory(at: HomeBanner.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try jpeg.write(to: HomeBanner.url, options: .atomic)
                        bannerRevision = UUID().uuidString
                    } catch {
                        if !Task.isCancelled { store.report { throw error } }
                    }
                }
                Section("Lock Screen compatibility") {
                    Toggle("Simple Lock Screen timer", isOn: $simple)
                    Text(
                        "If a running timer still prevents the card from appearing on your iOS version, enable this and restart the controls. The timer keeps counting; its Lock Screen number refreshes when you tap a control or return to the app."
                    ).font(.faun(16, relativeTo: .footnote)).foregroundStyle(.secondary)
                }
                BariStoreUpdates()
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle("Settings").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { save() }.disabled(saving)
                }
            }.onAppear {
                guard !loaded else { return }
                loaded = true
                let prefs = store.data.preferences ?? UserPreferences()
                name = prefs.name
                sunday = prefs.sundayReminder
                simple = prefs.simpleLockScreenTimer
                look = prefs.appearance ?? Appearance()
            }
        }
    }
    private func save() {
        saving = true
        Task { @MainActor in
            defer { saving = false }
            do {
                // A reminder that can’t be set up doesn’t stop the other settings from being saved.
                var refused: String?
                do { try await WeeklyReminder.configure(enabled: sunday) } catch {
                    refused = error.localizedDescription
                    sunday = false
                }
                try store.changeData {
                    var prefs = $0.preferences ?? UserPreferences()
                    prefs.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
                    prefs.sundayReminder = sunday
                    prefs.simpleLockScreenTimer = simple
                    $0.preferences = prefs
                }
                dismiss()
                let chosen = look == Appearance() ? nil : look
                if chosen != store.data.preferences?.appearance {
                    // The whole app is drawn again, so let this page close first.
                    try? await Task.sleep(for: .milliseconds(500))
                    try store.changeData { $0.preferences?.appearance = chosen }
                }
                if let refused {
                    try? await Task.sleep(for: .milliseconds(500))
                    store.errorMessage = refused + " Your other settings are saved."
                }
            } catch { store.errorMessage = error.localizedDescription }
        }
    }
}

enum WeeklyReminder {
    static func reconcile(enabled: Bool) async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        if !enabled || settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            try? await configure(enabled: enabled)
        }
    }
    static func configure(enabled: Bool) async throws {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["purlbloom.sunday"])
        guard enabled else { return }
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            throw PurlError.message(
                "Notifications are disabled. You can still read Progress anytime, or enable notifications in iPhone Settings."
            )
        }
        let content = UNMutableNotificationContent()
        content.title = "Your knitting week"
        content.body = "Open Maison Faun → Progress for your hours, rows and weekly comparison."
        content.sound = .default
        var components = DateComponents()
        components.weekday = 1
        components.hour = 19
        components.minute = 0
        try await center.add(
            UNNotificationRequest(
                identifier: "purlbloom.sunday", content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true)))
    }
}

// Only contacts the public release feed when the user asks.
private struct PublishedVersions: Decodable {
    struct App: Decodable {
        struct Release: Decodable { let version: String }
        let bundleIdentifier: String
        let versions: [Release]
    }
    let apps: [App]
}

@MainActor
private struct BariStoreUpdates: View {
    private let source = "https://raw.githubusercontent.com/Alec-Vitalievich/maison-faun/gh-pages/source.json"
    private let bundle = "com.jan.purlbloom2026"
    private let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    @State private var checking = false
    @State private var message = ""
    @State private var available = false

    var body: some View {
        Section {
            LabeledContent("Installed version", value: current)
            Button(checking ? "Checking…" : "Check for updates") {
                Task { await check() }
            }.disabled(checking)
            if !message.isEmpty { Text(message).font(.footnote) }
            if available {
                Button("Open in BariStore") {
                    let command = "baristore open sourceapp " + source + " " + bundle
                    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
                    if let escaped = command.addingPercentEncoding(withAllowedCharacters: allowed),
                       let url = URL(string: "ashell://" + escaped) {
                        UIApplication.shared.open(url) { opened in
                            if !opened { message = "Open BariStore and add the source from the installation guide." }
                        }
                    }
                }
            }
            Link("Installation guide", destination: URL(string: "https://alec-vitalievich.github.io/maison-faun/#install")!)
        } header: { Text("App updates") }
          footer: { Text("Checks GitHub on request. Back up first and keep your existing signing team and app ID in BariStore.") }
    }

    private func check() async {
        checking = true
        available = false
        message = ""
        defer { checking = false }
        do {
            let request = URLRequest(url: URL(string: source)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let feed = try JSONDecoder().decode(PublishedVersions.self, from: data)
            guard let latest = feed.apps.first(where: { $0.bundleIdentifier == bundle })?.versions.first?.version else {
                message = "No IPA has been published yet."
                return
            }
            guard latest.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil else {
                throw URLError(.cannotParseResponse)
            }
            available = latest.compare(current, options: .numeric) == .orderedDescending
            message = available ? "Version \(latest) is available." : "No newer version is available."
        } catch {
            message = "Couldn’t check for updates. Try again later or check BariStore."
        }
    }
}

private struct HomeBanner: View {
    static var url: URL { AppStore.homePhotoURL }
    let revision: String
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let image {
                Color.clear.aspectRatio(2.6, contentMode: .fit)
                    .overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: 23))
            } else { Color.clear.frame(height: 0) }
        }.task(id: revision) {
            image = revision.isEmpty ? nil : UIImage(contentsOfFile: Self.url.path)
        }
    }
}
