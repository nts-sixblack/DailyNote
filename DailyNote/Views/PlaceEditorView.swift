import SwiftData
import SwiftUI

struct PlaceEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Place.updatedAt, order: .reverse) private var places: [Place]
    @Query(sort: \PlaceGroup.name) private var groups: [PlaceGroup]
    @Query private var savedCategories: [PlaceCategory]
    @Query private var savedTags: [PlaceTag]
    @Query private var savedAreas: [PlaceArea]
    let place: Place?
    var onSave: (Place) -> Void
    @State private var draft: PlaceDraft
    @State private var showsGroupName = false
    @State private var showsGroupManager = false
    @State private var labelManager: PlaceLabelManager.Kind?
    @State private var tagSearch = ""
    @State private var groupName = ""
    @State private var errorMessage: String?

    init(
        place: Place? = nil, defaultCategory: String = "", defaultArea: String = "",
        defaultStatus: PlaceStatus = .wantToVisit, defaultGroup: PlaceGroup? = nil,
        onSave: @escaping (Place) -> Void = { _ in }
    ) {
        self.place = place
        self.onSave = onSave
        _draft = State(initialValue: PlaceDraft(
            place: place, defaultCategory: defaultCategory, defaultArea: defaultArea,
            defaultStatus: defaultStatus, defaultGroup: defaultGroup
        ))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin") {
                    TextField("Tên địa điểm", text: $draft.name)
                    suggestedField("Loại địa điểm", value: $draft.category, suggestions: categories, manager: .category)
                    Picker("Trạng thái", selection: $draft.status) {
                        ForEach(PlaceStatus.allCases) { Text($0.label).tag($0) }
                    }
                    if draft.status == .visited {
                        Toggle("Ghi ngày ghé", isOn: $draft.hasVisitDate)
                        if draft.hasVisitDate {
                            DatePicker("Ngày ghé", selection: $draft.visitedAt, in: ...Date(), displayedComponents: .date)
                        }
                    }
                    Toggle("Yêu thích", isOn: $draft.isFavorite)
                }

                Section("Vị trí") {
                    suggestedField("Khu vực", value: $draft.area,
                                   suggestions: PlaceAreaCatalog.names(saved: savedAreas, places: places), manager: .area)
                    TextField("Địa chỉ", text: $draft.address, axis: .vertical)
                    TextField("Liên kết bản đồ (URL)", text: $draft.mapLink)
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                    if !draft.isMapLinkValid {
                        Text("Nhập liên kết đầy đủ bắt đầu bằng https:// hoặc http://.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    NavigationLink {
                        groupPicker
                    } label: {
                        LabeledContent("Nhóm", value: groupSummary)
                    }
                    HStack {
                        TextField("Thẻ, cách nhau bằng dấu phẩy", text: $draft.tagText, axis: .vertical)
                            .accessibilityLabel("Thẻ, cách nhau bằng dấu phẩy")
                        Button("Quản lý thẻ", systemImage: "tag") { labelManager = .tag }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                    }
                    NavigationLink {
                        tagPicker
                    } label: {
                        LabeledContent("Chọn thẻ", value: draft.tags.isEmpty ? "Chưa chọn" : "\(draft.tags.count) thẻ")
                    }
                } header: {
                    Text("Phân loại")
                } footer: {
                    Text("Ví dụ: yên tĩnh, hẹn hò, có chỗ đỗ xe")
                }

                Section("Đánh giá") {
                    Picker("Số sao", selection: $draft.rating) {
                        Text("Chưa đánh giá").tag(0)
                        ForEach(1...5, id: \.self) { Text("\($0) sao").tag($0) }
                    }
                    Picker("Ngân sách", selection: $draft.budget) {
                        ForEach(PlaceBudget.allCases) { Text($0.label).tag($0) }
                    }
                    TextField("Ghi chú và nhận xét", text: $draft.notes, axis: .vertical)
                        .lineLimit(4...12)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(place == nil ? "Thêm địa điểm" : "Sửa địa điểm")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu", action: save)
                        .disabled(PlaceLabels.clean(draft.name).isEmpty || !draft.isMapLinkValid)
                }
            }
            .alert("Không lưu được", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .sheet(item: $labelManager) { kind in
            let selectedTags = draft.tags
            let suggestedName = switch kind {
            case .category: draft.category
            case .area: draft.area
            case .tag: selectedTags.count == 1 ? (selectedTags.first ?? "") : ""
            }
            PlaceLabelManager(kind: kind, suggestedName: suggestedName) { previous, replacement in
                switch kind {
                case .category:
                    if PlaceLabels.equal(draft.category, previous) {
                        draft.category = replacement
                    }
                case .tag:
                    draft.renameTag(previous, to: replacement.isEmpty ? nil : replacement)
                case .area:
                    if PlaceLabels.equal(draft.area, previous) {
                        draft.area = replacement
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, minHeight: 560, idealHeight: 680)
        #endif
    }

    private var categories: [String] {
        PlaceLabels.sorted(PlaceCategoryCatalog.suggested +
            PlaceCategoryCatalog.customNames(saved: savedCategories, places: places))
    }

    private var groupSummary: String {
        let count = groups.filter { draft.groupIDs.contains($0.id) }.count
        return count == 0 ? "Chưa chọn" : "\(count) nhóm"
    }

    private var tagPicker: some View {
        let options = PlaceLabels.sorted(PlaceTagCatalog.names(saved: savedTags, places: places) + draft.tags)
        let query = PlaceLabels.clean(tagSearch)
        let results = options.filter { query.isEmpty || $0.localizedStandardContains(query) }
        return List {
            ForEach(results, id: \.self) { tag in
                let isSelected = draft.tags.contains { PlaceLabels.equal($0, tag) }
                Button {
                    let updated = isSelected
                        ? PlaceTagCatalog.replacing(tag, with: nil, in: draft.tags)
                        : PlaceLabels.sorted(draft.tags + [tag])
                    draft.tagText = updated.joined(separator: ", ")
                } label: {
                    HStack {
                        Text(tag)
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            if options.isEmpty {
                ContentUnavailableView("Chưa có thẻ", systemImage: "tag",
                                       description: Text("Gõ thẻ riêng hoặc thêm thẻ trong Quản lý thẻ."))
            } else if results.isEmpty {
                ContentUnavailableView.search(text: tagSearch)
            }
        }
        .navigationTitle("Chọn thẻ")
        .searchable(text: $tagSearch, prompt: "Tìm thẻ")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Quản lý thẻ") { labelManager = .tag }
            }
        }
    }

    private var groupPicker: some View {
        List {
            ForEach(groups) { group in
                Toggle(group.name, isOn: Binding(
                    get: { draft.groupIDs.contains(group.id) },
                    set: { selected in
                        if selected {
                            draft.groupIDs.insert(group.id)
                        } else {
                            draft.groupIDs.remove(group.id)
                        }
                    }
                ))
            }
            Button("Tạo nhóm", systemImage: "plus") {
                groupName = ""
                showsGroupName = true
            }
        }
        .navigationTitle("Chọn nhóm")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Quản lý nhóm") { showsGroupManager = true }
            }
        }
        .sheet(isPresented: $showsGroupManager) {
            PlaceGroupsView()
        }
        .alert("Tạo nhóm", isPresented: $showsGroupName) {
            TextField("Tên nhóm", text: $groupName)
            Button("Hủy", role: .cancel) {}
            Button("Tạo", action: createGroup)
                .disabled(PlaceLabels.clean(groupName).isEmpty)
        }
    }

    private func suggestedField(
        _ title: String, value: Binding<String>, suggestions: [String], manager: PlaceLabelManager.Kind
    ) -> some View {
        HStack {
            TextField(title, text: value)
            Menu {
                Button("Quản lý \(manager.name)", systemImage: manager.symbol) {
                    labelManager = manager
                }
                if !suggestions.isEmpty {
                    Divider()
                }
                ForEach(suggestions, id: \.self) { suggestion in
                    Button(suggestion) { value.wrappedValue = suggestion }
                }
            } label: {
                Image(systemName: "chevron.down.circle")
            }
            .accessibilityLabel("Chọn \(title.lowercased())")
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .fixedSize()
            #endif
        }
    }

    private func createGroup() {
        let name = PlaceLabels.clean(groupName)
        guard !name.isEmpty else { return }
        if let existing = groups.first(where: { PlaceLabels.equal($0.name, name) }) {
            draft.groupIDs.insert(existing.id)
            return
        }

        let group = PlaceGroup(name: name)
        do {
            try context.savePlaceChanges { context.insert(group) }
            draft.groupIDs.insert(group.id)
        } catch {
            errorMessage = "Chưa tạo được nhóm. Hãy thử lại."
        }
    }

    private func save() {
        guard !PlaceLabels.clean(draft.name).isEmpty, draft.isMapLinkValid else { return }
        let target = place ?? Place(name: "")
        do {
            try context.savePlaceChanges {
                if place == nil { context.insert(target) }
                draft.apply(to: target, availableGroups: groups)
            }
            onSave(target)
            dismiss()
        } catch {
            errorMessage = "Chưa lưu được địa điểm. Bản đang sửa vẫn được giữ để bạn thử lại."
        }
    }
}

private struct PlaceDraft {
    var name = ""
    let originalCategory: String?
    let originalArea: String?
    var category: String
    var area: String
    var address = ""
    var mapLink = ""
    var notes = ""
    var tagText = ""
    private var originalTags: [String] = []
    var status: PlaceStatus
    var budget: PlaceBudget = .unspecified
    var rating = 0
    var hasVisitDate = false
    var visitedAt = Date.now
    var isFavorite = false
    var groupIDs: Set<UUID>

    init(place: Place?, defaultCategory: String, defaultArea: String, defaultStatus: PlaceStatus, defaultGroup: PlaceGroup?) {
        originalCategory = place?.category
        originalArea = place?.area
        category = originalCategory ?? defaultCategory
        area = originalArea ?? defaultArea
        status = place?.status ?? defaultStatus
        groupIDs = Set((place?.groups ?? [defaultGroup].compactMap { $0 }).map(\.id))

        guard let place else { return }
        name = place.name
        address = place.address
        mapLink = place.mapLink
        notes = place.notes
        tagText = place.tags.joined(separator: ", ")
        originalTags = tags
        budget = place.budget
        rating = place.rating
        hasVisitDate = place.visitedAt != nil
        visitedAt = place.visitedAt ?? .now
        isFavorite = place.isFavorite
    }

    var isMapLinkValid: Bool {
        let link = PlaceLabels.clean(mapLink)
        return link.isEmpty || Place.webURL(link) != nil
    }

    var tags: [String] { PlaceTagCatalog.parse(tagText) }

    mutating func renameTag(_ previous: String, to replacement: String?) {
        if tags.contains(where: { PlaceLabels.equal($0, previous) }) {
            tagText = PlaceTagCatalog.replacing(previous, with: replacement, in: tags).joined(separator: ", ")
        }
        originalTags = PlaceTagCatalog.replacing(previous, with: replacement, in: originalTags)
    }

    func apply(to place: Place, availableGroups: [PlaceGroup]) {
        place.name = PlaceLabels.clean(name)
        // Saving other fields should not undo a label rename or deletion from another window.
        if originalCategory != category {
            place.category = PlaceLabels.clean(category)
        }
        if originalArea != area {
            place.area = PlaceLabels.clean(area)
        }
        place.address = PlaceLabels.clean(address)
        place.mapLink = PlaceLabels.clean(mapLink)
        place.notes = PlaceLabels.clean(notes)
        if originalTags != tags {
            place.tags = tags
        }
        place.status = status
        place.budget = budget
        place.rating = rating
        place.visitedAt = status == .visited && hasVisitDate ? visitedAt : nil
        place.isFavorite = isFavorite
        place.groups = availableGroups.filter { groupIDs.contains($0.id) }
        place.updatedAt = .now
    }
}
