import Foundation
import SwiftData

enum PlaceCategoryCatalog {
    static let suggested = ["Quán ăn", "Cà phê", "Tham quan", "Mua sắm", "Vui chơi", "Lưu trú"]

    static func customNames(saved: [PlaceCategory], places: [Place]) -> [String] {
        PlaceLabels.sorted(saved.map(\.name) + places.map(\.category))
            .filter { name in !suggested.contains { PlaceLabels.equal($0, name) } }
    }

    static func update(previous: String?, name: String?, in context: ModelContext) throws {
        try updatePlaceName(PlaceCategory.self, field: \.category, reserved: suggested,
                            previous: previous, name: name, in: context)
    }
}

enum PlaceAreaCatalog {
    static func names(saved: [PlaceArea], places: [Place]) -> [String] {
        PlaceLabels.sorted(saved.map(\.name) + places.map(\.area))
    }

    static func update(previous: String?, name: String?, in context: ModelContext) throws {
        try updatePlaceName(PlaceArea.self, field: \.area, previous: previous, name: name, in: context)
    }
}

enum PlaceNameCatalogError: Error {
    case duplicate, missing
}

private protocol PlaceNameRecord: PersistentModel {
    var name: String { get set }

    init(name: String)
}

extension PlaceCategory: PlaceNameRecord {}
extension PlaceArea: PlaceNameRecord {}

private func updatePlaceName<Record: PlaceNameRecord>(
    _ type: Record.Type, field: ReferenceWritableKeyPath<Place, String>, reserved: [String] = [],
    previous: String?, name: String?, in context: ModelContext
) throws {
    let places = try context.fetch(FetchDescriptor<Place>())
    let saved = try context.fetch(FetchDescriptor<Record>())
    let existing = Set(saved.map { PlaceLabels.key($0.name) } + places.map { PlaceLabels.key($0[keyPath: field]) })
    let reservedKeys = Set(reserved.map(PlaceLabels.key))
    let previousKey = previous.map(PlaceLabels.key)
    if let previousKey {
        guard !previousKey.isEmpty, !reservedKeys.contains(previousKey), existing.contains(previousKey) else {
            throw PlaceNameCatalogError.missing
        }
    }
    if let name {
        let key = PlaceLabels.key(name)
        if reservedKeys.contains(key) || (key != previousKey && existing.contains(key)) {
            throw PlaceNameCatalogError.duplicate
        }
    }

    let records = previous.map { old in saved.filter { PlaceLabels.equal($0.name, old) } } ?? []
    let affectedPlaces = previous.map { old in places.filter { PlaceLabels.equal($0[keyPath: field], old) } } ?? []
    try context.savePlaceChanges {
        if let name {
            if let record = records.first {
                record.name = name
            } else {
                context.insert(type.init(name: name))
            }
        }
        for record in records.dropFirst(name == nil ? 0 : 1) {
            context.delete(record)
        }
        for place in affectedPlaces {
            place[keyPath: field] = name ?? ""
        }
    }
}

extension ModelContext {
    /// Flush existing changes before making a place edit so a failed save can roll back this edit alone.
    func savePlaceChanges(_ change: () -> Void) throws {
        if hasChanges { try save() }
        change()
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}
