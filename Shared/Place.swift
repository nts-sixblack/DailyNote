import Foundation
import SwiftData

@Model
final class Place {
    var id: UUID = UUID()
    var name: String = ""
    var category: String = ""
    var area: String = ""
    var address: String = ""
    var mapLink: String = ""
    var notes: String = ""
    var tags: [String] = []
    var statusValue: String = "wantToVisit"
    var budgetValue: String = "unspecified"
    var rating: Int = 0
    var visitedAt: Date?
    var isFavorite: Bool = false
    var updatedAt: Date = Date()
    var groups: [PlaceGroup]? = []

    init(name: String) {
        self.name = name
    }

    var status: PlaceStatus {
        get { PlaceStatus(rawValue: statusValue) ?? .wantToVisit }
        set { statusValue = newValue.rawValue }
    }

    var budget: PlaceBudget {
        get { PlaceBudget(rawValue: budgetValue) ?? .unspecified }
        set { budgetValue = newValue.rawValue }
    }

    var mapURL: URL? {
        if let url = Self.webURL(mapLink) { return url }
        guard !address.isEmpty || !area.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = "/"
        let location = [address.isEmpty ? name : address, area].filter { !$0.isEmpty }.joined(separator: ", ")
        components.queryItems = [URLQueryItem(name: "q", value: location)]
        return components.url
    }

    func matches(_ query: String) -> Bool {
        let words = Self.searchKey(query).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let fields = [name, category, area, address, notes, status.label, budget.label] +
            tags + (groups ?? []).map(\.name)
        let searchableFields = fields.map(Self.searchKey)
        let searchableTags = tags.map(Self.searchKey)
        return words.allSatisfy { word in
            if word.hasPrefix("#"), word.count > 1 {
                return searchableTags.contains { $0.contains(word.dropFirst()) }
            }
            return searchableFields.contains { $0.contains(word) }
        }
    }

    private static func searchKey(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
    }

    static func webURL(_ text: String) -> URL? {
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}

@Model
final class PlaceCategory {
    var name: String = ""

    init(name: String) {
        self.name = name
    }
}

@Model
final class PlaceArea {
    var name: String = ""

    init(name: String) {
        self.name = name
    }
}

@Model
final class PlaceTag {
    var name: String = ""

    init(name: String) {
        self.name = name
    }
}

@Model
final class PlaceGroup {
    var id: UUID = UUID()
    var name: String = ""
    @Relationship(deleteRule: .nullify, inverse: \Place.groups) var places: [Place]? = []

    init(name: String) {
        self.name = name
    }
}

enum PlaceStatus: String, CaseIterable, Identifiable {
    case wantToVisit, planned, visited

    var id: Self { self }

    var label: String {
        switch self {
        case .wantToVisit: "Muốn đi"
        case .planned: "Đã lên kế hoạch"
        case .visited: "Đã đi"
        }
    }

    var symbol: String {
        switch self {
        case .wantToVisit: "bookmark"
        case .planned: "calendar"
        case .visited: "checkmark.circle"
        }
    }
}

enum PlaceBudget: String, CaseIterable, Identifiable {
    case unspecified, free, low, medium, high

    var id: Self { self }

    var label: String {
        switch self {
        case .unspecified: "Chưa ghi"
        case .free: "Miễn phí"
        case .low: "Tiết kiệm"
        case .medium: "Vừa phải"
        case .high: "Cao"
        }
    }
}
