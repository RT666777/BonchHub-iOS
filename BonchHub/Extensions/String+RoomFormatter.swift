import Foundation

extension String {
    nonisolated var formattedRoom: String {
        var components = self.components(separatedBy: CharacterSet(charactersIn: ";,"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        
        var building: String?
        
        if let index = components.firstIndex(where: { $0.localizedCaseInsensitiveContains("Б22") || $0.localizedCaseInsensitiveContains("пр") }) {
            let addressPart = components[index]
            components.remove(at: index)
            
            if let slashIndex = addressPart.lastIndex(of: "/") {
                building = String(addressPart[addressPart.index(after: slashIndex)...])
            }
        }
        
        if let foundBuilding = building {
            return components.map { "\($0)/\(foundBuilding)" }.joined(separator: "; ")
        }
        
        return components.joined(separator: "; ")
    }
}
