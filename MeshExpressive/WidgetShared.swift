import Foundation
import WidgetKit

// Общие типы снимка для приложения и расширения виджета.

struct WidgetLesson: Codable, Identifiable, Hashable {
    var id: String
    var subject: String
    var time: String
    var room: String
}

struct WidgetSnapshot: Codable, Hashable {
    var studentName: String
    var className: String
    var average: String
    var mealBalance: String
    var nextLesson: WidgetLesson?
    var followingLessons: [WidgetLesson]
    var homeworkCount: Int
    var homeworkSubjects: [String]
    var updatedAt: Date
    var homeworkLoaded: Bool? = nil
}

enum WidgetStore {
    static let suiteName = "group.ru.mesh.expressive.ios"
    static let key = "mesh.widget.snapshot.v1"

    static func save(_ snapshot: WidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func load() -> WidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func clear() {
        UserDefaults(suiteName: suiteName)?.removeObject(forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
