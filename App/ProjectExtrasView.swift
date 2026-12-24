import SwiftUI

@MainActor
struct ProjectIconView: View {
    let icon: ProjectIcon
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 100
            var transform = CGAffineTransform(scaleX: scale, y: scale)
            transform.tx = (size.width - 100 * scale) / 2
            transform.ty = (size.height - 100 * scale) / 2
            var path = Path()
            func outline(_ points: [CGPoint], close: Bool = true) {
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
                if close { path.closeSubpath() }
            }
            switch icon {
            case .sweater, .cardigan:
                outline([
                    CGPoint(x: 34, y: 20), CGPoint(x: 20, y: 26), CGPoint(x: 7, y: 51), CGPoint(x: 22, y: 59),
                    CGPoint(x: 30, y: 43), CGPoint(x: 30, y: 84), CGPoint(x: 70, y: 84), CGPoint(x: 70, y: 43),
                    CGPoint(x: 78, y: 59), CGPoint(x: 93, y: 51), CGPoint(x: 80, y: 26), CGPoint(x: 66, y: 20),
                    CGPoint(x: 59, y: 31), CGPoint(x: 41, y: 31),
                ])
                if icon == .cardigan { outline([CGPoint(x: 50, y: 32), CGPoint(x: 50, y: 84)], close: false) }
            case .scarf:
                outline([
                    CGPoint(x: 20, y: 14), CGPoint(x: 73, y: 14), CGPoint(x: 73, y: 41), CGPoint(x: 59, y: 41),
                    CGPoint(x: 59, y: 86), CGPoint(x: 41, y: 86), CGPoint(x: 41, y: 41), CGPoint(x: 20, y: 41),
                ])
                outline(
                    [CGPoint(x: 20, y: 41), CGPoint(x: 20, y: 72), CGPoint(x: 37, y: 72), CGPoint(x: 37, y: 41)],
                    close: false)
            case .beanie:
                path.addRoundedRect(
                    in: CGRect(x: 20, y: 29, width: 60, height: 51), cornerSize: CGSize(width: 28, height: 28))
                path.addRoundedRect(
                    in: CGRect(x: 16, y: 65, width: 68, height: 21), cornerSize: CGSize(width: 5, height: 5))
                path.addEllipse(in: CGRect(x: 41, y: 12, width: 18, height: 18))
            case .socks:
                outline([
                    CGPoint(x: 44, y: 14), CGPoint(x: 74, y: 14), CGPoint(x: 74, y: 67), CGPoint(x: 39, y: 88),
                    CGPoint(x: 19, y: 77), CGPoint(x: 44, y: 54),
                ])
            case .mittens:
                path.addRoundedRect(
                    in: CGRect(x: 30, y: 20, width: 43, height: 64), cornerSize: CGSize(width: 20, height: 20))
                path.addRoundedRect(
                    in: CGRect(x: 13, y: 42, width: 23, height: 34), cornerSize: CGSize(width: 11, height: 11))
            case .shawl:
                outline([CGPoint(x: 7, y: 22), CGPoint(x: 93, y: 22), CGPoint(x: 50, y: 89)])
                outline([CGPoint(x: 50, y: 25), CGPoint(x: 50, y: 83)], close: false)
            case .blanket:
                path.addRoundedRect(
                    in: CGRect(x: 14, y: 14, width: 72, height: 72), cornerSize: CGSize(width: 8, height: 8))
                for x in [38, 62] {
                    outline([CGPoint(x: CGFloat(x), y: 15), CGPoint(x: CGFloat(x), y: 85)], close: false)
                }
                for y in [38, 62] {
                    outline([CGPoint(x: 15, y: CGFloat(y)), CGPoint(x: 85, y: CGFloat(y))], close: false)
                }
            case .toy:
                for rect in [
                    CGRect(x: 18, y: 14, width: 22, height: 22), CGRect(x: 60, y: 14, width: 22, height: 22),
                    CGRect(x: 23, y: 22, width: 54, height: 46), CGRect(x: 24, y: 58, width: 52, height: 31),
                ] { path.addEllipse(in: rect) }
            case .other:
                path.addEllipse(in: CGRect(x: 15, y: 15, width: 70, height: 70))
                outline([CGPoint(x: 21, y: 63), CGPoint(x: 69, y: 23)], close: false)
                outline([CGPoint(x: 29, y: 74), CGPoint(x: 78, y: 35)], close: false)
            }
            let transformed = path.applying(transform)
            context.fill(transformed, with: .color(PurlTheme.babyPink.opacity(0.35)))
            context.stroke(
                transformed, with: .color(PurlTheme.ink),
                style: StrokeStyle(lineWidth: 3 * scale, lineCap: .round, lineJoin: .round))
        }.accessibilityLabel(icon.title)
    }
}

@MainActor
struct ProjectIconPicker: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: ProjectIcon
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 12) {
            ForEach(ProjectIcon.allCases) { icon in
                Button {
                    selection = icon
                } label: {
                    VStack(spacing: 5) {
                        ProjectIconView(icon: icon).frame(width: 40, height: 40)
                        Text(icon.title).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption))
                    }.frame(maxWidth: .infinity).padding(8)
                        // The chosen icon sits on pale pink in both appearances.
                        .environment(\.colorScheme, selection == icon ? .light : colorScheme)
                        .background(
                            selection == icon ? PurlTheme.babyPink : Color.clear, in: RoundedRectangle(cornerRadius: 14)
                        )
                }.buttonStyle(.plain).accessibilityAddTraits(selection == icon ? .isSelected : [])
            }
        }
    }
}

@MainActor
struct ProjectCover: View {
    @EnvironmentObject private var store: AppStore
    let project: KnittingProject
    @State private var customizing = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                if let file = project.coverFilename {
                    SavedPhoto(filename: file, framing: project.framing)
                } else {
                    LinearGradient(
                        colors: [PurlTheme.babyPink, Color(red: 1, green: 0.96, blue: 0.97)], startPoint: .topLeading,
                        endPoint: .bottomTrailing)
                    ProjectIconView(icon: project.icon ?? .sweater).frame(width: 96, height: 96).frame(
                        maxWidth: .infinity, maxHeight: .infinity
                    ).environment(\.colorScheme, .light)
                }
                Button {
                    customizing = true
                } label: {
                    Label("Cover & icon", systemImage: "camera").font(.custom("Gaegu-Bold", size: 15, relativeTo: .caption)).padding(10)
                        .background(.regularMaterial, in: Capsule())
                }
                .padding(12).foregroundStyle(PurlTheme.ink)
            }.frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 22))
            HStack {
                ProjectIconView(icon: project.icon ?? .sweater).frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.name).balletHeading(32, relativeTo: .title2)
                    if project.review?.completedAt != nil {
                        Label("Finished", systemImage: "checkmark.seal").font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary)
                    }
                }
            }
        }.sheet(isPresented: $customizing) { ProjectAppearanceView(projectID: project.id) }
    }
}

@MainActor
struct ProjectAppearanceView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    var body: some View {
        NavigationStack {
            Form {
                Section("Project icon") {
                    ProjectIconPicker(
                        selection: Binding(
                            get: { store.project(projectID)?.icon ?? .sweater },
                            set: { icon in store.report { try store.changeProject(projectID) { $0.icon = icon } } }))
                }
                Section("Cover photo") {
                    if let file = store.project(projectID)?.coverFilename {
                        CoverEditor(filename: file, crop: store.project(projectID)?.framing ?? CoverFraming()) { crop in
                            store.report { try store.changeProject(projectID) { $0.framing = crop } }
                        }.id(file)
                    }
                    PhotoInput { try store.setCover(projectID: projectID, bytes: $0) }
                    if store.project(projectID)?.coverFilename != nil {
                        Button("Remove cover", role: .destructive) {
                            store.report { try store.setCover(projectID: projectID, bytes: nil) }
                        }
                    }
                }
            }.navigationTitle("Make it yours").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

@MainActor
struct StreakCard: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let days = store.data.knittingDays ?? []
            let totals = KnittingStreak.totals(days: days, now: context.date)
            let today = days.contains(KnittingStreak.dayKey(context.date))
            VStack(alignment: .leading, spacing: 8) {
                Label("\(totals.current)-day knitting streak", systemImage: "sparkles").font(.custom("Gaegu-Bold", size: 21, relativeTo: .headline))
                Text("Best: \(totals.best) days · \(Set(days).count) knitting days").font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(
                    .secondary)
                Button(today ? "Today is counted ✓" : "I knitted today") {
                    store.report { try store.markKnittedToday() }
                }
                .disabled(today).buttonStyle(.bordered)
                Text(
                    "Counter increases, chart progress and starting the timer count today. You can also record a day spent knitting away from your phone."
                ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary)
            }.padding(.vertical, 8)
        }
    }
}

@MainActor
struct ProjectReviewView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    @State private var review: ProjectReview
    @State private var completed: Bool
    init(project: KnittingProject) {
        projectID = project.id
        _review = State(initialValue: project.review ?? ProjectReview())
        _completed = State(initialValue: project.review?.completedAt != nil)
    }
    var body: some View {
        Form {
            Section("How was the knitting?") {
                HStack {
                    ForEach(1...5, id: \.self) { value in
                        Button {
                            review.rating = value
                        } label: {
                            Image(systemName: value <= review.rating ? "heart.fill" : "heart").font(.custom("Gaegu-Regular", size: 27, relativeTo: .title2))
                                .foregroundStyle(PurlTheme.ink).frame(minWidth: 42, minHeight: 44)
                        }.buttonStyle(.plain).accessibilityLabel("Rate \(value) out of 5")
                    }
                }
                Text("Enjoyment: \(review.rating) / 5").font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary)
                Picker("Difficulty", selection: $review.difficulty) {
                    Text("1 · Very easy").tag(1)
                    Text("2 · Easy").tag(2)
                    Text("3 · Moderate").tag(3)
                    Text("4 · Challenging").tag(4)
                    Text("5 · Very difficult").tag(5)
                }
                Picker("Would I make it again?", selection: $review.makeAgain) {
                    ForEach(MakeAgain.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            Section("Notes for next time") { TextEditor(text: $review.notes).frame(minHeight: 150) }
            Section {
                Toggle("Project is finished", isOn: $completed)
                Text("Saving a finished project pauses its timer. You can return here to reopen it.").font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption))
                    .foregroundStyle(.secondary)
            }
            Button("Save review") {
                store.report {
                    try store.changeProject(projectID) {
                        $0.review = review
                        $0.review?.completionOnly = nil
                        $0.setFinished(completed)
                    }
                    dismiss()
                }
            }.buttonStyle(PurlPrimaryButtonStyle())
        }.navigationTitle("Project reflections").navigationBarTitleDisplayMode(.inline)
    }
}
