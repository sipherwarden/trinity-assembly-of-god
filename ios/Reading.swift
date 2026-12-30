import Foundation

enum Trinity {
    static let site = URL(string: "https://trinity-assembly-jc.jctn.workers.dev/")!
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    struct Reading {
        let reference: String
        let text: String
        let title: String
        let thought: String
        let question: String
        let prayer: String
    }
    static let daily: [[String]] = {
        guard let url = Bundle.main.url(forResource: "daily", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let readings = try? JSONDecoder().decode([[String]].self, from: data),
              !readings.isEmpty, readings.allSatisfy({ $0.count >= 6 }) else {
            return [["Psalm 23:1", "The LORD is my shepherd; I shall not want.", "The Shepherd", "", "", ""]]
        }
        return readings
    }()
    static func reading(_ date: Date) -> Reading {
        let start = calendar.startOfDay(for: date)
        let day = Int(start.timeIntervalSince1970 / 86400)
        let row = daily[(day * 39 % daily.count + daily.count) % daily.count]
        return Reading(reference: row[0], text: row[1], title: row[2], thought: row[3], question: row[4], prayer: row[5])
    }
}
