import SwiftUI
import CloudKit

final class ShareScene: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let m = connectionOptions.cloudKitShareMetadata { accept(m) }
    }
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        accept(metadata)
    }
    private func accept(_ metadata: CKShare.Metadata) {
        guard metadata.containerIdentifier == "iCloud.org.trinityassemblyjc.Trinity" else { return }
        let operation = CKAcceptSharesOperation(shareMetadatas: [metadata])
        operation.acceptSharesResultBlock = { result in
            let text: String
            switch result {
            case .success: text = "Family invitation accepted. Open the Family center to refresh."
            case .failure: text = "Couldn’t accept the invitation. Check iCloud or ask for a fresh invitation."
            }
            DispatchQueue.main.async {
                UserDefaults.standard.set(text, forKey: "familyInvitation")
                NotificationCenter.default.post(name: .init("familyInviteChanged"), object: nil)
            }
        }
        CKContainer(identifier: metadata.containerIdentifier).add(operation)
    }
}

struct SharedHome: Identifiable {
    let id = UUID()
    let share: CKShare
    let container: CKContainer
}

struct FamilySharingSheet: UIViewControllerRepresentable {
    let home: SharedHome
    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        func itemTitle(for csc: UICloudSharingController) -> String? { "Trinity · 30 days together" }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            UserDefaults.standard.set("Sharing wasn’t saved. Try again in Family center.", forKey: "familyInvitation")
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> UICloudSharingController {
        let view = UICloudSharingController(share: home.share, container: home.container)
        view.availablePermissions = [.allowPrivate, .allowReadWrite]
        view.delegate = context.coordinator
        return view
    }
    func updateUIViewController(_ uiViewController: UICloudSharingController, context: Context) {}
}

@MainActor
final class Household: ObservableObject {
    struct Group: Identifiable {
        let db: CKDatabase
        let root: CKRecord
        let mine: Bool
        var id: CKRecord.ID { root.recordID }
    }
    @Published var homes: [Group] = []
    @Published var current: CKRecord.ID?
    @Published var shareSheet: SharedHome?
    @Published var busy = false
    @Published var status = ""
    @Published var localDays = Set(UserDefaults.standard.array(forKey: "familyLocalDays") as? [Int] ?? [])
    var selected: Group? { homes.first { $0.id == current } }
    var days: Set<Int> {
        guard let selected else { return localDays }
        return Self.parse(selected.root)
    }
    private static func parse(_ record: CKRecord) -> Set<Int> {
        Set(((record["completed"] as? String) ?? "").split(separator: ",").compactMap { Int($0) }.filter { (0..<30).contains($0) })
    }
    private func rootID(_ zone: CKRecordZone.ID) -> CKRecord.ID {
        .init(recordName: "devotions", zoneID: zone)
    }
    private func run(_ job: () async throws -> Void) async {
        guard CloudAccess.available, !busy else { return }
        busy = true
        status = ""
        defer { busy = false }
        do { try await job() }
        catch { status = "Couldn’t update iCloud. Refresh and check your invitation or connection." }
    }
    func refresh() async {
        await run {
            let c = CKContainer.default()
            var found: [Group] = []
            for db in [c.privateCloudDatabase,c.sharedCloudDatabase] {
                for zone in try await db.allRecordZones() where zone.zoneID.zoneName == "TrinityFamily" {
                    if let root = try? await db.record(for: rootID(zone.zoneID)) {
                        found.append(Group(db: db, root: root, mine: db.databaseScope == .private))
                    }
                }
            }
            homes = found
            if !found.contains(where: { $0.id == current }) { current = nil }
        }
    }
    func prepareShare() async {
        await run {
            let container = CKContainer.default(), db = container.privateCloudDatabase
            let zone = CKRecordZone(zoneName: "TrinityFamily")
            _ = try await db.save(zone)
            let id = rootID(zone.zoneID)
            let root: CKRecord
            do { root = try await db.record(for: id) }
            catch let error as CKError where error.code == .unknownItem {
                root = CKRecord(recordType: "TrinityFamilyPlan", recordID: id)
                root["completed"] = "" as CKRecordValue
            }
            let share: CKShare
            if let ref = root.share, let existing = try await db.record(for: ref.recordID) as? CKShare {
                share = existing
            } else {
                let fresh = CKShare(rootRecord: root)
                fresh[CKShare.SystemFieldKey.title] = "Trinity · 30 days together" as CKRecordValue
                fresh.publicPermission = .none
                let result = try await db.modifyRecords(saving: [root,fresh], deleting: [])
                guard let saved = try result.saveResults[fresh.recordID]?.get() as? CKShare else { throw CocoaError(.fileWriteUnknown) }
                share = saved
            }
            homes.removeAll { $0.id == id }
            homes.insert(Group(db: db, root: root, mine: true), at: 0)
            current = id
            shareSheet = SharedHome(share: share, container: container)
        }
    }
    func toggle(_ n: Int) async {
        guard let group = selected else {
            if !localDays.insert(n).inserted { localDays.remove(n) }
            UserDefaults.standard.set(Array(localDays), forKey: "familyLocalDays")
            return
        }
        let wanted = !days.contains(n)
        await run {
            let record = try await group.db.record(for: group.id)
            var updated = Self.parse(record)
            if wanted { updated.insert(n) } else { updated.remove(n) }
            record["completed"] = updated.sorted().map(String.init).joined(separator: ",") as CKRecordValue
            let result = try await group.db.modifyRecords(saving: [record], deleting: [])
            guard let saved = try result.saveResults[group.id]?.get() else { throw CocoaError(.fileWriteUnknown) }
            if let index = homes.firstIndex(where: { $0.id == group.id }) {
                homes[index] = Group(db: group.db, root: saved, mine: group.mine)
            }
        }
    }
}

struct FamilyCenter: View {
    @StateObject private var family = Household()
    @State private var showPermission = false
    @AppStorage("familyInvitation") private var invitation = ""
    private let library = MinistryLibrary.shared
    var body: some View {
        List {
            Section("Read together") {
                Text("Read with a trusted adult. No child’s name or contact details are needed.")
                ProgressView(value: Double(family.days.count), total: 30) { Text("\(family.days.count) of 30 days together") }
                NavigationLink("Read-aloud stories & activities") {
                    List {
                        ForEach(library.homeStories.indices, id: \.self) { index in
                            let row = library.homeStories[index]
                            NavigationLink(row[0]) {
                                List {
                                    Section(row[1]) { Text(row[2]).font(.title3) }
                                    ChapterLink(reference: row[1])
                                    Section("Talk together") { Text(row[3]) }
                                    Section("Do together") { Text(row[4]) }
                                }.navigationTitle(row[0])
                            }
                        }
                    }.navigationTitle("Family stories")
                }
                ChurchLink("Print activities", "printer", "family/play")
            }
            Section("Family accounts") {
                if !invitation.isEmpty { Text(invitation) }
                if CloudAccess.available {
                    Picker("Plan", selection: $family.current) {
                        Text("This device").tag(nil as CKRecord.ID?)
                        ForEach(Array(family.homes.enumerated()), id: \.element.id) { i, group in
                            Text(group.mine ? "My shared family" : "Invited family \(i+1)").tag(Optional(group.id))
                        }
                    }
                    Button("Invite or manage adults") { showPermission = true }.disabled(family.busy)
                    Button("Refresh shared plans") { Task { await family.refresh() } }
                } else {
                    Text("Checkmarks stay on this device. Sharing with other adult iCloud accounts needs iCloud and a provisioned app.").font(.subheadline)
                }
                if family.busy { ProgressView() }
                if !family.status.isEmpty { Text(family.status) }
            }
            Section("30-day devotional") {
                ForEach(library.homeCourse.indices, id: \.self) { i in
                    let row = library.homeCourse[i]
                    NavigationLink {
                        FamilyReading(family: family, row: row, day: i)
                    } label: {
                        Label("\(i+1). " + row[0], systemImage: family.days.contains(i) ? "checkmark.circle.fill" : "circle")
                    }
                }
            }
        }
        .navigationTitle("Family center")
        .task { await family.refresh() }
        .refreshable { await family.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .init("familyInviteChanged"))) { _ in Task { await family.refresh() } }
        .sheet(item: $family.shareSheet, onDismiss: { Task { await family.refresh() } }) { home in
            FamilySharingSheet(home: home)
        }
        .alert("Share a family plan?", isPresented: $showPermission) {
            Button("Continue") { Task { await family.prepareShare() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("For adults only. Invited iCloud participants can see who shares this plan and update its 30 checkmarks. Your personal plan and journal stay separate.")
        }
    }
}

struct FamilyReading: View {
    @ObservedObject var family: Household
    let row: [String]
    let day: Int
    var body: some View {
        List {
            Section("Read together · " + row[1]) { Text(row[3]).font(.system(.title2, design: .serif)) }
            ChapterLink(reference: row[1])
            Section("For discussion") { Text(row[2]) }
            Section("Pray and respond") { Text("Thank God for what you noticed. Choose one small action to try before tomorrow.") }
            Section(family.selected == nil ? "On this device" : "Shared with your family") {
                Button(family.days.contains(day) ? "Mark incomplete" : "Complete day") { Task { await family.toggle(day) } }
                    .disabled(family.busy)
                if !family.status.isEmpty { Text(family.status) }
            }
        }.navigationTitle(row[0])
    }
}
