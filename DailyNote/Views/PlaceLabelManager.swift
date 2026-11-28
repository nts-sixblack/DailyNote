import SwiftData
import SwiftUI

struct PlaceLabelManager: View {
    enum Kind: Identifiable {
        case category, tag, area

        var id: Self { self }
        var name: String { self == .category ? "loại địa điểm" : shortName }
        var shortName: String {
            switch self {
            case .category: "loại"
            case .tag: "thẻ"
            case .area: "khu vực"
            }
        }

        var symbol: String { self == .area ? "mappin" : "tag" }

        func keys(for place: Place) -> Set<String> {
            switch self {
            case .category: [PlaceLabels.key(place.category)]
            case .tag: Set(place.tags.map(PlaceLabels.key))
            case .area: [PlaceLabels.key(place.area)]
            }
        }
    }

    let kind: Kind
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var places: [Place]
    @Query private var savedCategories: [PlaceCategory]
    @Query private var savedTags: [PlaceTag]
    @Query private var savedAreas: [PlaceArea]
    var suggestedName = ""
    var onChange: (String, String) -> Void = { _, _ in }

    @State private var originalName: String?
    @State private var pendingDeletion: String?
    @State private var showsNameEditor = false
    @State private var showsDeleteConfirmation = false
    @State private var name = ""
    @State private var error: String?

    private var labels: [String] {
        switch kind {
        case .category: PlaceCategoryCatalog.customNames(saved: savedCategories, places: places)
        case .tag: PlaceTagCatalog.names(saved: savedTags, places: places)
        case .area: PlaceAreaCatalog.names(saved: savedAreas, places: places)
        }
    }

    var body: some View {
        let counts = places.reduce(into: [String: Int]()) { counts, place in
            for key in kind.keys(for: place) { counts[key, default: 0] += 1 }
        }
        NavigationStack {
            List {
                if labels.isEmpty {
                    ContentUnavailableView {
                        Label("Chưa có \(kind.shortName) tùy chỉnh", systemImage: kind.symbol)
                    } description: {
                        Text("Thêm \(kind.shortName) để dùng lại khi lưu địa điểm.")
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
                ForEach(labels, id: \.self) { label in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(label)
                            Text("\(counts[PlaceLabels.key(label), default: 0]) địa điểm")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu("Tùy chọn \(kind.shortName)", systemImage: "ellipsis.circle") {
                            Button("Đổi tên", systemImage: "pencil") { edit(label) }
                            Button("Xóa \(kind.shortName)", systemImage: "trash", role: .destructive) {
                                pendingDeletion = label
                                showsDeleteConfirmation = true
                            }
                        }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Tùy chọn \(kind.shortName) \(label)")
                        #if os(macOS)
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        #endif
                    }
                }
            }
            .navigationTitle("Quản lý \(kind.name)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Thêm \(kind.shortName)", systemImage: "plus") { edit(nil) }
                }
            }
            .alert(originalName == nil ? "Thêm \(kind.name)" : "Đổi tên \(kind.name)", isPresented: $showsNameEditor) {
                TextField("Tên \(kind.shortName)", text: $name)
                Button("Hủy", role: .cancel) {}
                Button("Lưu") { update(previous: originalName, replacement: cleanName(name)) }
                    .disabled(cleanName(name).isEmpty)
            }
            .confirmationDialog("Xóa \(kind.name) này?", isPresented: $showsDeleteConfirmation,
                                titleVisibility: .visible, presenting: pendingDeletion) { label in
                Button("Xóa \(kind.shortName)", role: .destructive) { update(previous: label, replacement: nil) }
            } message: { label in
                switch kind {
                case .category:
                    Text("Các địa điểm dùng “\(label)” vẫn được giữ và sẽ chuyển về Chưa phân loại.")
                case .tag:
                    Text("Thẻ “\(label)” sẽ được gỡ khỏi các địa điểm đang dùng thẻ này.")
                case .area:
                    Text("Các địa điểm thuộc “\(label)” sẽ được bỏ khu vực và vẫn giữ địa chỉ.")
                }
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
        .frame(minWidth: 440, minHeight: 360)
        #endif
    }

    private func cleanName(_ name: String) -> String {
        kind == .tag ? PlaceTagCatalog.clean(name) : PlaceLabels.clean(name)
    }

    private func edit(_ label: String?) {
        originalName = label
        let candidate = cleanName(suggestedName)
        let knownNames = labels + (kind == .category ? PlaceCategoryCatalog.suggested : [])
        name = label ?? (knownNames.contains { PlaceLabels.equal($0, candidate) } ? "" : candidate)
        showsNameEditor = true
    }

    private func update(previous: String?, replacement: String?) {
        do {
            switch kind {
            case .category: try PlaceCategoryCatalog.update(previous: previous, name: replacement, in: context)
            case .tag: try PlaceTagCatalog.update(previous: previous, name: replacement, in: context)
            case .area: try PlaceAreaCatalog.update(previous: previous, name: replacement, in: context)
            }
            if let previous { onChange(previous, replacement ?? "") }
        } catch PlaceNameCatalogError.duplicate, PlaceTagCatalog.CatalogError.duplicate {
            error = "Tên \(kind.shortName) này đã được sử dụng."
        } catch PlaceNameCatalogError.missing, PlaceTagCatalog.CatalogError.missing {
            error = "Mục này đã thay đổi. Hãy chọn lại từ danh sách."
        } catch PlaceTagCatalog.CatalogError.invalidName {
            error = "Nhập một tên thẻ không có dấu phẩy."
        } catch {
            self.error = "Chưa lưu được \(kind.name). Hãy thử lại."
        }
    }
}
