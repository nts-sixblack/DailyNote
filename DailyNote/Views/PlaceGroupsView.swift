import SwiftData
import SwiftUI

struct PlaceGroupsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \PlaceGroup.name) private var groups: [PlaceGroup]
    @State private var editingGroup: PlaceGroup?
    @State private var deletingGroup: PlaceGroup?
    @State private var showsNameEditor = false
    @State private var showsDeleteConfirmation = false
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if groups.isEmpty {
                    ContentUnavailableView("Chưa có nhóm", systemImage: "folder",
                                           description: Text("Tạo nhóm để gom các địa điểm cho từng dịp."))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                ForEach(groups) { group in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(group.name)
                            Text("\(group.places?.count ?? 0) địa điểm")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu("Tùy chọn nhóm", systemImage: "ellipsis.circle") {
                            Button("Đổi tên", systemImage: "pencil") { edit(group) }
                            Button("Xóa nhóm", systemImage: "trash", role: .destructive) {
                                deletingGroup = group
                                showsDeleteConfirmation = true
                            }
                        }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Tùy chọn nhóm \(group.name)")
                        #if os(macOS)
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        #endif
                    }
                }
            }
            .navigationTitle("Quản lý nhóm")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Tạo nhóm", systemImage: "plus") { edit(nil) }
                }
            }
            .alert(editingGroup == nil ? "Tạo nhóm" : "Đổi tên nhóm", isPresented: $showsNameEditor) {
                TextField("Tên nhóm", text: $name)
                Button("Hủy", role: .cancel) {}
                Button("Lưu", action: save)
                    .disabled(PlaceLabels.clean(name).isEmpty)
            }
            .confirmationDialog("Xóa nhóm này?", isPresented: $showsDeleteConfirmation, titleVisibility: .visible,
                                presenting: deletingGroup) { group in
                Button("Xóa nhóm", role: .destructive) {
                    do {
                        try context.savePlaceChanges { context.delete(group) }
                    } catch {
                        self.error = "Chưa xóa được nhóm. Hãy thử lại."
                    }
                }
            } message: { group in
                Text("Các địa điểm trong nhóm “\(group.name)” vẫn được giữ trong danh sách.")
            }
            .alert("Không lưu được thay đổi", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }

    private func edit(_ group: PlaceGroup?) {
        editingGroup = group
        name = group?.name ?? ""
        showsNameEditor = true
    }

    private func save() {
        let cleaned = PlaceLabels.clean(name)
        guard !cleaned.isEmpty else { return }
        if groups.contains(where: { $0.id != editingGroup?.id && PlaceLabels.equal($0.name, cleaned) }) {
            error = "Tên nhóm này đã được sử dụng."
            return
        }
        do {
            try context.savePlaceChanges {
                if let editingGroup {
                    editingGroup.name = cleaned
                } else {
                    context.insert(PlaceGroup(name: cleaned))
                }
            }
        } catch {
            self.error = "Chưa lưu được nhóm. Hãy thử lại."
        }
    }
}
