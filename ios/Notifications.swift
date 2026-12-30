import SwiftUI
import UserNotifications
import CloudKit
import BackgroundTasks

@MainActor
final class TrinityDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        if UserDefaults.standard.bool(forKey: "cloudNotices") && CloudAccess.available { application.registerForRemoteNotifications() }
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = ShareScene.self
        return config
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        UserDefaults.standard.set("Remote alerts unavailable. Check the signed app configuration.", forKey: "pushWarning")
    }
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        UserDefaults.standard.removeObject(forKey: "pushWarning")
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner,.sound] }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        await MainActor.run {
            let tab = id.hasPrefix("TrinityReading") ? 0 : 2
            UserDefaults.standard.set(tab, forKey: "openTrinityTab")
            NotificationCenter.default.post(name: .init("openTrinityAlert"), object: nil)
        }
    }
}

enum TrinityAlerts {
    static let refreshID = "org.trinityassemblyjc.Trinity.news"
    static let notificationCenter = UNUserNotificationCenter.current()
    static func allowed() async throws -> Bool {
        try await notificationCenter.requestAuthorization(options: [.alert,.sound])
    }
    static func message(_ title: String, _ body: String) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        return c
    }
    static func schedule(_ key: String, _ date: Date, _ title: String, _ body: String) async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var components = calendar.dateComponents([.year,.month,.day,.hour,.minute], from: date)
        components.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try await notificationCenter.add(UNNotificationRequest(identifier: key, content: message(title,body), trigger: trigger))
    }
    static func remove(_ prefix: String) async {
        let requests = await notificationCenter.pendingNotificationRequests()
        notificationCenter.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier).filter { $0.hasPrefix(prefix) })
    }
    static func departure(_ time: Date) async -> String {
        do {
            guard time > Date(), try await allowed() else { return "Enable alerts or select a future time." }
            try await schedule("TrinityLeave", time, "Time to leave for Trinity", "Allow time to arrive and find a seat.")
            return "Departure reminder saved."
        } catch { return "Couldn’t schedule the reminder." }
    }
    static func daily(_ time: Date) async throws {
        let calendar = Calendar.current
        let clock = calendar.dateComponents([.hour,.minute], from: time)
        await remove("TrinityReading")
        for i in 0..<31 {
            guard let day = calendar.date(byAdding: .day, value: i, to: Date()),
                  let fire = calendar.date(bySettingHour: clock.hour ?? 8, minute: clock.minute ?? 0, second: 0, of: day), fire > Date() else { continue }
            let reading = Trinity.reading(fire)
            try await schedule("TrinityReading." + ChurchDates.key(fire), fire, reading.reference + " · KJV", reading.text)
        }
        UserDefaults.standard.set(time, forKey: "verseAlarm")
    }
    static func worship(_ cancellations: [String]) async throws {
        await remove("TrinitySunday")
        var day = ChurchDates.next(cancellations)
        for _ in 0..<24 {
            guard day != .distantFuture else { break }
            let when = day.addingTimeInterval(-3600)
            if when > Date() {
                try await schedule("TrinitySunday." + ChurchDates.key(day), when, "Sunday at Trinity", "Worship starts at 10:30 AM Eastern. Check today’s bulletin for any changes.")
            }
            day = ChurchDates.next(cancellations, from: day.addingTimeInterval(10800))
        }
    }
    static func requestRefresh() {
        guard UserDefaults.standard.bool(forKey: "checkAnnouncements") else { return }
        let task = BGAppRefreshTaskRequest(identifier: refreshID)
        task.earliestBeginDate = Date(timeIntervalSinceNow: 7200)
        try? BGTaskScheduler.shared.submit(task)
    }
    static func observe(_ feed: ChurchFeed, background: Bool) async {
        let prefs = UserDefaults.standard
        guard prefs.bool(forKey: "checkAnnouncements"), !feed.incomplete else { return }
        let entries = feed.entries.filter { ["news","alert","article"].contains($0.kind) }
        let seen = prefs.stringArray(forKey: "knownTrinityNews")
        if background, let seen, let fresh = entries.first(where: { !seen.contains($0.id) }) {
            let content = message("News from Trinity", fresh.title)
            let request = UNNotificationRequest(identifier: "TrinityNews", content: content, trigger: nil)
            try? await notificationCenter.add(request)
        }
        prefs.set(entries.map(\.id), forKey: "knownTrinityNews")
    }
    static func backgroundCheck() async {
        requestRefresh()
        guard UserDefaults.standard.bool(forKey: "checkAnnouncements") else { return }
        let feed = await ChurchFeed.load()
        guard !Task.isCancelled else { return }
        await observe(feed, background: true)
        if UserDefaults.standard.bool(forKey: "worshipAlerts"), !feed.incomplete {
            try? await worship(feed.canceled)
        }
    }
    static func renew() async {
        let prefs = UserDefaults.standard
        if let time = prefs.object(forKey: "verseAlarm") as? Date { try? await daily(time) }
        if prefs.bool(forKey: "worshipAlerts") || prefs.bool(forKey: "checkAnnouncements") {
            let feed = await ChurchFeed.load()
            await observe(feed, background: false)
            if prefs.bool(forKey: "worshipAlerts"), !feed.incomplete { try? await worship(feed.canceled) }
        }
    }
    @MainActor static func cloud(_ enable: Bool) async throws {
        guard CloudAccess.available else { throw URLError(.userAuthenticationRequired) }
        let db = CKContainer.default().publicCloudDatabase
        let id = "TrinityPublicNotices"
        if enable {
            let subscription = CKQuerySubscription(recordType: "TrinityAnnouncement", predicate: NSPredicate(value: true), subscriptionID: id, options: [.firesOnRecordCreation])
            let info = CKSubscription.NotificationInfo()
            info.alertBody = "Trinity has an announcement. Open the Sunday bulletin to read it."
            info.soundName = "default"
            subscription.notificationInfo = info
            _ = try await db.save(subscription)
            UIApplication.shared.registerForRemoteNotifications()
        } else {
            do { _ = try await db.deleteSubscription(withID: id) }
            catch let error as CKError where error.code == .unknownItem {}
            UIApplication.shared.unregisterForRemoteNotifications()
        }
        UserDefaults.standard.set(enable, forKey: "cloudNotices")
    }
}

struct AlertPreferences: View {
    @AppStorage("worshipAlerts") private var worship = false
    @AppStorage("checkAnnouncements") private var background = false
    @AppStorage("cloudNotices") private var push = false
    @AppStorage("pushWarning") private var warning = ""
    @State private var status = ""
    @State private var busy = false
    func perform(_ enabled: Bool, action: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                if enabled {
                    guard try await TrinityAlerts.allowed() else { status = "Allow notifications in iPhone Settings first."; return }
                }
                try await action()
                status = "Notification choices saved."
            } catch { status = "Couldn’t update that choice. Check iCloud, notification access and your internet connection." }
        }
    }
    var body: some View {
        Form {
            Section("Sunday worship") {
                Button(worship ? "Turn off Sunday alerts" : "Remind me one hour before worship") {
                    perform(!worship) {
                        if worship { await TrinityAlerts.remove("TrinitySunday") }
                        else {
                            let feed = await ChurchFeed.load()
                            guard !feed.incomplete else { throw URLError(.cannotLoadFromNetwork) }
                            try await TrinityAlerts.worship(feed.canceled)
                        }
                        worship.toggle()
                    }
                }
                Button("Remove departure alert") { Task { await TrinityAlerts.remove("TrinityLeave"); status = "Departure reminder cleared." } }
                Text("Worship reminders follow Eastern time. Open Trinity to update dates and cancellations. Check the bulletin before leaving.").font(.caption)
            }
            Section("Website updates") {
                Button(background ? "Turn off website checks" : "Check for new announcements") {
                    perform(!background) {
                        if background {
                            background = false
                            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: TrinityAlerts.refreshID)
                            UserDefaults.standard.removeObject(forKey: "knownTrinityNews")
                        } else {
                            let feed = await ChurchFeed.load()
                            guard !feed.incomplete else { throw URLError(.cannotLoadFromNetwork) }
                            background = true
                            await TrinityAlerts.observe(feed, background: false)
                            TrinityAlerts.requestRefresh()
                        }
                    }
                }
                Text("iOS decides when to refresh. Background alerts can be delayed or skipped.").font(.caption)
            }
            Section("Church push notifications") {
                if CloudAccess.available {
                    Button(push ? "Unsubscribe from church push" : "Subscribe to church push") {
                        perform(!push) { try await TrinityAlerts.cloud(!push) }
                    }
                    Text("Applies to this iCloud subscription. Only notices released by the church through CloudKit trigger push alerts.").font(.caption)
                } else { Text("Push requires an iCloud account and a provisioned Trinity app. Local reminders are available separately.") }
                if !warning.isEmpty { Text(warning) }
            }
            if busy { ProgressView() }
            if !status.isEmpty { Text(status) }
        }.disabled(busy).navigationTitle("Notifications")
    }
}
