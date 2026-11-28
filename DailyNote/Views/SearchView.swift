import SwiftData
import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<Note> { !$0.isTrashed }, sort: \Note.updatedAt, order: .reverse) private var notes: [Note]
    @Query(sort: \Place.updatedAt, order: .reverse) private var places: [Place]
    @State private var query = ""

    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var results: [Note] {
        let q = searchTerm
        guard !q.isEmpty else { return Array(notes.prefix(20)) }
        let tag = q.hasPrefix("#") ? String(q.dropFirst()).lowercased() : nil
        return notes.filter { note in
            if let tag { return note.tags.contains { $0.hasPrefix(tag) } }
            return note.title.localizedStandardContains(q)
                || note.body.localizedStandardContains(q)
                || (note.items ?? []).contains { $0.text.localizedStandardContains(q) }
                || (note.folder?.name.localizedStandardContains(q) ?? false)
        }
    }

    var body: some View {
        let noteResults = results
        let isBrowsing = searchTerm.isEmpty
        let placeResults = isBrowsing ? [] : places.filter { $0.matches(searchTerm) }
        List {
            if !noteResults.isEmpty {
                Section {
                    ForEach(noteResults) { note in
                        Button {
                            model.open(note)
                        } label: {
                            NoteRow(note: note)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(isBrowsing ? "Ghi chú gần đây" : "Ghi chú")
                }
            }
            if !placeResults.isEmpty {
                Section("Địa điểm") {
                    ForEach(placeResults) { place in
                        NavigationLink {
                            PlaceDetailView(place: place)
                        } label: {
                            PlaceRow(place: place)
                        }
                    }
                }
            }
        }
        .overlay {
            if noteResults.isEmpty && placeResults.isEmpty {
                if isBrowsing {
                    ContentUnavailableView("Chưa có ghi chú gần đây", systemImage: "magnifyingglass")
                } else {
                    ContentUnavailableView {
                        Label("Không có kết quả", systemImage: "magnifyingglass")
                    } description: {
                        Text("Thử tìm bằng từ khóa hoặc thẻ khác.")
                    }
                }
            }
        }
        .navigationTitle("Tìm kiếm")
        .searchable(text: $query, prompt: "Tìm ghi chú, việc cần làm, địa điểm, #thẻ")
    }
}
