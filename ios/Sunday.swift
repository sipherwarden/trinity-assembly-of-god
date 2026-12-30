import SwiftUI
import MapKit
import AVKit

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
