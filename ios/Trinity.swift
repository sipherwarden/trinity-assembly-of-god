import SwiftUI
import UserNotifications

@main
struct TrinityApp: App {
    var body: some Scene {
        WindowGroup { TrinityTabs() }
    }
}

struct TrinityTabs: View {
    @State private var tab = TrinityTabs.initialTab
    static var initialTab: Int {
#if targetEnvironment(simulator)
        if let route = ProcessInfo.processInfo.environment["TRINITY_SIMULATOR_VIEW"] {
            return ["today": 0, "bible": 1, "sunday": 2, "profile": 3][route] ?? 0
        }
#endif
        return 0
    }
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { TodayScreen() }
                .tabItem { Label("Today", systemImage: "sun.max") }.tag(0)
            NavigationStack { BibleScreen() }
                .tabItem { Label("Bible", systemImage: "book") }.tag(1)
            NavigationStack { SundayScreen() }
                .tabItem { Label("Sunday", systemImage: "calendar") }.tag(2)
            NavigationStack { MyScreen() }
                .tabItem { Label("My Trinity", systemImage: "person.circle") }.tag(3)
        }
        .tint(Color(red: 0.71, green: 0.32, blue: 0.14))
        .onOpenURL { url in
            if url.scheme == "trinityjc" { tab = url.host == "bible" ? 1 : 0 }
        }
    }
}

struct ChurchLink: View {
    let title: String
    let systemImage: String
    let path: String
    init(_ title: String, _ systemImage: String, _ path: String) {
        self.title = title
        self.systemImage = systemImage
        self.path = path
    }
    var body: some View {
        Link(destination: URL(string: "connect/#" + path, relativeTo: Trinity.site)!.absoluteURL) {
            Label(title, systemImage: systemImage)
        }
    }
}

struct TodayScreen: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            let reading = Trinity.reading(context.date)
            List {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("TRINITY ASSEMBLY OF GOD").font(.caption.bold()).tracking(1)
                        Text(reading.text).font(.system(.title2, design: .serif))
                        Text(reading.reference + " · KJV").font(.headline)
                        ShareLink(item: reading.text + "\n" + reading.reference + " · KJV")
                    }
                    .padding(.vertical, 16)
                    .foregroundStyle(.white)
                    .tint(.white)
                }.listRowBackground(Color(red: 0.15, green: 0.22, blue: 0.17))
                Section(reading.title) {
                    Text(reading.thought)
                    Text(reading.question).bold()
                    Text(reading.prayer).italic()
                }
                Section("Grow in faith") {
                    Link("Explore 200 study lessons", destination: Trinity.site.appendingPathComponent("study/"))
                    ChurchLink("Make a reading plan", "checklist", "readingPlan")
                    ChurchLink("Family devotionals", "house", "family/course")
                    ChurchLink("Chapter commentary", "books.vertical", "comment")
                    ChurchLink("Explore 350 topics", "text.magnifyingglass", "topics")
                    ChurchLink("All tools", "square.grid.2x2", "discover")
                }
            }.navigationTitle("Today")
        }
    }
}

struct ScriptureBook: Decodable, Identifiable {
    let name: String
    let chapters: [[String]]
    var id: String { name }
    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        name = try row.decode(String.self)
        chapters = try row.decode([[String]].self)
    }
}

struct BibleScreen: View {
    @State private var books: [ScriptureBook] = []
    @State private var search = ""
    @State private var failed = false
    @AppStorage("book") private var currentBook = 42
    @AppStorage("chapter") private var chapter = 0
    @AppStorage("large") private var large = false
    var body: some View {
        Group {
            if books.indices.contains(currentBook), books[currentBook].chapters.indices.contains(chapter) {
                let book = books[currentBook]
                let verses = book.chapters[chapter]
                List {
                    Section {
                        Picker("Book", selection: Binding(get: { currentBook }, set: { chapter = 0; currentBook = $0; search = "" })) {
                            ForEach(books.indices, id: \.self) { i in Text(books[i].name).tag(i) }
                        }
                        Picker("Chapter", selection: $chapter) {
                            ForEach(book.chapters.indices, id: \.self) { i in Text(String(i + 1)).tag(i) }
                        }
                        Toggle("Larger type", isOn: $large)
                    }
                    Section(book.name + " \(chapter + 1) · KJV") {
                        ForEach(verses.indices.filter { search.isEmpty || verses[$0].localizedCaseInsensitiveContains(search) }, id: \.self) { idx in
                            Text("\(idx + 1)  " + verses[idx])
                                .font(.system(large ? .title2 : .body, design: .serif))
                                .lineSpacing(5)
                                .textSelection(.enabled)
                                .padding(.vertical, 5)
                                .contextMenu {
                                    ShareLink(item: verses[idx] + "\n" + book.name + " \(chapter + 1):\(idx + 1) · KJV")
                                }
                        }
                    }
                    HStack {
                        Button("Previous") { chapter -= 1; search = "" }.disabled(chapter == 0)
                        Spacer()
                        Button("Next") { chapter += 1; search = "" }.disabled(chapter + 1 >= book.chapters.count)
                    }.buttonStyle(.borderless)
                    ChurchLink("Study this chapter online", "books.vertical", "comment/\(currentBook)/\(chapter+1)")
                }.searchable(text: $search, prompt: "Search this chapter")
            } else if failed {
                Text("The bundled Bible could not be opened.")
            } else { ProgressView("Opening Bible…") }
        }
        .navigationTitle("Bible")
        .task {
            guard books.isEmpty else { return }
            guard let url = Bundle.main.url(forResource: "kjv", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let library = try? JSONDecoder().decode([ScriptureBook].self, from: data),
                  library.count == 66 else { failed = true; return }
            if !library.indices.contains(currentBook) || !library[currentBook].chapters.indices.contains(chapter) {
                currentBook = 0
                chapter = 0
            }
            books = library
        }
    }
}

struct ChurchUpdate: Decodable, Identifiable {
    let id: String
    let title: String
    let kind: String
    let day: String
    let label: String
    let body: String
}

struct SundayScreen: View {
    @State private var posts: [ChurchUpdate] = []
    @State private var status = "Checking for updates…"
    func reload() async {
        do {
            let (data, response) = try await URLSession.shared.data(from: Trinity.site.appendingPathComponent("api/hub/services"))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            posts = try JSONDecoder().decode([ChurchUpdate].self, from: data)
                .filter { ["message","article","setlist","series"].contains($0.kind) }
                .sorted { $0.day > $1.day }
            status = posts.isEmpty ? "No new posts yet." : "Pull down to refresh."
        } catch { status = "Couldn’t refresh. Check your connection." }
    }
    var body: some View {
        List {
            Section("Trinity Assembly of God") {
                Text("Sundays · 10:30 AM – 12:30 PM Eastern").bold()
                Text("617 University Parkway\nJohnson City, TN 37604")
                Link("Directions", destination: URL(string: "https://maps.apple.com/?daddr=617+University+Parkway+Johnson+City+TN")!)
                Link("Call (423) 926-4061", destination: URL(string: "tel:+14239264061")!)
            }
            Section("During worship") {
                ChurchLink("Follow Scripture", "book", "companion")
                ChurchLink("Message outline", "pencil", "outline")
                ChurchLink("Check in", "checkmark.circle", "checkin")
                ChurchLink("Service changes and events", "calendar", "events")
                ChurchLink("Worship songs", "music.note", "setlist")
                Link("Subscribe to the church calendar", destination: URL(string: "webcal://trinity-assembly-jc.jctn.workers.dev/api/trinity.ics")!)
            }
            Section("From Trinity") {
                Text(status).font(.caption)
                ForEach(posts.prefix(12)) { post in
                    DisclosureGroup(post.title + " · " + post.day) {
                        Text(post.label).font(.headline)
                        Text(post.body)
                    }
                }
            }
        }.navigationTitle("Sunday").task { await reload() }.refreshable { await reload() }
    }
}

struct MyScreen: View {
    @State private var time = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var notice = "No reminder set."
    let center = UNUserNotificationCenter.current()
    let key = "TrinityReading"
    var body: some View {
        Form {
            Section("Daily reading reminder") {
                DatePicker("Local time", selection: $time, displayedComponents: .hourAndMinute)
                Button("Save daily reminder") { Task { await schedule() } }
                Button("Turn off reminder", role: .destructive) {
                    center.removePendingNotificationRequests(withIdentifiers: [key])
                    notice = "Reminder off."
                }
                Text(notice).font(.caption)
            }
            Section("On this iPhone") {
                Text("Add the Trinity verse widget from the Home Screen widget gallery. The Bible and daily verse work offline. Online tools open in your browser and use that browser’s sign-in and saved progress.")
                ChurchLink("Account", "person", "account")
                ChurchLink("Staff sign-in", "key", "admin")
                Link("Privacy", destination: Trinity.site.appendingPathComponent("privacy/"))
                Link("Sources", destination: Trinity.site.appendingPathComponent("sources/"))
            }
        }.navigationTitle("My Trinity")
        .task {
            let requests = await center.pendingNotificationRequests()
            if let trigger = requests.first(where: { $0.identifier == key })?.trigger as? UNCalendarNotificationTrigger,
               let date = trigger.nextTriggerDate() {
                time = date
                notice = "Daily reminder at " + date.formatted(date: .omitted, time: .shortened)
            }
        }
    }
    func schedule() async {
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                notice = "Allow Trinity notifications in Settings to use reminders."
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "Trinity Assembly of God"
            content.body = "Take a moment for today’s Scripture."
            content.sound = .default
            let components = Calendar.current.dateComponents([.hour,.minute], from: time)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            try await center.add(UNNotificationRequest(identifier: key, content: content, trigger: trigger))
            notice = "Daily reminder at " + time.formatted(date: .omitted, time: .shortened)
        } catch { notice = "Couldn’t schedule this reminder. Check notification permissions." }
    }
}
