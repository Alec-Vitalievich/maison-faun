import SwiftUI

@MainActor
struct RowNotesView: View {
    @EnvironmentObject private var store: AppStore
    let projectID: UUID
    let counterID: UUID
    @State private var editing: RowNote?
    private var counter: RowCounter? { store.project(projectID)?.counters.first { $0.id == counterID } }
    var body: some View {
        List {
            Section {
                Text(
                    "Attach a reminder to a row number, such as ‘change colour’ or ‘start waist shaping’. It appears when you count up to that number."
                ).font(.faun(18, relativeTo: .subheadline))
                Text(
                    "While locked, the note is shown in the Live Activity and kept for a pop-up when you return to the app. Editing a count manually does not trigger notes."
                ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
            }
            Section("Your row reminders") {
                ForEach((counter?.rowNotes ?? []).sorted { $0.row < $1.row }) { note in
                    Button {
                        editing = note
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Row \(note.row)" + (note.repeatEvery.map { $0 == 1 ? " · every row" : " · every \($0) rows" } ?? "")).font(
                                .headline)
                            Text(note.text).font(.faun(18, relativeTo: .subheadline)).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }.buttonStyle(.plain)
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                store.report {
                                    try store.changeProject(projectID) { project in
                                        guard let c = project.counters.firstIndex(where: { $0.id == counterID }) else {
                                            return
                                        }
                                        project.counters[c].rowNotes?.removeAll { $0.id == note.id }
                                    }
                                }
                            }
                        }
                }
                Button("Add row reminder", systemImage: "plus") {
                    editing = RowNote(row: (counter?.value ?? 0) + 1, text: "")
                }
            }
        }.scrollContentBackground(.hidden).background(PurlTheme.background)
            .navigationTitle("Row reminders").navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editing) { RowNoteEditor(projectID: projectID, counterID: counterID, original: $0) }
    }
}

@MainActor
private struct RowNoteEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    let counterID: UUID
    let original: RowNote
    @State private var row: String
    @State private var repeatEvery: String
    @State private var message: String
    init(projectID: UUID, counterID: UUID, original: RowNote) {
        self.projectID = projectID
        self.counterID = counterID
        self.original = original
        _row = State(initialValue: String(original.row))
        _message = State(initialValue: original.text)
        _repeatEvery = State(initialValue: original.repeatEvery.map(String.init) ?? "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("When") {
                    LabeledContent("First row") {
                        TextField("20", text: $row).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Repeat every") {
                        TextField("Once only", text: $repeatEvery).keyboardType(.numberPad).multilineTextAlignment(
                            .trailing)
                    }
                    Text(
                        "For the end of a 20-row repeat, use first row 20 and repeat every 20. It will remind you at 20, 40, 60…"
                    ).font(.faun(15, relativeTo: .caption)).foregroundStyle(.secondary)
                }
                Section("Your note") { TextEditor(text: $message).frame(minHeight: 150) }
            }.scrollContentBackground(.hidden).background(PurlTheme.background)
                .navigationTitle("Row note").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            store.report {
                                var note = original
                                note.row = Int(row) ?? 1
                                note.repeatEvery = Int(repeatEvery)
                                note.text = message.trimmingCharacters(in: .whitespacesAndNewlines)
                                try store.changeProject(projectID) { project in
                                    guard let c = project.counters.firstIndex(where: { $0.id == counterID }) else {
                                        return
                                    }
                                    var notes = project.counters[c].rowNotes ?? []
                                    if let n = notes.firstIndex(where: { $0.id == note.id }) {
                                        notes[n] = note
                                    } else {
                                        notes.append(note)
                                    }
                                    project.counters[c].rowNotes = notes
                                }
                                dismiss()
                            }
                        }.disabled(
                            Int(row).map { (1...999_999).contains($0) } != true
                                || (!repeatEvery.isEmpty && Int(repeatEvery).map { (1...999_999).contains($0) } != true)
                                || message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
    }
}
