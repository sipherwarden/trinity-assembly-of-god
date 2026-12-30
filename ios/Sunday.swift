import SwiftUI
import MapKit
import AVKit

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
        let decoder = JSONDecoder()
        let items = try? decoder.decode([ChurchPost].self, from: await first ?? Data())
        let community = try? decoder.decode(Community.self, from: await second ?? Data())
        let services = try? decoder.decode([ChurchPost].self, from: await third ?? Data())
        let script = String(decoding: await fourth ?? Data(), as: UTF8.self)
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

@MainActor
final class SundayModel: ObservableObject {
    @Published var feed = ChurchFeed()
    @Published var refreshed: Date?
    private var busy = false
    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let latest = await ChurchFeed.load()
        guard !Task.isCancelled else { return }
        feed = latest
        refreshed = Date()
    }
}

struct SundayBulletin: View {
    @EnvironmentObject private var church: SundayModel
    @Environment(\.scenePhase) private var phase
    let now: Date
    var body: some View {
        let service = ChurchDates.next(church.feed.canceled, from: now)
        let day = ChurchDates.key(service)
        let current = church.feed.entries.filter { ["setlist","outline","message"].contains($0.kind) && $0.day == day }
        let bulletin = church.feed.entries.filter { $0.kind == "bulletin" }
        let news = church.feed.entries.filter { ["alert","article","news"].contains($0.kind) }
        let events = church.feed.entries.filter { $0.kind == "event" && $0.day >= ChurchDates.key(now) }.reversed()
        List {
            Section("Sunday at Trinity") {
                Text(ChurchDates.label(service)).font(.title2.bold())
                Text("10:30 AM – 12:30 PM Eastern")
                if church.feed.canceled.contains(ChurchDates.key(now)) {
                    Text("Today’s regular service is canceled.").foregroundStyle(.red)
                }
                if !church.feed.notice.isEmpty { Text(church.feed.notice).bold() }
                if church.refreshed == nil { ProgressView("Checking updates…") }
                else if church.feed.incomplete { Text("Some updates are unavailable. Confirm the schedule before traveling.") }
                else if let date = church.refreshed { Text("Updated \(date.formatted(date: .omitted, time: .shortened))").font(.caption) }
                Button("Refresh bulletin") { Task { await church.refresh() } }
            }
            if !news.isEmpty { Section("Announcements") { ForEach(news) { Notice(post: $0) } } }
            Section("Order of worship") {
                ForEach(bulletin + current) { Notice(post: $0) }
                if current.isEmpty && bulletin.isEmpty {
                    Text("No program has been posted. We gather for worship, prayer and teaching from Scripture.")
                    Text("For reflection · Hebrews 10:25").bold()
                    Text("Who might appreciate a word of encouragement this Sunday?")
                }
                ChurchLink("Follow the speaker", "book", "companion")
                ChurchLink("Fill in the sermon outline", "pencil", "outline")
            }
            if !events.isEmpty { Section("Coming up") { ForEach(Array(events)) { Notice(post: $0) } } }
            ShareLink(item: URL(string: "connect/#bulletin", relativeTo: Trinity.site)!.absoluteURL)
        }
        .navigationTitle("Sunday bulletin")
        .refreshable { await church.refresh() }
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await church.refresh()
                do { try await Task.sleep(for: .seconds(90)) } catch { return }
            }
        }
    }
}

struct Notice: View {
    let post: ChurchPost
    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text(post.day).font(.caption)
                if let caption = post.label, !caption.isEmpty { Text(caption).bold() }
                Text(post.body.replacingOccurrences(of: "[[", with: "").replacingOccurrences(of: "]]", with: "")).textSelection(.enabled)
                if let url = post.link { Link("More information", destination: url) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        } label: { Text(post.title) }
    }
}

@MainActor
final class DriveEstimate: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var minutes: Int?
    @Published var status = ""
    @Published var working = false
    private let manager = CLLocationManager()
    private var wantsLocation = false
    func estimate() {
        working = true
        minutes = nil
        wantsLocation = true
        status = "Getting a driving estimate…"
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        checkPermission()
    }
    private func checkPermission() {
        guard wantsLocation else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: wantsLocation = false; manager.requestLocation()
        default: failed("Location is off. Enter your driving time below or use Maps.")
        }
    }
    private func failed(_ text: String) {
        status = text
        working = false
        wantsLocation = false
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.checkPermission() }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.failed("No estimate available. Use Maps or enter your travel time.") }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let point = locations.last else { return }
        Task { @MainActor in
            do {
                let geocoder = CLGeocoder()
                let matches = try await geocoder.geocodeAddressString("617 University Parkway, Johnson City, TN 37604, United States")
                guard let destination = matches.first else { throw URLError(.cannotFindHost) }
                let request = MKDirections.Request()
                request.source = MKMapItem(placemark: MKPlacemark(coordinate: point.coordinate))
                request.destination = MKMapItem(placemark: MKPlacemark(placemark: destination))
                request.transportType = .automobile
                let eta = try await MKDirections(request: request).calculateETA()
                self.minutes = Int(ceil(eta.expectedTravelTime / 60))
                self.status = "Estimated driving time now. Sunday traffic may differ."
                self.working = false
            } catch { self.failed("Couldn’t get a route. Set your driving time below.") }
        }
    }
}

struct ArrivalPlanner: View {
    @EnvironmentObject var church: SundayModel
    @StateObject private var estimate = DriveEstimate()
    @State private var drive = 20
    @State private var early = 15
    var body: some View {
        let service = ChurchDates.next(church.feed.canceled)
        let leave = service.addingTimeInterval(-Double(drive + early)*60)
        Form {
            Section(ChurchDates.label(service)) {
                Text("617 University Parkway, Johnson City, TN 37604")
                Text("Sunday worship begins at 10:30 AM Eastern.")
                Link("Directions in Apple Maps", destination: URL(string: "https://maps.apple.com/?daddr=617+University+Parkway+Johnson+City+TN+37604&dirflg=d")!)
                if church.feed.incomplete { Text("Confirm any changes before traveling.").font(.caption) }
            }
            Section("Plan your trip") {
                Button("Estimate from my location") { estimate.estimate() }.disabled(estimate.working)
                if !estimate.status.isEmpty { Text(estimate.status).font(.footnote) }
                Stepper("Driving · \(drive) min", value: $drive, in: 0...600, step: 5)
                Stepper("Arrive early · \(early) min", value: $early, in: 0...60, step: 5)
                Text("Leave by \(ChurchDates.label(leave, time: true)) Eastern").font(.title2.bold())
                if leave > Date() {
                    Button("Remind me when to leave") {
                        Task { estimate.status = await TrinityAlerts.departure(leave) }
                    }
                } else { Text("Your planned departure time has passed.") }
            }
            Text("A departure alert is a one-time reminder. If plans change, turn it off under Notifications. Trinity does not save your starting location.").font(.footnote)
        }
        .navigationTitle("Arrival planner")
        .onChange(of: estimate.minutes) { _, minutes in if let minutes { drive = min(minutes,600) } }
        .task { await church.refresh() }
    }
}
