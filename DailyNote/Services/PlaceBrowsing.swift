import Foundation

struct PlaceFilters: Equatable {
    var status: PlaceStatus?
    var category = ""
    var area = ""
    var groupID: UUID?
    var tag = ""
    var budget: PlaceBudget?
    var minimumRating = 0
    var favoritesOnly = false

    var isActive: Bool { self != PlaceFilters() }

    func includes(_ place: Place) -> Bool {
        (status == nil || place.status == status)
            && (category.isEmpty || PlaceLabels.equal(place.category, category))
            && (area.isEmpty || PlaceLabels.equal(place.area, area))
            && (groupID == nil || place.groups?.contains { $0.id == groupID } == true)
            && (tag.isEmpty || place.tags.contains { PlaceLabels.equal($0, tag) })
            && (budget == nil || place.budget == budget)
            && place.rating >= minimumRating
            && (!favoritesOnly || place.isFavorite)
    }
}

enum PlaceLabels {
    static func clean(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func key(_ value: String) -> String {
        clean(value).folding(options: .caseInsensitive, locale: Locale(identifier: "vi"))
    }

    static func equal(_ lhs: String, _ rhs: String) -> Bool {
        key(lhs) == key(rhs)
    }

    static func sorted(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.map(clean)
            .filter { !$0.isEmpty && seen.insert(key($0)).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

enum PlaceSort: String, CaseIterable, Identifiable {
    case recent, rating, name

    var id: Self { self }

    var label: String {
        switch self {
        case .recent: "Mới cập nhật"
        case .rating: "Đánh giá cao nhất"
        case .name: "Tên A–Z"
        }
    }

    func apply(to places: [Place]) -> [Place] {
        switch self {
        case .recent: return places.sorted { $0.updatedAt > $1.updatedAt }
        case .rating:
            return places.sorted {
                ($0.rating, $0.updatedAt) > ($1.rating, $1.updatedAt)
            }
        case .name:
            return places.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}

enum PlaceGrouping: String, CaseIterable, Identifiable {
    case none, status, category, area, group

    var id: Self { self }

    var label: String {
        switch self {
        case .none: "Không chia nhóm"
        case .status: "Trạng thái"
        case .category: "Loại địa điểm"
        case .area: "Khu vực"
        case .group: "Nhóm đã tạo"
        }
    }

    struct Bucket: Identifiable {
        let id: String
        let title: String?
        var places: [Place] = []
    }

    func sections(for places: [Place]) -> [Bucket] {
        if self == .none { return [Bucket(id: "all", title: nil, places: places)] }
        var buckets: [String: Bucket] = [:]
        for place in places {
            for (key, title) in sectionLabels(for: place) {
                if buckets[key] == nil { buckets[key] = Bucket(id: key, title: title) }
                buckets[key]?.places.append(place)
            }
        }
        if self == .status {
            return PlaceStatus.allCases.compactMap { buckets[$0.rawValue] }
        }
        return buckets.values.sorted { lhs, rhs in
            if lhs.id.isEmpty { return false }
            if rhs.id.isEmpty { return true }
            return (lhs.title ?? "").localizedStandardCompare(rhs.title ?? "") == .orderedAscending
        }
    }

    private func sectionLabels(for place: Place) -> [(String, String)] {
        switch self {
        case .none: []
        case .status: [(place.status.rawValue, place.status.label)]
        case .category: [(PlaceLabels.key(place.category), place.category.isEmpty ? "Chưa phân loại" : place.category)]
        case .area: [(PlaceLabels.key(place.area), place.area.isEmpty ? "Chưa ghi khu vực" : place.area)]
        case .group:
            if let groups = place.groups, !groups.isEmpty {
                groups.map { ($0.id.uuidString, $0.name) }
            } else {
                [("", "Chưa có nhóm")]
            }
        }
    }
}
