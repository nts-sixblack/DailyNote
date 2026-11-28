import SwiftData
import SwiftUI

struct PlacesView: View {
    @Query(sort: \Place.updatedAt, order: .reverse) private var places: [Place]
    @Query(sort: \PlaceGroup.name) private var groups: [PlaceGroup]
    @State private var search = ""
    @State private var filters = PlaceFilters()
    @AppStorage("placesSort") private var sort: PlaceSort = .recent
    @AppStorage("placesGrouping") private var grouping: PlaceGrouping = .none
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case add, filters, groups, categories, tags, areas
        var id: Self { self }
    }

    private var results: [Place] {
        sort.apply(to: places.filter { filters.includes($0) && $0.matches(search) })
    }

    var body: some View {
        let results = results
        List {
            if results.isEmpty {
                emptyState
            } else {
                ForEach(grouping.sections(for: results)) { section in
                    if let title = section.title {
                        Section(title) { rows(section.places) }
                    } else {
                        rows(section.places)
                    }
                }
            }
        }
        .navigationTitle("Địa điểm")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(text: $search, prompt: "Tìm tên, khu vực, ghi chú, #thẻ")
        .toolbar { listToolbar }
        .sheet(item: $sheet, content: sheetView)
        .onChange(of: groups.map(\.id)) { _, ids in
            if let id = filters.groupID, !ids.contains(id) { filters.groupID = nil }
        }
        .onChange(of: places.map(\.category)) { _, categories in
            if !filters.category.isEmpty, !categories.contains(where: { PlaceLabels.equal($0, filters.category) }) {
                filters.category = ""
            }
        }
        .onChange(of: places.flatMap(\.tags)) { _, tags in
            if !filters.tag.isEmpty, !tags.contains(where: { PlaceLabels.equal($0, filters.tag) }) {
                filters.tag = ""
            }
        }
        .onChange(of: places.map(\.area)) { _, areas in
            if !filters.area.isEmpty, !areas.contains(where: { PlaceLabels.equal($0, filters.area) }) {
                filters.area = ""
            }
        }
    }

    @ToolbarContentBuilder
    private var listToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                sheet = .filters
            } label: {
                Label("Bộ lọc", systemImage: filters.isActive
                      ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
            .accessibilityValue(filters.isActive ? "Đang áp dụng" : "")
            Menu("Tùy chọn danh sách", systemImage: "ellipsis.circle") {
                Picker("Sắp xếp", selection: $sort) {
                    ForEach(PlaceSort.allCases) { Text($0.label).tag($0) }
                }
                Picker("Nhóm theo", selection: $grouping) {
                    ForEach(PlaceGrouping.allCases) { Text($0.label).tag($0) }
                }
                Button("Quản lý nhóm", systemImage: "folder") { sheet = .groups }
                Button("Quản lý loại địa điểm", systemImage: "tag") { sheet = .categories }
                Button("Quản lý khu vực", systemImage: "mappin") { sheet = .areas }
                Button("Quản lý thẻ", systemImage: "tag") { sheet = .tags }
            }
            Button("Thêm địa điểm", systemImage: "plus") { sheet = .add }
        }
    }

    @ViewBuilder
    private func sheetView(_ item: Sheet) -> some View {
        switch item {
        case .add:
            PlaceEditorView(
                defaultCategory: filters.category,
                defaultArea: filters.area,
                defaultStatus: filters.status ?? .wantToVisit,
                defaultGroup: groups.first { $0.id == filters.groupID }
            ) { place in
                if !filters.includes(place) { filters = PlaceFilters() }
                if !place.matches(search) { search = "" }
            }
        case .filters:
            PlaceFiltersView(
                filters: $filters, categories: PlaceLabels.sorted(places.map(\.category)),
                areas: PlaceLabels.sorted(places.map(\.area)),
                tags: PlaceLabels.sorted(places.flatMap(\.tags)), groups: groups
            )
        case .groups:
            PlaceGroupsView()
        case .categories:
            PlaceLabelManager(kind: .category) { previous, replacement in
                if PlaceLabels.equal(filters.category, previous) {
                    filters.category = replacement
                }
            }
        case .tags:
            PlaceLabelManager(kind: .tag) { previous, replacement in
                if PlaceLabels.equal(filters.tag, previous) {
                    filters.tag = replacement
                }
            }
        case .areas:
            PlaceLabelManager(kind: .area) { previous, replacement in
                if PlaceLabels.equal(filters.area, previous) {
                    filters.area = replacement
                }
            }
        }
    }

    private var emptyState: some View {
        Group {
            if filters.isActive || !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView {
                    Label("Không tìm thấy địa điểm", systemImage: "magnifyingglass")
                } description: {
                    Text("Thử từ khóa khác hoặc bỏ bớt bộ lọc.")
                } actions: {
                    Button("Xóa tìm kiếm và bộ lọc") {
                        search = ""
                        filters = PlaceFilters()
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("Chưa có địa điểm", systemImage: "map")
                } description: {
                    Text("Lưu quán ăn và những nơi bạn muốn ghé hoặc đã đi.")
                } actions: {
                    Button("Thêm địa điểm") { sheet = .add }
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func rows(_ places: [Place]) -> some View {
        ForEach(places) { place in
            NavigationLink {
                PlaceDetailView(place: place)
            } label: {
                PlaceRow(place: place)
            }
        }
    }
}

struct PlaceRow: View {
    let place: Place

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name)
                    .font(.headline)
                let location = [place.category, place.area]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                if !location.isEmpty {
                    Text(location)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !place.address.isEmpty {
                    Text(place.address)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Label(place.status.label, systemImage: place.status.symbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if place.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .accessibilityLabel("Yêu thích")
            }
            if place.rating > 0 {
                Label("\(place.rating)/5", systemImage: "star.fill")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(place.rating) trên 5 sao")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct PlaceFiltersView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var filters: PlaceFilters
    let categories: [String]
    let areas: [String]
    let tags: [String]
    let groups: [PlaceGroup]

    var body: some View {
        NavigationStack {
            Form {
                Section("Phân loại") {
                    Picker("Trạng thái", selection: $filters.status) {
                        Text("Tất cả").tag(nil as PlaceStatus?)
                        ForEach(PlaceStatus.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                    textPicker("Loại địa điểm", selection: $filters.category, choices: categories)
                    textPicker("Khu vực", selection: $filters.area, choices: areas)
                    Picker("Nhóm", selection: $filters.groupID) {
                        Text("Tất cả").tag(nil as UUID?)
                        ForEach(groups) { Text($0.name).tag(Optional($0.id)) }
                    }
                    textPicker("Thẻ", selection: $filters.tag, choices: tags)
                }
                Section("Sở thích") {
                    Picker("Ngân sách", selection: $filters.budget) {
                        Text("Tất cả").tag(nil as PlaceBudget?)
                        ForEach(PlaceBudget.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                    Picker("Đánh giá tối thiểu", selection: $filters.minimumRating) {
                        Text("Bất kỳ").tag(0)
                        ForEach(1...5, id: \.self) { Text("\($0) sao").tag($0) }
                    }
                    Toggle("Chỉ hiện yêu thích", isOn: $filters.favoritesOnly)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Bộ lọc")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đặt lại") { filters = PlaceFilters() }
                        .disabled(!filters.isActive)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }

    private func textPicker(_ title: String, selection: Binding<String>, choices: [String]) -> some View {
        Picker(title, selection: selection) {
            Text("Tất cả").tag("")
            ForEach(choices, id: \.self) { Text($0).tag($0) }
            if !selection.wrappedValue.isEmpty, !choices.contains(selection.wrappedValue) {
                Text(selection.wrappedValue).tag(selection.wrappedValue)
            }
        }
    }
}
