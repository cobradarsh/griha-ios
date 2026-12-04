import SwiftUI

struct NotesView: View {
    @EnvironmentObject var store: Store
    @State private var filter: String? = nil
    @State private var query = ""
    @State private var editing: Note?
    @State private var deleting: Note?

    private var tags: [String] { store.data.floorsTopDown.map { $0.id } + [Note.buildingTag] }

    private var notes: [Note] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return store.notes(tagged: filter).filter { q.isEmpty || $0.text.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Chip(label: "All", selected: filter == nil) { filter = nil }
                            ForEach(tags, id: \.self) { t in
                                Chip(label: store.tagName(t), symbol: t == Note.buildingTag ? "building.2.fill" : nil,
                                     color: store.tagColor(t), selected: filter == t) { filter = filter == t ? nil : t }
                            }
                        }
                    }
                    if notes.isEmpty {
                        empty
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(notes) { n in
                                Button { editing = n } label: { NoteCard(note: n) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button { store.togglePin(n.id) } label: {
                                            Label(n.pinned ? "Unpin" : "Pin to top", systemImage: n.pinned ? "pin.slash" : "pin")
                                        }
                                        Button(role: .destructive) { deleting = n } label: { Label("Delete", systemImage: "trash") }
                                    }
                            }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 30)
            }
            .screen()
            .navigationTitle("Notes")
            .searchable(text: $query, prompt: "Search notes")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { editing = Note(tags: filter.map { [$0] } ?? []) } label: {
                        Image(systemName: "square.and.pencil").font(.system(size: 17, weight: .semibold))
                    }
                }
            }
            .sheet(item: $editing) { n in
                NoteEditor(note: n, isNew: !store.data.notes.contains { $0.id == n.id })
            }
            .confirmationDialog("Delete this note?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete note", role: .destructive) {
                    if let n = deleting { store.deleteNote(n.id) }
                    deleting = nil
                }
            } message: { Text("“\(deleting?.title ?? "")” can't be brought back.") }
            .onChange(of: store.openNote) { n in
                if let n = n { editing = n; store.openNote = nil }
            }
            .onAppear {
                if let n = store.openNote { editing = n; store.openNote = nil }
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Glyph(symbol: "note.text", size: 64)
            Text(filter == nil ? "Keep anything worth remembering" : "Nothing tagged \(store.tagName(filter!)) yet")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
            Text("Repairs promised, deposit details, who to call. Tag a note with floors to find it on that floor's page.")
                .font(.system(size: 13)).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
            GhostButton(title: "New note", symbol: "square.and.pencil") { editing = Note(tags: filter.map { [$0] } ?? []) }
                .padding(.top, 6)
        }
        .padding(.vertical, 30)
        .padding(.horizontal, 10)
    }
}

struct NoteCard: View {
    @EnvironmentObject var store: Store
    let note: Note

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(note.title.isEmpty ? "Untitled" : note.title)
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(2)
                Spacer()
                if note.pinned { Image(systemName: "pin.fill").font(.system(size: 12)).foregroundStyle(Theme.gold) }
            }
            if !note.body.isEmpty {
                Text(note.body).font(.system(size: 14)).foregroundStyle(Theme.dim).lineLimit(3)
            }
            HStack(spacing: 6) {
                ForEach(note.tags, id: \.self) { t in
                    Text(store.tagName(t))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(store.tagColor(t))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(store.tagColor(t).opacity(0.14)))
                }
                Spacer()
                Text(Dates.short(note.updated)).font(.system(size: 11)).foregroundStyle(Theme.faint)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

struct NoteEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var note: Note
    let isNew: Bool
    @State private var confirmDelete = false
    @FocusState private var focused: Bool

    init(note: Note, isNew: Bool) {
        _note = State(initialValue: note)
        self.isNew = isNew
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(text: "Tag floors")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.data.floorsTopDown.map { $0.id } + [Note.buildingTag], id: \.self) { t in
                            Chip(label: store.tagName(t), symbol: note.tags.contains(t) ? "checkmark" : nil,
                                 color: store.tagColor(t), selected: note.tags.contains(t)) { toggle(t) }
                        }
                    }
                }
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $note.text)
                        .focused($focused)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.text)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                    if note.text.isEmpty {
                        Text("The first line is the title.\nRepairs promised, deposit paid, who to call…")
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.faint)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 18)
                            .allowsHitTesting(false)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
            }
            .padding(16)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(isNew ? "New note" : "Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.foregroundStyle(Theme.gold) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.gold)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { note.pinned.toggle() } label: {
                        Label(note.pinned ? "Pinned" : "Pin", systemImage: note.pinned ? "pin.fill" : "pin")
                    }
                    .foregroundStyle(Theme.gold)
                    Spacer()
                    if !isNew {
                        Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                            .foregroundStyle(Theme.red)
                    }
                }
            }
            .confirmationDialog("Delete this note?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete note", role: .destructive) {
                    store.deleteNote(note.id)
                    dismiss()
                }
            } message: { Text("It can't be brought back.") }
            .onAppear { if isNew { focused = true } }
        }
    }

    private func toggle(_ t: String) {
        if let i = note.tags.firstIndex(of: t) { note.tags.remove(at: i) } else { note.tags.append(t) }
    }

    private func save() {
        let text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            // An emptied note is left as it was; deleting is the bin button's job.
            dismiss()
            return
        }
        var n = note
        n.text = text
        store.saveNote(n)
        dismiss()
    }
}
