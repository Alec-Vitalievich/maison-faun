import Security
import SwiftUI

@MainActor
struct YarnStashView: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var editing: YarnEntry?
    @State private var deleting: YarnEntry?
    @State private var inStock = false
    @State private var grouping = "All"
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
            Section {
                let all = store.data.yarns ?? []
                Text("My yarn stash").font(.custom("Gaegu-Bold", size: 32, relativeTo: .title)).fontDesign(.rounded)
                Text(
                    "\(all.reduce(0) { $0 + $1.skeins }, specifier: "%.1f") skeins · \(Set(all.map { $0.brand.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }).count) brands"
                )
                Toggle("Only yarn in stock", isOn: $inStock)
            }.listRowBackground(PurlTheme.blush)
            Picker("Group by", selection: $grouping) {
                ForEach(["All", "Weight", "Brand"], id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented)
            if yarns.isEmpty {
                ContentUnavailableView(
                    "A home for your yarn", systemImage: "shippingbox",
                    description: Text(
                        "Add your yarn, colourways and remaining quantities. Fractional skeins are welcome."))
            }
            let sections = groups
            ForEach(sections.keys.sorted(), id: \.self) { key in
                Section(key) {
                    ForEach(sections[key] ?? []) { yarn in stashRow(yarn) }
                }
            }
        }.navigationTitle("Stash").searchable(text: $query, prompt: "Search yarn, colour or location")
            .scrollContentBackground(.hidden).background(PurlTheme.background)
            .toolbar { Button("Add yarn", systemImage: "plus") { editing = YarnEntry() } }
            .sheet(item: $editing) { YarnEditor(original: $0) }
            .confirmationDialog(
                "Remove this yarn from your stash?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete yarn", role: .destructive) {
                    if let yarn = deleting {
                        store.report {
                            try store.changeData { $0.yarns?.removeAll { $0.id == yarn.id } }
                            if let photo = yarn.photoFilename { store.removeUnusedMedia([photo]) }
                        }
                    }
                    deleting = nil
                }
            }
    }
    private func stashRow(_ yarn: YarnEntry) -> some View {
        Button {
            editing = yarn
        } label: {
            HStack(spacing: 14) {
                if let photo = yarn.photoFilename {
                    SavedPhoto(filename: photo).frame(width: 68, height: 68).clipShape(
                        RoundedRectangle(cornerRadius: 14))
                } else {
                    Image(systemName: "circle.hexagongrid.fill").font(.largeTitle).foregroundStyle(
                        PurlTheme.babyPink
                    ).frame(width: 68, height: 68)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(yarn.name).font(.custom("Gaegu-Bold", size: 21, relativeTo: .headline))
                    Text(
                        [yarn.brand, yarn.weight, yarn.colourway, yarn.dyeLot].filter { !$0.isEmpty }.joined(
                            separator: " · ")
                    ).font(
                        .caption
                    ).foregroundStyle(.secondary)
                    Text(
                        "\(yarn.skeins, specifier: "%.2g") skeins · \(yarn.gramsRemaining, specifier: "%.1f") g remaining"
                    ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption))
                    if !yarn.location.isEmpty {
                        Text(yarn.location).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }.buttonStyle(.plain).swipeActions { Button("Delete", role: .destructive) { deleting = yarn } }

            .contextMenu {
                Button("Add colourway", systemImage: "paintpalette") { editing = yarn.colourCopy() }
            }
            .swipeActions(edge: .leading) {
                Button("Colourway", systemImage: "plus") { editing = yarn.colourCopy() }.tint(PurlTheme.thread)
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
    private let oldPhoto: String?
    init(original: YarnEntry) {
        _draft = State(initialValue: original)
        oldPhoto = original.photoFilename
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
                    Menu("Use saved yarn or starter") {
                        ForEach(YarnEntry.catalogue(store.data.yarns ?? [])) { yarn in
                            Button(yarn.brand + " · " + yarn.name) { draft.applySpecs(yarn) }
                        }
                    }
                    Text("Long-press any stash entry to add another colourway.").font(.footnote)
                }
                Section("Yarn") {
                    TextField("Yarn name", text: $draft.name)
                    TextField("Brand", text: $draft.brand)
                    TextField("Colourway / colour number", text: $draft.colourway)
                    TextField("Dye lot", text: $draft.dyeLot)
                    TextField("Fibre, e.g. 100% silk", text: $draft.fibre)
                    TextField("Weight, e.g. fingering", text: $draft.weight)
                }
                Section("What is left") {
                    Picker("Enter remaining quantity", selection: $byWeight) {
                        Text("Skeins").tag(false)
                        Text("Grams").tag(true)
                    }.pickerStyle(.segmented)
                    if byWeight {
                        if draft.gramsPerSkein > 0 {
                            LabeledContent("Grams remaining") {
                                TextField("Grams left", value: $draft.stockGrams, format: .number).keyboardType(
                                    .decimalPad
                                ).multilineTextAlignment(.trailing)
                            }
                            Text("\(draft.skeins,specifier: "%.3f") skeins left").font(.caption)
                        } else {
                            Text("Enter grams per skein first.")
                        }
                    } else {
                        LabeledContent("Skeins remaining") {
                            TextField("Skeins", value: $draft.skeins, format: .number).keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    LabeledContent("Grams per skein") {
                        TextField(
                            "Grams",
                            value: Binding(
                                get: { draft.gramsPerSkein },
                                set: { grams in
                                    let left = draft.gramsRemaining
                                    let known = draft.gramsPerSkein > 0
                                    draft.gramsPerSkein = grams
                                    if byWeight && known && grams > 0 { draft.stockGrams = left }
                                }), format: .number
                        ).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Metres per skein") {
                        TextField("Metres", value: $draft.metresPerSkein, format: .number).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Text(
                        "\(draft.gramsRemaining, specifier: "%.1f") g · \(draft.skeins * draft.metresPerSkein, specifier: "%.0f") m remaining"
                    ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption))
                    TextField("Storage location", text: $draft.location)
                    Picker("Using for", selection: $draft.projectID) {
                        Text("No project").tag(Optional<UUID>.none)
                        ForEach(store.data.projects) { Text($0.name).tag(Optional($0.id)) }
                    }
                    Text(
                        "Update the quantity after using yarn. Linking a project does not subtract yarn automatically."
                    ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary)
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
                            Text("\(yarn.gramsPerSkein,specifier:"%g") g · \(yarn.metresPerSkein,specifier:"%g") m")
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
            }.disabled(working)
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
