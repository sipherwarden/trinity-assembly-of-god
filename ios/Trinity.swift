import SwiftUI
import UserNotifications
import BackgroundTasks

@main
struct TrinityApp: App {
    @UIApplicationDelegateAdaptor(TrinityDelegate.self) private var delegate
    var body: some Scene {
        WindowGroup { TrinityTabs() }
            .backgroundTask(.appRefresh(TrinityAlerts.refreshID)) { await TrinityAlerts.backgroundCheck() }
    }
}

struct TrinityTabs: View {
    @StateObject private var progress = ReadingProgress()
    @StateObject private var church = SundayModel()
    @Environment(\.scenePhase) private var phase
    private func openAlert() {
        if let selected = UserDefaults.standard.object(forKey: "openTrinityTab") as? Int {
            tab = selected
            UserDefaults.standard.removeObject(forKey: "openTrinityTab")
        }
    }
    @ViewBuilder private var start: some View {
#if targetEnvironment(simulator)
        switch ProcessInfo.processInfo.environment["TRINITY_SIMULATOR_VIEW"] {
        case "study": StudyLibraryView()
        case "lesson": LessonView(lesson: MinistryLibrary.shared.studies[0].lessons[0])
        case "chapter": ChapterReader(reference: "Psalm 23:1")
        case "trivia": BibleChallenge()
        case "family": FamilyCenter()
        case "sermons": SermonPlayer()
        case "journal": PrayerJournal()
        case "dashboard": MemberDashboard()
        case "inbox": TrinityInbox()
        case "spanish": SpanishHome()
        case "bulletin": SundayBulletin(now: Date())
        case "maps": BibleJourneys()
        case "arrival": ArrivalPlanner()
        case "alerts": AlertPreferences()
        default: TodayScreen()
        }
#else
        TodayScreen()
#endif
    }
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
            NavigationStack { start }
                .tabItem { Label("Today", systemImage: "sun.max") }.tag(0)
            NavigationStack { BibleScreen() }
                .tabItem { Label("Bible", systemImage: "book") }.tag(1)
            NavigationStack { SundayScreen() }
                .tabItem { Label("Sunday", systemImage: "calendar") }.tag(2)
            NavigationStack { MyScreen() }
                .tabItem { Label("My Trinity", systemImage: "person.circle") }.tag(3)
        }
        .environmentObject(progress)
        .environmentObject(church)
        .task(id: phase) {
            if phase == .active {
                openAlert()
                progress.sync()
                await TrinityAlerts.renew()
            } else if phase == .background {
                TrinityAlerts.requestRefresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("openTrinityAlert"))) { _ in openAlert() }
        .onReceive(NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)) { note in
            if (note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int) == NSUbiquitousKeyValueStoreAccountChange {
                progress.accountChanged()
            } else { progress.sync() }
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
                }.listRowBackground(TrinityBackdrop(photo: "view"))
                Section {
                    NavigationLink { TrinityInbox() } label: { Label("Inbox", systemImage: "bell.badge") }
                    NavigationLink { MemberDashboard() } label: { Label("My dashboard", systemImage: "chart.bar") }
                    NavigationLink { SpanishHome() } label: { Label("Español", systemImage: "globe") }
                }
                Section("Explore") {
                    NavigationLink { StudyLibraryView() } label: { Label("Bible study · 200 lessons", systemImage: "books.vertical") }
                    NavigationLink { BibleJourneys() } label: { Label("Bible journeys", systemImage: "map") }
                    NavigationLink { BibleChallenge() } label: { Label("Bible trivia", systemImage: "trophy") }
                    NavigationLink { FamilyCenter() } label: { Label("Family center", systemImage: "house") }
                    NavigationLink { PrayerJournal() } label: { Label("Prayer journal", systemImage: "lock") }
                }
                Section(reading.title) {
                    Text(reading.thought)
                    Text(reading.question).bold()
                    Text(reading.prayer).italic()
                    ChapterLink(reference: reading.reference)
                }
                Section("More on the website") {
                    ChurchLink("Make a reading plan", "checklist", "readingPlan")
                    ChurchLink("Chapter commentary", "books.vertical", "comment")
                    ChurchLink("Explore 350 topics", "text.magnifyingglass", "topics")
                    ChurchLink("All tools", "square.grid.2x2", "discover")
                }
            }.navigationTitle("Today")
        }
    }
}

struct ChapterLink: View {
    let reference: String
    var body: some View {
        NavigationLink {
            ChapterReader(reference: reference)
        } label: { Label("Read full chapter", systemImage: "book") }
    }
}

struct ChapterReader: View {
    let reference: String
    @AppStorage("large") private var large = false
    var body: some View {
        if let passage = Passage(reference, in: ScriptureBook.library) {
            ScrollViewReader { proxy in
                List {
                    ForEach(passage.lines.indices, id: \.self) { i in
                        let focus = i + 1 == passage.verse
                        Text("\(i+1)  " + passage.lines[i])
                            .font(.system(large ? .title2 : .body, design: .serif))
                            .fontWeight(focus ? .semibold : .regular)
                            .lineSpacing(5)
                            .textSelection(.enabled)
                            .padding(.vertical, 6)
                            .accessibilityAddTraits(focus ? .isSelected : [])
                            .listRowBackground(focus ? Color.orange.opacity(0.19) : Color(uiColor: .secondarySystemGroupedBackground))
                            .id(i)
                    }
                }
                .navigationTitle("\(passage.book) \(passage.chapter) · KJV")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { large.toggle() } label: {
                            Label(large ? "Standard type" : "Larger type", systemImage: "textformat.size")
                        }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("Return to \(reference)") { withAnimation { proxy.scrollTo(passage.verse-1, anchor: .center) } }
                    }
                }
                .task {
                    await Task.yield()
                    proxy.scrollTo(passage.verse-1, anchor: .center)
                }
            }
        } else {
            ContentUnavailableView("Chapter unavailable", systemImage: "book.closed", description: Text(reference))
        }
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
        .toolbar { NavigationLink("Study") { StudyLibraryView() } }
        .task {
            guard books.isEmpty else { return }
            let library = ScriptureBook.library
            guard !library.isEmpty else { failed = true; return }
            if !library.indices.contains(currentBook) || !library[currentBook].chapters.indices.contains(chapter) {
                currentBook = 0
                chapter = 0
            }
            books = library
        }
    }
}

struct SundayScreen: View {
    @EnvironmentObject private var church: SundayModel
    var body: some View {
        List {
            Section("Trinity Assembly of God") {
                Text("Sundays · 10:30 AM – 12:30 PM Eastern").bold()
                Text("617 University Parkway\nJohnson City, TN 37604")
                NavigationLink {
                    TimelineView(.everyMinute) { context in SundayBulletin(now: context.date) }
                } label: { Label("Sunday bulletin", systemImage: "newspaper") }
                NavigationLink { ArrivalPlanner() } label: { Label("Plan your drive", systemImage: "car") }
                NavigationLink { SermonPlayer() } label: { Label("Sermons", systemImage: "headphones") }
                Link("Call (423) 926-4061", destination: URL(string: "tel:+14239264061")!)
            }
            if !church.feed.notice.isEmpty { Section("Notice") { Text(church.feed.notice) } }
            Section("During worship") {
                ChurchLink("Follow Scripture", "book", "companion")
                ChurchLink("Message outline", "pencil", "outline")
                ChurchLink("Check in", "checkmark.circle", "checkin")
                ChurchLink("Service changes and events", "calendar", "events")
                ChurchLink("Worship songs", "music.note", "setlist")
                Link("Subscribe to the church calendar", destination: URL(string: "webcal://trinity-assembly-jc.jctn.workers.dev/api/trinity.ics")!)
            }
        }
        .navigationTitle("Sunday")
        .task { await church.refresh() }
        .refreshable { await church.refresh() }
    }
}

struct MemberDashboard: View {
    @EnvironmentObject private var progress: ReadingProgress
    var body: some View {
        List {
            ReadingActivity(now: Date())
            Section("My studies") {
                ProgressView(value: Double(progress.count), total: 200) {
                    Text("\(progress.count) of 200 lessons completed")
                }
                if let lesson = progress.continuation {
                    NavigationLink("Resume · " + lesson.name) { LessonView(lesson: lesson) }
                }
                NavigationLink("Browse all plans") { StudyLibraryView() }
                NavigationLink("Trivia · \(progress.stars) of 120 stars") { BibleChallenge() }
                NavigationLink("Saved messages") { SermonPlayer() }
                NavigationLink("Family center") { FamilyCenter() }
            }
            Section("iCloud") {
                Toggle("Sync reading checkmarks", isOn: Binding(get: { progress.useCloud }, set: { progress.configure($0) }))
                    .disabled(!CloudAccess.available && !progress.useCloud)
                Text("Syncs completion dates across Trinity iPhone apps on your iCloud account. Your journal, trivia and website progress stay separate.").font(.caption)
                if !CloudAccess.available { Text("Requires iCloud and a provisioned Trinity app.").font(.footnote) }
                if !progress.message.isEmpty { Text(progress.message).font(.footnote) }
            }
            Section("Trinity online") {
                ChurchLink("Church account", "person", "account")
                ChurchLink("Check in", "checkmark.circle", "checkin")
                Text("Church sign-in opens in your browser.").font(.footnote)
            }
        }.navigationTitle("My dashboard")
    }
}

struct MyScreen: View {
    @State private var time = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var notice = "No reminder set."
    @State private var busy = false
    var body: some View {
        Form {
            Section {
                NavigationLink { MemberDashboard() } label: { Label("Member dashboard", systemImage: "person.circle") }
                NavigationLink { PrayerJournal() } label: { Label("Prayer journal", systemImage: "lock") }
                NavigationLink { FamilyCenter() } label: { Label("Family center", systemImage: "house") }
                NavigationLink { TrinityInbox() } label: { Label("Inbox", systemImage: "envelope") }
                NavigationLink { AlertPreferences() } label: { Label("Notifications", systemImage: "bell") }
            }
            Section("Daily verse reminder") {
                DatePicker("Local time", selection: $time, displayedComponents: .hourAndMinute)
                Button("Save daily reminder") { Task { await schedule() } }
                Button("Turn off reminder", role: .destructive) {
                    UserDefaults.standard.removeObject(forKey: "verseAlarm")
                    Task { await TrinityAlerts.remove("TrinityReading"); notice = "Reminder off." }
                }
                Text(notice).font(.caption)
                Text("Open Trinity each month to refresh the next 30 days of verses.").font(.caption)
            }.disabled(busy)
            Section("On this iPhone") {
                Text("Add the Trinity verse widget from the Home Screen widget gallery. The Bible, daily verse and lessons work offline.")
                ChurchLink("Staff sign-in", "key", "admin")
                ChurchLink("Sunday publishing studio", "calendar.badge.plus", "publishSunday")
                Link("Privacy", destination: Trinity.site.appendingPathComponent("privacy/"))
                Link("Sources", destination: Trinity.site.appendingPathComponent("sources/"))
            }
        }.navigationTitle("My Trinity")
        .task {
            if let saved = UserDefaults.standard.object(forKey: "verseAlarm") as? Date {
                time = saved
                notice = "Daily reminder at " + saved.formatted(date: .omitted, time: .shortened)
            } else if let old = await UNUserNotificationCenter.current().pendingNotificationRequests().first(where: { $0.identifier == "TrinityReading" }),
                      let date = (old.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() {
                time = date
                notice = "A reading reminder is active. Save it again to include each day’s verse."
            }
        }
    }
    func schedule() async {
        busy = true
        defer { busy = false }
        do {
            guard try await TrinityAlerts.allowed() else {
                notice = "Allow Trinity notifications in Settings to use reminders."
                return
            }
            try await TrinityAlerts.daily(time)
            notice = "Daily reminder at " + time.formatted(date: .omitted, time: .shortened)
        } catch { notice = "Couldn’t schedule this reminder. Check notification permissions." }
    }
}
