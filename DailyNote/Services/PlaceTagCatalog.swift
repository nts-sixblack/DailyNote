import Foundation
import SwiftData

enum PlaceTagCatalog {
    static func clean(_ tag: String) -> String {
        PlaceLabels.clean(String(PlaceLabels.clean(tag).drop(while: { $0 == "#" })))
    }

    static func parse(_ text: String) -> [String] {
        PlaceLabels.sorted(text.split { $0 == "," || $0.isNewline }.map { clean(String($0)) })
    }

    static func names(saved: [PlaceTag], places: [Place]) -> [String] {
        PlaceLabels.sorted(saved.map(\.name) + places.flatMap(\.tags))
    }

    static func replacing(_ previous: String, with replacement: String?, in tags: [String]) -> [String] {
        PlaceLabels.sorted(tags.compactMap { tag in
            PlaceLabels.equal(tag, previous) ? replacement : tag
        })
    }

    static func update(previous: String?, name: String?, in context: ModelContext) throws {
        if let name, name.isEmpty || name.contains(where: { $0 == "," || $0.isNewline }) {
            throw CatalogError.invalidName
        }
        let places = try context.fetch(FetchDescriptor<Place>())
        let saved = try context.fetch(FetchDescriptor<PlaceTag>())
        let existing = names(saved: saved, places: places)
        if let previous, !existing.contains(where: { PlaceLabels.equal($0, previous) }) {
            throw CatalogError.missing
        }
        if let name, existing.contains(where: {
            PlaceLabels.equal($0, name) && !PlaceLabels.equal($0, previous ?? "")
        }) {
            throw CatalogError.duplicate
        }

        let records = previous.map { old in saved.filter { PlaceLabels.equal($0.name, old) } } ?? []
        try context.savePlaceChanges {
            if let name {
                if let record = records.first {
                    record.name = name
                } else {
                    context.insert(PlaceTag(name: name))
                }
            }
            for record in records.dropFirst(name == nil ? 0 : 1) {
                context.delete(record)
            }
            if let previous {
                for place in places where place.tags.contains(where: { PlaceLabels.equal($0, previous) }) {
                    place.tags = replacing(previous, with: name, in: place.tags)
                }
            }
        }
    }

    enum CatalogError: Error {
        case duplicate, missing, invalidName
    }
}
