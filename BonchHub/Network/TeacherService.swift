import Foundation
import Combine

@MainActor
final class TeacherService: ObservableObject {
    static let shared = TeacherService()
    private let cacheKey = "teacher_names_cache"
    private var cache: [String: String] = [:]
    
    private init() {
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            cache = decoded
        }
    }
    
    func getCachedOrResolve(for rawString: String) -> String? {
        let parts = rawString.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        var resolvedParts: [String] = []
        var allFound = true
        
        for part in parts {
            if part.isEmpty { continue }
            if let cached = cache[part] {
                resolvedParts.append(cached)
            } else {
                resolvedParts.append(part)
                allFound = false
            }
        }
        
        return allFound ? resolvedParts.joined(separator: "; ") : nil
    }
    
    func fetchAndCache(for rawString: String) async -> String {
        let parts = rawString.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        var resolvedParts: [String] = []
        
        for part in parts {
            if part.isEmpty { continue }
            
            if let cached = cache[part] {
                resolvedParts.append(cached)
            } else {
                if let fetched = await fetchFullName(for: part) {
                    updateCache(shortName: part, fullName: fetched)
                    resolvedParts.append(fetched)
                } else {
                    resolvedParts.append(part)
                }
            }
        }
        
        return resolvedParts.joined(separator: "; ")
    }
    
    private func fetchFullName(for shortName: String) async -> String? {
        if DemoModeStore.isEnabled {
            let demoNames = [
                "Иванов И.И.": "Иванов Илья Игоревич",
                "Белова Е.П.": "Белова Елена Петровна",
                "Петров П.П.": "Петров Павел Павлович",
                "Соколова А.В.": "Соколова Анна Викторовна",
                "Смирнов Д.Н.": "Смирнов Дмитрий Николаевич",
                "Кузнецова М.С.": "Кузнецова Мария Сергеевна"
            ]
            return demoNames[shortName]
        }

        do {
            let request = TeacherSearchRequest(short_name: shortName)
            let response: [TeacherResponse] = try await APIClient.shared.performRequest(
                endpoint: "get_teacher_full_name",
                body: request
            )
            return response.first?.full_name
        } catch {
            return nil
        }
    }
    
    private func updateCache(shortName: String, fullName: String) {
        cache[shortName] = fullName
        if let encoded = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(encoded, forKey: cacheKey)
        }
    }
}
