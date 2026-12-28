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
        Look.use(AppStore.shared.data.preferences?.appearance)
        // These files hold patterns and photos too, so there are fewer of them.
        AutoBackup.shared.use(.init(title: "Maison Faun backup", every: 12 * 3600, keep: 3) {
            try AppStore.shared.backupMaker(automatic: true)
        })
    }

    private var colourScheme: ColorScheme? {
        switch store.data.preferences?.appearance?.mode ?? .automatic {
        case .automatic: return nil
        case .light: return .light
        case .dark: return .dark
        }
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
            .font(.faun(20, relativeTo: .body))
            // New colours and fonts draw every screen again.
            .id(store.data.preferences?.appearance ?? Appearance())
            .tint(PurlTheme.rose)
            .preferredColorScheme(colourScheme)
            .task { await store.repairCharts() }
            .task { store.warnAboutMissingFiles() }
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
            .modifier(AutoBackups(worthKeeping: store.worthBackingUp))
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
func counted(_ count: Int, _ noun: String, many: String? = nil) -> String { "\(count) \(count == 1 ? noun : many ?? noun + "s")" }

/// The colours and lettering in use. Set before the screens are drawn again.
enum Look {
    private(set) static var current = Appearance()
    private(set) static var palette = Palette.rose

    @MainActor static func use(_ appearance: Appearance?) {
        current = appearance ?? Appearance()
        palette = current.palette
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.font: heading(21), .foregroundColor: UIColor.label]
        bar.largeTitleTextAttributes = [.font: heading(29), .foregroundColor: UIColor.label]
    }

    /// Room for the tail of a last letter such as A, which is about half as wide as the letter is tall.
    static let swashRoom = String(repeating: "\u{00A0}", count: 3)
    /// A page title whose last letter keeps its tail.
    static func title(_ text: String) -> String { current.headings == .script ? text + swashRoom : text }

    private static func heading(_ size: CGFloat) -> UIFont {
        if current.headings == .script, let script = UIFont(name: "Ballet28pt-Regular", size: size) { return script }
        return font(size, bold: true, in: current)
    }

    /// Gaegu is drawn small for its size, so the other fonts step down to match.
    static func font(_ size: CGFloat, bold: Bool, in look: Appearance) -> UIFont {
        let points = size * look.size
        if look.text == .handwritten, let font = UIFont(name: bold ? "Gaegu-Bold" : "Gaegu-Regular", size: points) {
            return font
        }
        let system = UIFont.systemFont(ofSize: points * 0.84, weight: bold ? .semibold : .regular)
        let design: UIFontDescriptor.SystemDesign =
            look.text == .rounded ? .rounded : look.text == .serif ? .serif : .default
        return system.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: 0) } ?? system
    }
}

extension UIFont.TextStyle {
    fileprivate init(_ style: Font.TextStyle) {
        switch style {
        case .largeTitle: self = .largeTitle
        case .title: self = .title1
        case .title2: self = .title2
        case .title3: self = .title3
        case .headline: self = .headline
        case .subheadline: self = .subheadline
        case .callout: self = .callout
        case .footnote: self = .footnote
        case .caption: self = .caption1
        case .caption2: self = .caption2
        default: self = .body
        }
    }
}

extension Font {
    /// The app's text font, following the choice in Settings and the phone's own text size.
    static func faun(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        faun(size, bold: false, relativeTo: style, in: Look.current)
    }
    static func faunBold(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        faun(size, bold: true, relativeTo: style, in: Look.current)
    }
    static func faun(_ size: CGFloat, bold: Bool, relativeTo style: Font.TextStyle, in look: Appearance) -> Font {
        if look.text == .handwritten {
            return .custom(bold ? "Gaegu-Bold" : "Gaegu-Regular", size: size * look.size, relativeTo: style)
        }
        return Font(UIFontMetrics(forTextStyle: UIFont.TextStyle(style)).scaledFont(for: Look.font(size, bold: bold, in: look)))
    }
}

@MainActor
enum PurlTheme {
    static var babyPink: Color { Color(chartHex: Look.palette.soft) }
    static var pale: Color { Color(chartHex: Look.palette.pale) }
    static var faint: Color { Color(chartHex: Look.palette.faint) }
    static var medium: Color { Color(chartHex: Look.palette.medium) }
    static var deep: Color { Color(chartHex: Look.palette.deep) }
    static var onDeep: Color { Color(chartHex: Palette.onDeep) }
    static var onSoft: Color { Color(chartHex: Look.palette.onSoft) }
    static var thread: Color { adaptive(Look.palette.strong, dark: Look.palette.strongDark) }
    static let sage = Color(chartHex: "4F806C")
    static var ink: Color { adaptive(Look.palette.ink, dark: Look.palette.inkDark) }
    static var rose: Color { ink }
    static var blush: Color { adaptive(Look.palette.card, dark: Look.palette.cardDark) }
    static var background: Color { adaptive(Look.palette.page, dark: Look.palette.pageDark) }

    static func adaptive(_ light: String, dark: String) -> Color {
        let light = UIColor(Color(chartHex: light))
        let dark = UIColor(Color(chartHex: dark))
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

@MainActor
struct PurlPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.fontWeight(.semibold).padding(.horizontal, 16).padding(.vertical, 12)
            .foregroundStyle(PurlTheme.onSoft)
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
    // Ballet's swashes reach past the first and last letters. Spaces keep them inside the text's own edges,
    // where they aren't cut off, and wrapped lines can grow.
    func balletHeading(_ points: CGFloat, relativeTo style: Font.TextStyle = .title2) -> some View {
        let script = Look.current.headings == .script
        let words = script ? Text("\u{00A0}\(self)\(Look.swashRoom)") : self
        return words.font(
            script
                ? .custom("Ballet28pt-Regular", size: points * Look.current.size, relativeTo: style)
                : .faunBold(points * 0.92, relativeTo: style)
        )
        .lineSpacing(4)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, script ? points * 0.05 : 0)
        .padding(.vertical, script ? points * 0.16 : 3)
    }
}
