import Foundation

nonisolated struct CampusContent: Sendable {
    let map: BuildingMap
    let places: PlaceDirectory
    let searchIndex: MapSearchIndex
    let overlayRevision: Int
}
