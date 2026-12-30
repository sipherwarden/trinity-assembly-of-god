import SwiftUI
import MapKit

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

enum CloudAccess {
    static var available: Bool {
#if targetEnvironment(simulator)
        return false
#else
        return FileManager.default.ubiquityIdentityToken != nil
#endif
    }
}

// Each lesson has its own timestamp so two devices can complete different lessons offline.
@MainActor
final class ReadingProgress: ObservableObject {
    static let ids = Set(MinistryLibrary.shared.studies.flatMap { $0.lessons.map(\.id) })
    @Published private(set) var records = UserDefaults.standard.dictionary(forKey: "lessonHistory") as? [String: Double] ?? [:]
    @Published private(set) var scores = UserDefaults.standard.dictionary(forKey: "quizStars") as? [String: Int] ?? [:]
    @Published private(set) var useCloud = UserDefaults.standard.bool(forKey: "syncReading")
    @Published var message = ""
    var count: Int { records.values.filter { $0 > 0 }.count }
    var stars: Int { scores.values.filter { $0 >= 4 }.count }
    var continuation: StudyLesson? {
        guard let id = UserDefaults.standard.string(forKey: "recentLesson") else { return nil }
        return MinistryLibrary.shared.studies.flatMap(\.lessons).first { $0.id == id }
    }
    func completed(_ lesson: StudyLesson) -> Bool { (records[lesson.id] ?? 0) > 0 }
    func record(_ lesson: StudyLesson) {
        let value = Date().timeIntervalSince1970 * (completed(lesson) ? -1 : 1)
        records[lesson.id] = value
        UserDefaults.standard.set(records, forKey: "lessonHistory")
        if useCloud && CloudAccess.available {
            NSUbiquitousKeyValueStore.default.set(value, forKey: "lesson." + lesson.id)
        }
    }
    func best(_ round: Int, _ score: Int) {
        scores[String(round)] = max(score, scores[String(round)] ?? 0)
        UserDefaults.standard.set(scores, forKey: "quizStars")
    }
    func configure(_ enabled: Bool) {
        useCloud = enabled && CloudAccess.available
        UserDefaults.standard.set(useCloud, forKey: "syncReading")
        message = useCloud ? "Reading checkmarks will sync on this iCloud account." : "iCloud sync is off. Copies already synced remain in iCloud."
        sync()
    }
    func sync() {
        guard useCloud, CloudAccess.available else { return }
        let cloud = NSUbiquitousKeyValueStore.default
        _ = cloud.synchronize()
        var updated = records
        for key in Self.ids {
            let local = updated[key] ?? 0, remote = cloud.double(forKey: "lesson." + key)
            if abs(local) < abs(remote) { updated[key] = remote }
            if abs(local) > abs(remote) { cloud.set(local, forKey: "lesson." + key) }
        }
        if records != updated {
            records = updated
            UserDefaults.standard.set(records, forKey: "lessonHistory")
        }
    }
    func accountChanged() {
        configure(false)
        message = "iCloud account changed. Check the account before enabling sync again."
    }
}

struct ScripturePanel: View {
    let text: String
    let reference: String
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(text).font(.system(.title2, design: .serif)).fixedSize(horizontal: false, vertical: true)
            Text(reference + " · KJV").font(.subheadline.bold())
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 15)
        .listRowBackground(Color(red: 0.15, green: 0.22, blue: 0.17))
    }
}

struct StudyLibraryView: View {
    @EnvironmentObject private var progress: ReadingProgress
    @State private var query = ""
    let library = MinistryLibrary.shared
    var matches: [StudyLesson] {
        library.studies.flatMap(\.lessons).filter {
            [$0.name, $0.reference, $0.verse, $0.thought].joined(separator: " ").localizedCaseInsensitiveContains(query)
        }
    }
    var body: some View {
        List {
            if query.isEmpty {
                Section {
                    ProgressView(value: Double(progress.count), total: 200) { Text("\(progress.count) of 200 lessons") }
                    if let recent = progress.continuation {
                        NavigationLink("Resume · " + recent.name) { LessonView(lesson: recent) }
                    }
                }
                Section("21 plans · available offline") {
                    ForEach(library.studies) { plan in
                        let done = plan.lessons.filter { progress.completed($0) }.count
                        NavigationLink {
                            List {
                                ForEach(plan.lessons) { lesson in
                                    NavigationLink { LessonView(lesson: lesson) } label: { LessonRow(item: lesson) }
                                }
                            }.navigationTitle(plan.title)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(plan.title).font(.headline)
                                Text("\(done) of \(plan.lessons.count) days").font(.subheadline).foregroundStyle(.secondary)
                                ProgressView(value: Double(done), total: Double(plan.lessons.count))
                            }.padding(.vertical, 5)
                        }
                    }
                }
            } else {
                let results = matches
                if results.isEmpty { ContentUnavailableView.search(text: query) }
                ForEach(results) { lesson in
                    NavigationLink { LessonView(lesson: lesson) } label: { LessonRow(item: lesson) }
                }
            }
        }
        .searchable(text: $query, prompt: "Lesson, passage or keyword")
        .navigationTitle("Bible study")
    }
}

struct LessonRow: View {
    let item: StudyLesson
    @EnvironmentObject private var progress: ReadingProgress
    var body: some View {
        Label {
            VStack(alignment: .leading) {
                Text(item.name)
                Text(item.reference).font(.caption).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: progress.completed(item) ? "checkmark.circle.fill" : "circle")
                .accessibilityLabel(progress.completed(item) ? "Complete" : "To read")
        }
    }
}

struct LessonView: View {
    let lesson: StudyLesson
    @EnvironmentObject private var progress: ReadingProgress
    var plan: StudyPlan? { MinistryLibrary.shared.studies.first { p in p.lessons.contains { $0.id == lesson.id } } }
    var body: some View {
        List {
            Section { ScripturePanel(text: lesson.verse, reference: lesson.reference) }
            Section(lesson.name) { Text(lesson.thought).lineSpacing(5).textSelection(.enabled) }
            Section("Think it over") { Text(lesson.first); Text(lesson.second) }
            Section("Try this today") { Text(lesson.action) }
            Section {
                Button(progress.completed(lesson) ? "Mark incomplete" : "Complete lesson") { progress.record(lesson) }
                if let plan, let idx = plan.lessons.firstIndex(where: { $0.id == lesson.id }), idx+1 < plan.lessons.count {
                    let next = plan.lessons[idx+1]
                    NavigationLink("Next · " + next.name) { LessonView(lesson: next) }
                }
                ShareLink(item: URL(string: "study/#" + lesson.path, relativeTo: Trinity.site)!.absoluteURL)
            }
        }
        .navigationTitle(plan?.title ?? "Bible study")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { UserDefaults.standard.set(lesson.id, forKey: "recentLesson") }
    }
}

struct BibleJourneys: View {
    let routes = MinistryLibrary.shared.journeys
    @State private var route = 0
    @State private var stop = 0
    @State private var camera: MapCameraPosition = .automatic
    var body: some View {
        let trip = routes[route]
        let place = trip.stops[stop]
        List {
            Picker("Journey", selection: Binding(get: { route }, set: { value in stop = 0; route = value; camera = .automatic })) {
                ForEach(routes.indices, id: \.self) { i in Text(routes[i].title).tag(i) }
            }
            Section {
                Map(position: $camera) {
                    MapPolyline(coordinates: trip.stops.map(\.point)).stroke(.orange, lineWidth: 3)
                    ForEach(trip.stops.indices, id: \.self) { n in
                        Annotation(trip.stops[n].name, coordinate: trip.stops[n].point) {
                            Button { stop = n } label: {
                                Text("\(n+1)").font(.headline).foregroundStyle(.white)
                                    .frame(width: 32, height: 32).background(stop == n ? Color.brown : .indigo, in: Circle())
                            }.accessibilityLabel(trip.stops[n].name)
                        }
                    }
                }.frame(height: 300).listRowInsets(EdgeInsets())
                Button("Show whole journey") { camera = .automatic }
                Text("Approximate locations connected in reading order. The line does not trace ancient roads.").font(.footnote)
            }
            Section("Stop \(stop+1) of \(trip.stops.count)") {
                Text(place.name).font(.title2.bold())
                Text(place.story)
                Text(place.reference).bold()
                HStack {
                    Button("Previous") { stop -= 1; camera = .automatic }.disabled(stop == 0)
                    Spacer()
                    Button("Zoom in") { camera = .region(.init(center: place.point, latitudinalMeters: 12000, longitudinalMeters: 12000)) }
                    Spacer()
                    Button("Next") { stop += 1; camera = .automatic }.disabled(stop+1 == trip.stops.count)
                }.buttonStyle(.borderless)
            }
            Section("Map references") {
                Link("Trinity atlas and sources", destination: Trinity.site.appendingPathComponent("sources/"))
                Link("OpenBible.info · Acts", destination: URL(string: "https://www.openbible.info/geo/")!)
                Link("Location data © OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                Link("Source license · CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
            }
        }.navigationTitle("Bible journeys")
    }
}

struct BibleChallenge: View {
    @EnvironmentObject private var progress: ReadingProgress
    @State private var level = 0
    var body: some View {
        List {
            Section {
                Label("\(progress.stars) stars · \(progress.scores.count) rounds played", systemImage: "star.fill")
                Text("Earn a star with four correct answers. Try all 120 rounds, five questions at a time.").font(.subheadline)
                Picker("Difficulty", selection: $level) {
                    Text("Easy").tag(0)
                    Text("Medium").tag(1)
                    Text("Hard").tag(2)
                }.pickerStyle(.segmented)
            }
            Section(["Name the book", "Supply the missing word", "Find the verse"][level]) {
                ForEach(0..<40, id: \.self) { n in
                    let round = level*40+n
                    NavigationLink { TriviaView(round: round) } label: {
                        HStack {
                            Text("Round \(n+1)")
                            Spacer()
                            if let score = progress.scores[String(round)] {
                                Text("\(score)/5")
                                if score >= 4 { Image(systemName: "star.fill").foregroundStyle(.orange) }
                            }
                        }
                    }
                }
            }
        }.navigationTitle("Bible trivia")
    }
}

struct TriviaView: View {
    let round: Int
    @EnvironmentObject private var progress: ReadingProgress
    @State private var step = 0
    @State private var score = 0
    @State private var answer = ""
    @State private var result: Bool?
    func check(_ guess: String) {
        guard result == nil, step < 5 else { return }
        let q = MinistryLibrary.shared.questions[round*5+step]
        result = guess.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == q.answer.lowercased()
        if result == true { score += 1 }
        if step == 4 { progress.best(round, score) }
    }
    var body: some View {
        List {
            if step < 5 {
                let question = MinistryLibrary.shared.questions[round*5+step]
                Section("Question \(step+1) of 5 · \(score) correct") {
                    Text(question.prompt).font(.system(.title3, design: .serif))
                }
                if let result {
                    Section(result ? "Correct" : "Keep practicing") {
                        Text(question.answer).bold()
                        Text(question.reference + " · KJV")
                        Button(step == 4 ? "See score" : "Next question") { step += 1; self.result = nil; answer = "" }
                    }
                } else if question.choices.isEmpty {
                    TextField("Missing word", text: $answer).autocorrectionDisabled()
                    Button("Check answer") { check(answer) }.disabled(answer.isEmpty)
                } else {
                    ForEach(question.choices.sorted(), id: \.self) { guess in
                        Button(guess) { check(guess) }
                    }
                }
            } else {
                Label("\(score) of 5 correct", systemImage: score >= 4 ? "star.fill" : "book")
                Button("Play again") { step = 0; score = 0 }
            }
        }.navigationTitle("Round \(round % 40 + 1)")
    }
}
