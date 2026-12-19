import SwiftUI

@MainActor
struct YarnStashView: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var editing: YarnEntry?
    @State private var deleting: YarnEntry?
    @State private var inStock = false
    private var yarns: [YarnEntry] {
        (store.data.yarns ?? []).filter {
            (!inStock || $0.skeins > 0)
                && (query.isEmpty
                    || "\($0.name) \($0.brand) \($0.colourway) \($0.fibre) \($0.location)"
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
            if yarns.isEmpty {
                ContentUnavailableView(
                    "A home for your yarn", systemImage: "shippingbox",
                    description: Text(
                        "Add your yarn, colourways and remaining quantities. Fractional skeins are welcome."))
            }
            ForEach(yarns) { yarn in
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
                            Text([yarn.brand, yarn.colourway].filter { !$0.isEmpty }.joined(separator: " · ")).font(
                                .caption
                            ).foregroundStyle(.secondary)
                            Text(
                                "\(yarn.skeins, specifier: "%.2g") skeins · \(yarn.gramsRemaining, specifier: "%.0f") g remaining"
                            ).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption))
                            if !yarn.location.isEmpty { Text(yarn.location).font(.custom("Gaegu-Regular", size: 15, relativeTo: .caption)).foregroundStyle(.secondary) }
                        }
                    }
                }.buttonStyle(.plain).swipeActions { Button("Delete", role: .destructive) { deleting = yarn } }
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
}

@MainActor
private struct YarnEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: YarnEntry
    @State private var newPhotos: [String] = []
    private let oldPhoto: String?
    init(original: YarnEntry) {
        _draft = State(initialValue: original)
        oldPhoto = original.photoFilename
    }
    private var valid: Bool {
        !draft.name.trimmingCharacters(in: .whitespaces).isEmpty
            && [draft.skeins, draft.gramsPerSkein, draft.metresPerSkein].allSatisfy {
                $0.isFinite && (0...1_000_000).contains($0)
            }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Yarn") {
                    TextField("Yarn name", text: $draft.name)
                    TextField("Brand", text: $draft.brand)
                    TextField("Colourway / colour number", text: $draft.colourway)
                    TextField("Dye lot", text: $draft.dyeLot)
                    TextField("Fibre, e.g. 100% silk", text: $draft.fibre)
                    TextField("Weight, e.g. fingering", text: $draft.weight)
                }
                Section("What is left") {
                    LabeledContent("Skeins remaining") {
                        TextField("Skeins", value: $draft.skeins, format: .number).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Grams per skein") {
                        TextField("Grams", value: $draft.gramsPerSkein, format: .number).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Metres per skein") {
                        TextField("Metres", value: $draft.metresPerSkein, format: .number).keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Text(
                        "\(draft.gramsRemaining, specifier: "%.0f") g · \(draft.skeins * draft.metresPerSkein, specifier: "%.0f") m remaining"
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
            }.navigationTitle("Your yarn").toolbar {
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
