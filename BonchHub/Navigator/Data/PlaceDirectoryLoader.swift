import CoreGraphics
import Foundation

nonisolated enum PlaceDirectoryLoader {
    static func load(map: BuildingMap, bundle: Bundle = .main) throws -> PlaceDirectory {
        let resource = map.campus.placesResource
        guard let url = bundle.url(forResource: resource, withExtension: "json") else {
            throw MapDataError.resourceMissing(resource)
        }
        return try load(from: Data(contentsOf: url), map: map)
    }

    static func load(from data: Data, map: BuildingMap) throws -> PlaceDirectory {
        let dto = try JSONDecoder().decode(PlacesDTO.self, from: data)

        let categories = dto.categories.reduce(into: [String: PlaceCategory]()) { result, entry in
            result[entry.key] = PlaceCategory(key: entry.key, title: entry.value.title)
        }

        let places = try dto.places.map { entry -> MapPlace in
            guard let node = map.node(with: entry.id) else { throw MapDataError.unknownNode(entry.id) }
            return MapPlace(
                node: node,
                group: PlaceGroup(rawValue: entry.group) ?? .other,
                category: entry.category.flatMap { categories[$0] },
                name: entry.name,
                wing: entry.wing,
                outline: try entry.outline.map(SVGPathParser.path(from:)),
                label: entry.label.map {
                    PlaceLabel(
                        text: $0.text,
                        point: MapPoint(x: $0.x, y: $0.y),
                        size: $0.size,
                        angle: ($0.angle ?? 0) * .pi / 180
                    )
                },
                logo: entry.logo.map {
                    PlaceLogo(lightResource: $0.light, darkResource: $0.dark, scale: $0.scale)
                },
                info: entry.info,
                amenity: nil
            )
        }
        return PlaceDirectory(places: places)
    }
}

nonisolated private struct PlacesDTO: Decodable {
    struct CategoryDTO: Decodable {
        let title: String
    }

    struct LabelDTO: Decodable {
        let text: String
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let angle: CGFloat?
    }

    struct LogoDTO: Decodable {
        let light: String
        let dark: String
        let scale: CGFloat
    }

    struct PersonDTO: Decodable {
        let name: String
        let position: String?
        let email: String?
        let phones: [String]?
        let hours: String?
        let `break`: String?
        let url: String?
    }

    struct PlaceDTO: Decodable {
        let id: MapNodeID
        let group: String
        let category: String?
        let name: String?
        let wing: Int?
        let outline: String?
        let label: LabelDTO?
        let logo: LogoDTO?
        let description: String?
        let aliases: [String]?
        let hours: [WireHours]?
        let contacts: WireContacts?
        let people: [PersonDTO]?

        var info: PlaceInfo {
            PlaceInfo(
                description: description,
                aliases: aliases ?? [],
                hours: PlaceInfoWire.hours(hours),
                contacts: PlaceInfoWire.contacts(contacts),
                people: (people ?? []).map {
                    PlacePerson(
                        name: $0.name,
                        position: $0.position,
                        email: $0.email,
                        phones: $0.phones ?? [],
                        hours: $0.hours,
                        breakTime: $0.break,
                        page: $0.url.flatMap(URL.init(string:))
                    )
                }
            )
        }
    }

    let version: Int
    let categories: [String: CategoryDTO]
    let places: [PlaceDTO]
}
