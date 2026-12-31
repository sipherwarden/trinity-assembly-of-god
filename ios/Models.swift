import Foundation
import CoreLocation

struct ScriptureBook: Decodable, Identifiable {
    let name: String
    let chapters: [[String]]
    var id: String { name }
    static let library: [ScriptureBook] = {
        guard let url = Bundle.main.url(forResource: "kjv", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let books = try? JSONDecoder().decode([ScriptureBook].self, from: data),
              books.count == 66 else { return [] }
        return books
    }()
    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        name = try row.decode(String.self)
        chapters = try row.decode([[String]].self)
    }
}

struct Passage {
    let book: String
    let chapter: Int
    let verse: Int
    let lines: [String]
    init?(_ reference: String, in books: [ScriptureBook]) {
        guard let gap = reference.lastIndex(of: " ") else { return nil }
        let title = String(reference[..<gap])
        let pair = reference[reference.index(after: gap)...].split(separator: ":")
        guard pair.count == 2, let chapter = Int(pair[0]), let verse = Int(pair[1]),
              let book = books.first(where: { $0.name == (title == "Psalm" ? "Psalms" : title) }),
              chapter > 0, chapter <= book.chapters.count,
              verse > 0, verse <= book.chapters[chapter-1].count else { return nil }
        self.book = book.name
        self.chapter = chapter
        self.verse = verse
        self.lines = book.chapters[chapter-1]
    }
}

struct StudyLesson: Decodable, Identifiable {
    let id, path, name, thought, first, second, action, verse, reference: String
}

struct StudyPlan: Decodable, Identifiable {
    let id, title: String
    let lessons: [StudyLesson]
}

struct Journey: Decodable {
    struct Stop: Decodable, Identifiable {
        let name, story, reference: String
        let latitude, longitude: Double
        var id: String { name }
        var point: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }
    let title: String
    let stops: [Stop]
}

struct QuizItem: Decodable {
    let prompt, answer, reference: String
    let choices: [String]
}

struct MinistryLibrary: Decodable {
    let studies: [StudyPlan]
    let journeys: [Journey]
    let questions: [QuizItem]
    let homeCourse, homeStories, guides: [[String]]
    static let shared: MinistryLibrary = {
        guard let file = Bundle.main.url(forResource: "Library", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let value = try? JSONDecoder().decode(MinistryLibrary.self, from: data),
              value.questions.count == 600, value.studies.count == 21, value.journeys.count == 3,
              value.homeCourse.count == 30 else { preconditionFailure("Check bundled study data") }
        return value
    }()
}

struct ChurchPost: Codable, Identifiable {
    var id: String
    let kind, title, day, body: String
    var url: String? = nil
    var label: String? = nil
    var extra: String? = nil
    var link: URL? {
        guard let url = URL(string: url ?? extra ?? ""), url.scheme?.lowercased() == "https",
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }
    var playable: URL? {
        guard let u = link, ["mp3","m4a","wav","aac","mp4","mov","m3u8"].contains(u.pathExtension.lowercased()) else { return nil }
        return u
    }
}

struct ChurchFeed {
    struct Community: Decodable { let items: [ChurchPost] }
    struct Changes: Decodable {
        struct Message: Decodable { let date, title, url: String }
        let cancel: [String]
        var notice: String?
        var messages: [Message]?
    }
    var entries: [ChurchPost] = []
    var canceled: [String] = []
    var notice = ""
    var incomplete = true
    static func fetch(_ path: String) async throws -> Data {
        var request = URLRequest(url: Trinity.site.appendingPathComponent(path))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 14
        let (data,response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 5000000 else { throw URLError(.badServerResponse) }
        return data
    }
    static func load() async -> ChurchFeed {
        async let first = try? fetch("api/hub/public")
        async let second = try? fetch("api/community")
        async let third = try? fetch("api/hub/services")
        async let fourth = try? fetch("api/updates.js")
        return await decode(publicData: first, communityData: second, serviceData: third, changesData: fourth)
    }
    static func decode(publicData: Data?, communityData: Data?, serviceData: Data?, changesData: Data?) -> ChurchFeed {
        let decoder = JSONDecoder()
        let items = try? decoder.decode([ChurchPost].self, from: publicData ?? Data())
        let community = try? decoder.decode(Community.self, from: communityData ?? Data())
        let services = try? decoder.decode([ChurchPost].self, from: serviceData ?? Data())
        let script = String(decoding: changesData ?? Data(), as: UTF8.self)
        var changes: Changes?
        if let a = script.firstIndex(of: "{"), let b = script.lastIndex(of: "}"), a < b {
            changes = try? decoder.decode(Changes.self, from: Data(script[a...b].utf8))
        }
        var records = (items ?? []).filter { ["bulletin","event","alert"].contains($0.kind) }
        records += (community?.items ?? []).filter { ["news","sermon"].contains($0.kind) }
        records += (services ?? []).filter { ["message","outline","setlist","series","article"].contains($0.kind) }
        for message in changes?.messages ?? [] where message.date <= ChurchDates.key(Date()) {
            if !records.contains(where: { $0.url == message.url }) {
                records.append(ChurchPost(id: "media-" + message.url, kind: "sermon", title: message.title, day: message.date, body: "", url: message.url))
            }
        }
        return ChurchFeed(entries: records.sorted { $0.day > $1.day }, canceled: changes?.cancel ?? [], notice: changes?.notice ?? "", incomplete: items == nil || community == nil || services == nil || changes == nil)
    }
}

enum ChurchDates {
    static let calendar = Trinity.calendar
    static func key(_ day: Date) -> String {
        let c = calendar.dateComponents([.year,.month,.day], from: day)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func next(_ canceled: [String], from now: Date = Date()) -> Date {
        for n in 0...370 {
            let day = calendar.date(byAdding: .day, value: n, to: now)!
            if calendar.component(.weekday, from: day) == 1 && !canceled.contains(key(day)) {
                let service = calendar.date(bySettingHour: 10, minute: 30, second: 0, of: day)!
                if service.addingTimeInterval(7200) > now { return service }
            }
        }
        return .distantFuture
    }
    static func label(_ day: Date, time: Bool = false) -> String {
        let f = DateFormatter()
        f.timeZone = calendar.timeZone
        f.dateFormat = time ? "h:mm a" : "EEEE, MMMM d"
        return f.string(from: day)
    }
}

enum ReadingWeek {
    static func label(_ date: Date, pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = ChurchDates.calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
    static func counts(_ records: [String:Double], now: Date) -> [Int] {
        let totals = records.values.filter { $0 > 0 }.reduce(into: [String:Int]()) { result, stamp in
            result[ChurchDates.key(Date(timeIntervalSince1970: stamp)), default: 0] += 1
        }
        return (0..<7).map { i in
            let date = ChurchDates.calendar.date(byAdding: .day, value: i-6, to: now)!
            return totals[ChurchDates.key(date)] ?? 0
        }
    }
}
