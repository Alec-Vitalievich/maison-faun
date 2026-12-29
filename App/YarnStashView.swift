import Security
import SwiftUI

enum StashLayout: String, CaseIterable {
    case large = "Large"
    case compact = "Compact"
    case tiles = "Tiles"
    var icon: String {
        switch self {
        case .large: return "rectangle.grid.1x2"
        case .compact: return "list.bullet"
        case .tiles: return "square.grid.3x3"
        }
    }
}

@MainActor
struct YarnStashView: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var editing: YarnEntry?
    @State private var deleting: YarnEntry?
    @State private var inStock = false
    @State private var grouping = "All"
    @AppStorage("stashLayout") private var layout = StashLayout.large
    private var groups: [String: [YarnEntry]] {
        Dictionary(grouping: yarns) { yarn in
            if grouping == "All" { return "All yarns" }
            let key = (grouping == "Brand" ? yarn.brand : yarn.weight).trimmingCharacters(in: .whitespacesAndNewlines)
            return key.isEmpty ? "Unspecified" : key.uppercased()
        }
    }
    private var yarns: [YarnEntry] {
        (store.data.yarns ?? []).filter {
            (!inStock || $0.skeins > 0)
                && (query.isEmpty
                    || "\($0.name) \($0.brand) \($0.colourway) \($0.fibre) \($0.location) \($0.weight) \($0.dyeLot)"
                        .localizedCaseInsensitiveContains(query))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    var body: some View {
        List {
            if layout == .large {
                Section {
                    Text("My yarn stash").font(.faunBold(32, relativeTo: .title))
                    Text(totals)
                    Toggle("Only yarn in stock", isOn: $inStock)
                }.listRowBackground(PurlTheme.blush)
                Picker("Group by", selection: $grouping) {
                    ForEach(["All", "Weight", "Brand"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented)
            }
            if yarns.isEmpty {
                ContentUnavailableView(
                    "A home for your yarn", systemImage: "shippingbox",
                    description: Text(
                        "Add your yarn, colourways and remaining quantities. Fractional skeins are welcome."))
            }
            let sections = groups
            ForEach(sections.keys.sorted(), id: \.self) { key in
                Section {
                    if layout == .tiles {
                        tiles(sections[key] ?? [])
                    } else {
                        ForEach(sections[key] ?? []) { yarn in stashRow(yarn) }
                    }
                } header: {
                    // One group needs no heading of its own, so the totals go here.
                    Text(layout != .large && grouping == "All" ? totals : key).textCase(nil)
                }
            }
        }.modifier(StashDensity(compact: layout != .large))
            .navigationTitle("Stash")
            // A list this short can open with the box half folded, which hides its hint.
            .searchable(
                text: $query, placement: layout == .large ? .automatic : .navigationBarDrawer(displayMode: .always),
                prompt: "Search stash")
            .scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationBarTitleDisplayMode(layout == .large ? .automatic : .inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Size", selection: $layout) {
                            ForEach(StashLayout.allCases, id: \.self) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
                        }
                        Picker("Group by", selection: $grouping) {
                            Text("No groups").tag("All")
                            Text("Weight").tag("Weight")
                            Text("Brand").tag("Brand")
                        }
                        Toggle("Only yarn in stock", isOn: $inStock)
                    } label: {
                        Label("Stash layout", systemImage: layout.icon)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add yarn", systemImage: "plus") { editing = YarnEntry() }
                }
            }
            .sheet(item: $editing) { YarnEditor(original: $0) }
            .confirmationDialog(
                "Remove this yarn from your stash?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete yarn", role: .destructive) {
                    if let yarn = deleting {
                        store.report {
                            try store.changeData { $0.removeYarn(yarn.id) }
                            if let photo = yarn.photoFilename { store.removeUnusedMedia([photo]) }
                        }
                    }
                    deleting = nil
                }
            }
    }
    private var totals: String {
        let all = store.data.yarns ?? []
        let brands = Set(all.map { $0.brand.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })
        let skeins = all.reduce(0) { $0 + $1.skeins }
        let one = (skeins * 10).rounded() == 10
        return YarnWeighing.number(skeins, places: 1) + (one ? " skein · " : " skeins · ")
             + counted(brands.count, "brand")
    }

    @ViewBuilder
    private func picture(_ yarn: YarnEntry, size: CGFloat) -> some View {
        if let photo = yarn.photoFilename {
            SavedPhoto(filename: photo).frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.2))
        } else {
            Image(systemName: "circle.hexagongrid.fill").resizable().scaledToFit().foregroundStyle(PurlTheme.babyPink)
                .padding(size * 0.2).frame(width: size, height: size)
        }
    }

    private func tiles(_ yarns: [YarnEntry]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], alignment: .leading, spacing: 10) {
            ForEach(yarns) { yarn in
                Button {
                    editing = yarn
                } label: {
                    VStack(spacing: 2) {
                        picture(yarn, size: 54)
                        Text(yarn.name).font(.faunBold(15, relativeTo: .caption)).lineLimit(1)
                        Text(yarn.colourway.isEmpty ? yarn.skeinsText() : yarn.colourway)
                            .font(.faun(13, relativeTo: .caption2)).lineLimit(1).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(.plain).contextMenu {
                    Button("Add colourway", systemImage: "paintpalette") { editing = yarn.colourCopy() }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = yarn }
                }
                .accessibilityLabel(
                    [yarn.name, yarn.brand, yarn.colourway, yarn.skeinsText()].filter { !$0.isEmpty }.joined(separator: ", "))
            }
        }.listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
    }

    private func compactLabel(_ yarn: YarnEntry) -> some View {
        HStack(spacing: 10) {
            picture(yarn, size: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(yarn.name).font(.faunBold(18, relativeTo: .subheadline)).lineLimit(1)
                Text([yarn.brand, yarn.colourway].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.faun(14, relativeTo: .caption2)).lineLimit(1).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text(yarn.skeinsText()).font(.faun(15, relativeTo: .caption)).lineLimit(1)
        }.contentShape(Rectangle())
    }

    private func largeLabel(_ yarn: YarnEntry) -> some View {
        HStack(spacing: 14) {
            picture(yarn, size: 68)
            VStack(alignment: .leading, spacing: 5) {
                Text(yarn.name).font(.faunBold(21, relativeTo: .headline))
                Text(
                    [yarn.brand, yarn.weight, yarn.colourway, yarn.dyeLot].filter { !$0.isEmpty }.joined(
                        separator: " · ")
                ).font(
                    .caption
                ).foregroundStyle(.secondary)
                Text(
                    "\(yarn.skeinsText()) · \(YarnWeighing.number(yarn.gramsRemaining, places: 1)) g remaining"
                ).font(.faun(15, relativeTo: .caption))
                if !yarn.location.isEmpty {
                    Text(yarn.location).font(.faun(15, relativeTo: .caption))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func stashRow(_ yarn: YarnEntry) -> some View {
        Button {
            editing = yarn
        } label: {
            if layout == .compact { compactLabel(yarn) } else { largeLabel(yarn) }
        }.buttonStyle(.plain).swipeActions { Button("Delete", role: .destructive) { deleting = yarn } }
            .listRowInsets(
                layout == .compact ? EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 12) : nil)
            .contextMenu {
                Button("Add colourway", systemImage: "paintpalette") { editing = yarn.colourCopy() }
            }
            .swipeActions(edge: .leading) {
                Button("Colourway", systemImage: "plus") { editing = yarn.colourCopy() }.tint(PurlTheme.thread)
            }
    }
}

/// Rows as short as their contents, with little space between groups.
private struct StashDensity: ViewModifier {
    let compact: Bool
    func body(content: Content) -> some View {
        if compact {
            content.environment(\.defaultMinListRowHeight, 34).listSectionSpacing(.compact)
        } else {
            content
        }
    }
}

/// A number you can clear and type again. Each change counts straight away, and only the whole number typed is kept.
@MainActor
private struct AmountField: View {
    let label: String
    @Binding var value: Double
    var ended: () -> Void = {}
    @State private var text = ""
    @FocusState private var focused: Bool
    private var shown: String { YarnWeighing.number(value, places: 3, grouping: false) }
    var body: some View {
        TextField(label, text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($focused)
            .onAppear { if !focused { text = shown } }
            .onChange(of: text) {
                guard focused else { return }
                // Anything that isn’t an amount is out of range, so the yarn can’t be saved until it’s put right.
                value = text.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : YarnWeighing.amount(from: text) ?? -1
            }
            .onChange(of: value) { if !focused && value >= 0 { text = shown } }
            .onChange(of: focused) {
                guard !focused else { return }
                if value >= 0 { text = shown }
                ended()
            }
    }
}

@MainActor
private struct YarnEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: YarnEntry
    @State private var newPhotos: [String] = []
    @State private var lookup = false
    @State private var byWeight = false
    /// The yarn when you started to retype its grams per skein, and what that field says now.
    @State private var beforeRetyping: (yarn: YarnEntry, gramsPerSkein: Double)?
    private let oldPhoto: String?
    init(original: YarnEntry) {
        _draft = State(initialValue: original)
        oldPhoto = original.photoFilename
    }
    private var left: String {
        let skeins = max(0, draft.skeins)
        return YarnWeighing.number(skeins * max(0, draft.gramsPerSkein), places: 1) + " g · "
            + YarnWeighing.number(skeins * max(0, draft.metresPerSkein), places: 0) + " m remaining"
    }
    private var valid: Bool {
        (!byWeight || draft.gramsPerSkein > 0) && !draft.name.trimmingCharacters(in: .whitespaces).isEmpty
            && [draft.skeins, draft.gramsPerSkein, draft.metresPerSkein].allSatisfy {
                $0.isFinite && (0...1_000_000).contains($0)
            }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Find yarn on Ravelry", systemImage: "magnifyingglass") { lookup = true }
                    NavigationLink {
                        SavedYarnList { draft.applySpecs($0) }
                    } label: {
                        Label("Choose a yarn I’ve used", systemImage: "clock.arrow.circlepath")
                    }
                    Text("Long-press any stash entry to add another colourway.").font(.footnote)
                }
                Section("Yarn") {
                    TextField("Yarn name", text: $draft.name)
                    ChoiceField("Brand", text: $draft.brand, options: store.data.yarnOptions(\.brand))
                    ForEach(YarnEntry.suggestions(for: draft, in: store.data.knownYarns)) { yarn in
                        Button {
                            draft.applySpecs(yarn)
                        } label: {
                            Label("Use \(yarn.brand) \(yarn.name)", systemImage: "text.badge.checkmark")
                        }
                    }
                    ChoiceField(
                        "Colourway / colour number", text: $draft.colourway,
                        options: store.data.yarnOptions(\.colourway, for: draft))
                    TextField("Dye lot", text: $draft.dyeLot)
                    ChoiceField("Fibre, e.g. 100% silk", text: $draft.fibre, options: store.data.yarnOptions(\.fibre))
                    ChoiceField("Weight, e.g. fingering", text: $draft.weight, options: store.data.yarnOptions(\.weight))
                }
                Section("What is left") {
                    Picker("Enter remaining quantity", selection: $byWeight) {
                        Text("Skeins").tag(false)
                        Text("Grams").tag(true)
                    }.pickerStyle(.segmented).onChange(of: byWeight) { beforeRetyping = nil }
                    if byWeight {
                        if draft.gramsPerSkein > 0 {
                            LabeledContent("Grams remaining") {
                                AmountField(label: "Grams left", value: $draft.stockGrams)
                            }
                            Text("\(YarnWeighing.number(max(0, draft.skeins), places: 3)) skeins left").font(.caption)
                        } else {
                            Text("Enter grams per skein first.")
                        }
                    } else {
                        LabeledContent("Skeins remaining") {
                            AmountField(label: "Skeins", value: $draft.skeins)
                        }
                    }
                    LabeledContent("Grams per skein") {
                        AmountField(
                            label: "Grams",
                            value: Binding(
                                get: { draft.gramsPerSkein },
                                set: { grams in
                                    // Each digit deleted or typed is a different number, so work from the yarn as it was.
                                    let before = beforeRetyping?.gramsPerSkein == draft.gramsPerSkein
                                        ? beforeRetyping : nil
                                    var kept = before ?? (yarn: draft, gramsPerSkein: draft.gramsPerSkein)
                                    draft.gramsPerSkein = grams
                                    if byWeight {
                                        draft.skeins = kept.yarn.skeins
                                        if kept.yarn.gramsPerSkein > 0 { draft.stockGrams = kept.yarn.gramsRemaining }
                                    }
                                    kept.gramsPerSkein = grams
                                    beforeRetyping = kept
                                }),
                            ended: { if draft.gramsPerSkein > 0 { beforeRetyping = nil } })
                    }
                    LabeledContent("Metres per skein") {
                        AmountField(label: "Metres", value: $draft.metresPerSkein)
                    }
                    Text(
                        left
                    ).font(.faun(15, relativeTo: .caption))
                    ChoiceField("Storage location", text: $draft.location, options: store.data.yarnOptions(\.location))
                    Picker("Using for", selection: $draft.projectID) {
                        Text("No project").tag(Optional<UUID>.none)
                        ForEach(store.data.projects) { Text($0.name).tag(Optional($0.id)) }
                    }
                    Text(
                        "Linking a project doesn’t subtract yarn by itself. After you weigh your yarn in the project, you can update the amount here with a tap."
                    ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                }
                Section("Photo") {
                    if let photo = draft.photoFilename {
                        SavedPhoto(filename: photo).frame(height: 160).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    PhotoInput { bytes in
                        let name = try store.saveImage(bytes)
                        newPhotos.append(name)
                        draft.photoFilename = name
                    }
                    if draft.photoFilename != nil {
                        Button("Remove photo", role: .destructive) { draft.photoFilename = nil }
                    }
                }
                Section("Notes") {
                    TextField("Needles, care instructions or ideas", text: $draft.notes, axis: .vertical)
                }
            }.sheet(isPresented: $lookup) { RavelrySearch(draft: $draft) }
                .scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle("Your yarn").toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            store.report {
                                try store.saveYarn(draft)
                                if let oldPhoto { store.removeUnusedMedia([oldPhoto]) }
                                dismiss()
                            }
                        }.disabled(!valid)
                    }
                }
        }.onDisappear { store.removeUnusedMedia(newPhotos) }
    }
}

/// Everything in the stash, yarns removed from it, and a few to start with.
@MainActor
private struct SavedYarnList: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let choose: (YarnEntry) -> Void
    @State private var query = ""
    var body: some View {
        List(
            store.data.knownYarns.filter {
                query.isEmpty || "\($0.brand) \($0.name) \($0.weight) \($0.fibre)".localizedCaseInsensitiveContains(query)
            }
        ) { yarn in
            Button {
                choose(yarn)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text([yarn.brand, yarn.name].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.faunBold(20, relativeTo: .headline))
                    Text([yarn.weight, yarn.fibre].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .searchable(text: $query, prompt: "Search yarns").navigationTitle("Yarns I’ve used")
            .navigationBarTitleDisplayMode(.inline)
    }
}

private enum YarnKey {
    static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "MaisonFaun.Ravelry",
            kSecAttrAccount as String: "readOnly",
        ]
    }
    static func load() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var output: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &output) == errSecSuccess, let data = output as? Data else {
            return nil
        }
        return data.base64EncodedString()
    }
    static func save(_ bytes: Data) -> Bool {
        var q = query
        q[kSecValueData as String] = bytes
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

@MainActor
private struct RavelrySearch: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: YarnEntry
    @State private var term = ""
    @State private var user = ""
    @State private var password = ""
    @State private var token = YarnKey.load()
    @State private var pasted = ""
    @State private var working = false
    @State private var status = ""
    @State private var matches: [YarnEntry] = []
    private var web: URL {
        var url = URLComponents(string: "https://www.ravelry.com/yarns/search")!
        url.queryItems = [URLQueryItem(name: "query", value: term)]
        return url.url!
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Brand and yarn name") {
                    TextField("Fyberspates Cumulus", text: $term).autocorrectionDisabled()
                        .onChange(of: term) { _, _ in
                            matches = []
                            status = ""
                        }
                    Link("Browse on Ravelry ↗", destination: web)
                }
                DisclosureGroup("Paste listing without API access") {
                    Text(
                        "Copy the weight, meterage, unit weight and fibres from a yarn page. Brand and name come from your yarn form. Review values before saving."
                    ).font(.footnote)
                    TextField("Paste yarn details", text: $pasted, axis: .vertical).lineLimit(2...5)
                    Button("Fill from pasted text") {
                        if let yarn = YarnLookup.pasted(pasted, base: draft) {
                            draft.applySpecs(yarn)
                            dismiss()
                        } else {
                            status = "No yarn details recognised. Include units such as 25 grams or 150 metres."
                        }
                    }.disabled(pasted.isEmpty)
                }
                if token == nil {
                    Section("Connect for automatic fill") {
                        Link(
                            "Ravelry developer settings",
                            destination: URL(string: "https://www.ravelry.com/pro/developer")!)
                        Text(
                            "Use a Basic Auth read-only app’s API credentials. Never enter your personal login. Saved in this device’s Keychain after a successful search."
                        ).font(.footnote)
                        TextField("API username", text: $user).textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("API password", text: $password)
                    }
                }
                Section {
                    Button("Search Ravelry") { Task { await search() } }
                        .disabled(
                            term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || (token == nil && (user.isEmpty || password.isEmpty)))
                    if working { ProgressView() }
                    if !status.isEmpty { Text(status).font(.footnote) }
                }
                ForEach(matches) { yarn in
                    Button {
                        draft.applySpecs(yarn)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(yarn.brand + " · " + yarn.name).bold()
                            Text(yarn.weight + " · " + yarn.fibre)
                            Text("\(YarnWeighing.number(yarn.gramsPerSkein)) g · \(YarnWeighing.number(yarn.metresPerSkein)) m")
                        }
                    }
                }
                if token != nil {
                    Button("Forget API credentials", role: .destructive) {
                        let code = SecItemDelete(YarnKey.query as CFDictionary)
                        if code == errSecSuccess || code == errSecItemNotFound {
                            token = nil
                            matches = []
                            status = ""
                        } else {
                            status = "Could not remove credentials. Please try again."
                        }
                    }
                }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .disabled(working)
                .navigationTitle("Ravelry").navigationBarTitleDisplayMode(.inline)
                .onAppear { term = (draft.brand + " " + draft.name).trimmingCharacters(in: .whitespaces) }
                .toolbar { Button("Close") { dismiss() }.disabled(working) }
        }
    }
    private func request(_ path: String, _ fields: [String: String], _ key: String) async throws -> [YarnLookup.Row] {
        var url = URLComponents(string: "https://api.ravelry.com/" + path)!
        url.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: url.url!, timeoutInterval: 18)
        req.setValue("Basic " + key, forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw PurlError.message(
                "Ravelry could not complete the search. Check your API credentials or try again later.")
        }
        return try YarnLookup.parse(bytes)
    }
    private func search() async {
        working = true
        status = ""
        matches = []
        defer { working = false }
        let bytes = Data((user + ":" + password).utf8)
        let key = token ?? bytes.base64EncodedString()
        do {
            let results = try await request("yarns/search.json", ["query": term, "page_size": "15"], key)
            let ids = results.compactMap { ($0["id"] as? NSNumber)?.stringValue }
            var details = [Int: YarnLookup.Row]()
            if !ids.isEmpty {
                if let rows = try? await request("yarns.json", ["ids": ids.joined(separator: "+")], key) {
                    for row in rows { if let id = row["id"] as? Int { details[id] = row } }
                }
            }
            matches = results.map { row in
                var combined = row
                if let id = row["id"] as? Int, let full = details[id] {
                    combined.merge(full) { old, new in new is NSNull ? old : new }
                }
                return YarnLookup.entry(combined)
            }.filter { !$0.name.isEmpty }
            status =
                matches.isEmpty
                ? "No matches. Try fewer words."
                : "Tap to fill the yarn details. Check missing or zero values against the label."
            if token == nil {
                if YarnKey.save(bytes) {
                    token = key
                    user = ""
                    password = ""
                } else {
                    status += " Credentials could not be saved."
                }
            }
        } catch { status = error.localizedDescription }
    }
}
