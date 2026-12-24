import SwiftUI
import UIKit

@main
@MainActor
struct PurlBloomApp: App {
    @StateObject private var store = AppStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [UUID] = []
    @State private var tab = 0

    init() {
        let bar = UINavigationBar.appearance()
        if let title = UIFont(name: "Ballet28pt-Regular", size: 21) { bar.titleTextAttributes = [.font: title, .foregroundColor: UIColor.label] }
        if let large = UIFont(name: "Ballet28pt-Regular", size: 29) { bar.largeTitleTextAttributes = [.font: large, .foregroundColor: UIColor.label] }
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                NavigationStack {
                    HomeView().navigationDestination(for: UUID.self) { ProjectView(projectID: $0) }
                }.tabItem { Label("Home", systemImage: "house") }.tag(0)
                NavigationStack(path: $path) {
                    ProjectListView().navigationDestination(for: UUID.self) { ProjectView(projectID: $0) }
                }.tabItem { Label("Projects", systemImage: "folder") }.tag(1)
                NavigationStack { PatternLibraryView() }.tabItem { Label("Patterns", systemImage: "books.vertical") }
                    .tag(2)
                NavigationStack { YarnStashView() }.tabItem { Label("Stash", systemImage: "shippingbox") }.tag(3)
                NavigationStack { ActivityView() }.tabItem { Label("Progress", systemImage: "chart.bar") }.tag(4)
            }
            .font(.custom("Gaegu-Regular", size: 20, relativeTo: .body))
            .tint(PurlTheme.rose)
            .task { await WeeklyReminder.reconcile(enabled: store.data.preferences?.sundayReminder ?? false) }
            .onChange(of: store.data.preferences?.sundayReminder) { _, enabled in
                Task { await WeeklyReminder.reconcile(enabled: enabled ?? false) }
            }
            .onOpenURL { url in
                guard url.scheme == "purlbloom", url.host == "project",
                    let id = UUID(uuidString: url.lastPathComponent), store.project(id) != nil
                else { return }
                tab = 1
                path = [id]
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await LiveActivityController.shared.refresh() } }
            }
            .modifier(AppNotices())
            .environmentObject(store)
        }
    }
}

/// Shows errors and row notes. A page that covers the whole screen needs its own copy,
/// because an alert from the page underneath would close it.
@MainActor
struct AppNotices: ViewModifier {
    var fullScreen = false
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var notice: AppNotice?

    func body(content: Content) -> some View {
        content
            .onAppear { if fullScreen { store.fullScreenOpen = true } }
            .onDisappear { if fullScreen { store.fullScreenOpen = false } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { showNoticeIfNeeded() }
            }
            .onReceive(store.$data) { _ in DispatchQueue.main.async { showNoticeIfNeeded() } }
            .onReceive(store.$errorMessage) { _ in DispatchQueue.main.async { showNoticeIfNeeded() } }
            .onReceive(store.$fullScreenOpen) { _ in DispatchQueue.main.async { showNoticeIfNeeded() } }
            .alert(
                notice?.title ?? "Atelier de Maison Faun",
                isPresented: Binding(get: { notice != nil }, set: { if !$0 { dismissNotice() } })
            ) {
                Button("Got it", role: .cancel) {}
            } message: {
                Text(notice?.message ?? "")
            }
    }

    private func showNoticeIfNeeded() {
        guard scenePhase == .active, notice == nil, store.fullScreenOpen == fullScreen else { return }
        if let error = store.errorMessage {
            notice = AppNotice(title: "Atelier de Maison Faun", message: error, error: error, reminderIDs: [])
        } else {
            let allReminders = store.data.pendingReminders ?? []
            let reminders = Array(allReminders.prefix(5))
            if !reminders.isEmpty {
                notice = AppNotice(
                    title: allReminders.count > 5 ? "Row notes (5 of \(allReminders.count))" : "A note for this row",
                    message: reminders.map { "\($0.counterName) · row \($0.row)\n\($0.text)" }.joined(
                        separator: "\n\n"), error: nil, reminderIDs: Set(reminders.map(\.id)))
            }
        }
    }

    private func dismissNotice() {
        guard let displayed = notice else { return }
        if let error = displayed.error {
            if store.errorMessage == error { store.errorMessage = nil }
        } else {
            store.report { try store.dismissReminders(ids: displayed.reminderIDs) }
        }
        notice = nil
        DispatchQueue.main.async { showNoticeIfNeeded() }
    }
}

private struct AppNotice {
    var title: String
    var message: String
    var error: String?
    var reminderIDs: Set<UUID>
}

/// "1 project" or "3 projects".
func counted(_ count: Int, _ noun: String) -> String { "\(count) \(noun)\(count == 1 ? "" : "s")" }

@MainActor
enum PurlTheme {
    static let babyPink = Color(chartHex: "F8CDDB")
    static let thread = Color(chartHex: "B95677")
    static let sage = Color(chartHex: "4F806C")
    static let ink = Color(
        uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.98, green: 0.86, blue: 0.91, alpha: 1)
                : UIColor(red: 0.36, green: 0.20, blue: 0.28, alpha: 1)
        })
    static let rose = ink
    static let blush = Color(
        uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.16, green: 0.13, blue: 0.15, alpha: 1)
                : UIColor(red: 1, green: 0.99, blue: 0.992, alpha: 1)
        })
    static let background = Color(
        uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.09, green: 0.07, blue: 0.09, alpha: 1)
                : UIColor(red: 1, green: 0.954, blue: 0.967, alpha: 1)
        })
}

@MainActor
struct PurlPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.fontWeight(.semibold).padding(.horizontal, 16).padding(.vertical, 12)
            .foregroundStyle(Color(red: 0.32, green: 0.16, blue: 0.23))
            .background(
                PurlTheme.babyPink.opacity(enabled ? (configuration.isPressed ? 0.65 : 1) : 0.3),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .opacity(enabled ? 1 : 0.55)
    }
}

@MainActor
struct PurlCard<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        content().padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(PurlTheme.blush, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(PurlTheme.thread.opacity(0.16), lineWidth: 1))
    }
}

struct FawnArt: View {
    var body: some View {
        Image("Fawn").resizable().scaledToFit().accessibilityLabel("A little fawn with a pink bow and yarn")
    }
}

struct Ribbon: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 25, y: 12))
        p.addCurve(to: CGPoint(x: 3, y: 4), control1: CGPoint(x: 13, y: 4), control2: CGPoint(x: 6, y: -3))
        p.addCurve(to: CGPoint(x: 25, y: 12), control1: CGPoint(x: -2, y: 23), control2: CGPoint(x: 15, y: 15))
        p.addCurve(to: CGPoint(x: 47, y: 4), control1: CGPoint(x: 37, y: 1), control2: CGPoint(x: 45, y: -2))
        p.addCurve(to: CGPoint(x: 25, y: 12), control1: CGPoint(x: 52, y: 21), control2: CGPoint(x: 36, y: 17))
        p.addCurve(to: CGPoint(x: 12, y: 29), control1: CGPoint(x: 19, y: 14), control2: CGPoint(x: 20, y: 27))
        p.move(to: CGPoint(x: 25, y: 12))
        p.addCurve(to: CGPoint(x: 38, y: 29), control1: CGPoint(x: 30, y: 13), control2: CGPoint(x: 27, y: 26))
        return p.applying(CGAffineTransform(scaleX: rect.width / 50, y: rect.height / 30))
    }
}

extension Text {
    // Ballet's swashes extend beyond the advance width of the first letter.
    // Leave space inside clipping parents and allow wrapped lines to grow.
    func balletHeading(_ points: CGFloat, relativeTo style: Font.TextStyle = .title2) -> some View {
        self.font(.custom("Ballet28pt-Regular", size: points, relativeTo: style))
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, points * 0.23)
            .padding(.vertical, points * 0.16)
    }
}
