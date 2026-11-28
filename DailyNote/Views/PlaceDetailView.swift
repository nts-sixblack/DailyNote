import SwiftData
import SwiftUI

struct PlaceDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let place: Place
    @State private var editing = false
    @State private var confirmingDeletion = false
    @State private var failed = false

    var body: some View {
        List {
            Section("Thông tin") {
                Label(place.status.label, systemImage: place.status.symbol)
                if !place.category.isEmpty {
                    LabeledContent("Loại địa điểm", value: place.category)
                }
                if place.status == .visited, let visitedAt = place.visitedAt {
                    LabeledContent("Ngày ghé", value: visitedAt.formatted(date: .abbreviated, time: .omitted))
                }
                if place.rating > 0 {
                    LabeledContent("Đánh giá") {
                        Label("\(place.rating)/5", systemImage: "star.fill")
                            .accessibilityLabel("\(place.rating) trên 5 sao")
                    }
                }
                if place.budget != .unspecified {
                    LabeledContent("Ngân sách", value: place.budget.label)
                }
            }
            if !place.area.isEmpty || !place.address.isEmpty || place.mapURL != nil {
                Section("Vị trí") {
                    if !place.area.isEmpty { LabeledContent("Khu vực", value: place.area) }
                    if !place.address.isEmpty {
                        Text(place.address).textSelection(.enabled)
                    }
                    if let mapURL = place.mapURL {
                        Link(destination: mapURL) {
                            Label("Mở bản đồ", systemImage: "map")
                        }
                    }
                }
            }
            if !(place.groups ?? []).isEmpty || !place.tags.isEmpty {
                Section("Phân loại") {
                    if let groups = place.groups, !groups.isEmpty {
                        LabeledContent("Nhóm", value: PlaceLabels.sorted(groups.map(\.name)).joined(separator: ", "))
                    }
                    if !place.tags.isEmpty {
                        LabeledContent("Thẻ", value: place.tags.map { "#\($0)" }.joined(separator: " · "))
                    }
                }
            }
            Section("Ghi chú") {
                if place.notes.isEmpty {
                    Button("Thêm ghi chú", systemImage: "square.and.pencil") { editing = true }
                } else {
                    Text(place.notes)
                        .textSelection(.enabled)
                }
            }
            Section {
                Button("Xóa địa điểm", systemImage: "trash", role: .destructive) {
                    confirmingDeletion = true
                }
            }
        }
        .navigationTitle(place.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    update {
                        place.isFavorite.toggle()
                        place.updatedAt = .now
                    }
                } label: {
                    Label(place.isFavorite ? "Bỏ yêu thích" : "Yêu thích",
                          systemImage: place.isFavorite ? "heart.fill" : "heart")
                }
                Button("Sửa", systemImage: "pencil") { editing = true }
            }
        }
        .sheet(isPresented: $editing) { PlaceEditorView(place: place) }
        .confirmationDialog("Xóa địa điểm này?", isPresented: $confirmingDeletion, titleVisibility: .visible) {
            Button("Xóa địa điểm", role: .destructive) {
                if update({ context.delete(place) }) { dismiss() }
            }
        } message: {
            Text("Ghi chú và đánh giá của địa điểm cũng sẽ bị xóa.")
        }
        .alert("Không lưu được thay đổi", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Hãy thử lại.")
        }
    }

    @discardableResult
    private func update(_ change: () -> Void) -> Bool {
        do {
            try context.savePlaceChanges(change)
            return true
        } catch {
            failed = true
            return false
        }
    }
}
