import SwiftUI
import LocalAuthentication

struct PrayerEntry: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var text = ""
    var reference = ""
    var gratitude = ""
    var answered = false
}

@MainActor
final class JournalStore: ObservableObject {
    @Published private(set) var entries: [PrayerEntry] = []
    @Published private(set) var open = false
    @Published var draft: PrayerEntry?
    @Published var pendingDelete: UUID?
    @Published var message = ""
    @Published var authenticating = false
    private var context: LAContext?
    private func file() throws -> URL {
        let fm = FileManager.default
        var dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        dir.appendPathComponent("LocalJournal", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        var settings = URLResourceValues()
        settings.isExcludedFromBackup = true
        try dir.setResourceValues(settings)
        return dir.appendingPathComponent("entries.json")
    }
    func unlock() async {
        guard !authenticating else { return }
        message = ""
        let attempt = LAContext()
        attempt.localizedCancelTitle = "Keep locked"
        guard attempt.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            message = "Set up Face ID, Touch ID or a device passcode to use this journal."
            return
        }
        context = attempt
        authenticating = true
        defer { if context === attempt { authenticating = false; context = nil } }
        do {
            let success = try await attempt.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open your personal prayer journal.")
            guard success, context === attempt else { return }
            let path = try file()
            entries = FileManager.default.fileExists(atPath: path.path) ? try JSONDecoder().decode([PrayerEntry].self, from: Data(contentsOf: path)) : []
            open = true
        } catch {
            if context === attempt { message = error is LAError ? "Your journal is still locked." : "Couldn’t open your saved entries. No changes were made." }
        }
    }
    func lock() {
        context?.invalidate()
        context = nil
        authenticating = false
        entries = []
        open = false
        draft = nil
        pendingDelete = nil
        message = ""
    }
    func save(_ entry: PrayerEntry) {
        guard open else { return }
        var next = entries.filter { $0.id != entry.id }
        next.insert(entry, at: 0)
        if store(next) { draft = nil }
    }
    func remove() {
        guard let id = pendingDelete, open else { return }
        _ = store(entries.filter { $0.id != id })
        pendingDelete = nil
    }
    private func store(_ next: [PrayerEntry]) -> Bool {
        do {
            let data = try JSONEncoder().encode(next)
            try data.write(to: file(), options: [.atomic, .completeFileProtection])
            entries = next
            message = ""
            return true
        } catch {
            message = "Your changes weren’t saved. Check available storage and retry."
            return false
        }
    }
}

struct PrayerJournal: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var journal = JournalStore()
    var body: some View {
        List {
            if !journal.open {
                Section {
                    Label("Only on this device", systemImage: "lock.shield").font(.title2.bold())
                    Text("Use Face ID, Touch ID or the device passcode to open your journal. Anyone who can unlock this phone may be able to read it.")
                    Text("Entries are kept out of backups and family sharing. Deleting the app removes them. Nothing here is submitted to church staff.").font(.subheadline)
                    Button("Unlock journal", systemImage: "lock.open") { Task { await journal.unlock() } }
                        .disabled(journal.authenticating)
                }
            } else {
                Section {
                    Button("New entry", systemImage: "square.and.pencil") { journal.draft = PrayerEntry() }
                    Button("Lock now", systemImage: "lock") { journal.lock() }
                }
                Section("Saved entries") {
                    if journal.entries.isEmpty { Text("Begin with a prayer or a moment of gratitude.") }
                    ForEach(journal.entries) { entry in
                        Button {
                            journal.draft = entry
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(entry.date, style: .date).bold()
                                if entry.answered { Label("Answered", systemImage: "checkmark.circle") }
                                Text(entry.text.isEmpty ? entry.gratitude : entry.text).lineLimit(2).foregroundStyle(.primary)
                            }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { journal.pendingDelete = entry.id }
                        }
                    }
                }
            }
            if !journal.message.isEmpty { Text(journal.message) }
        }
        .privacySensitive()
        .navigationTitle("Prayer journal")
        .alert("Delete this entry permanently?", isPresented: Binding(get: { journal.pendingDelete != nil }, set: { if !$0 { journal.pendingDelete = nil } })) {
            Button("Delete", role: .destructive) { journal.remove() }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $journal.draft) { draft in JournalEditor(journal: journal, entry: draft) }
        .overlay { if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() } }
        .onChange(of: phase) { _, newValue in if newValue == .background { journal.lock() } }
        .onDisappear { journal.lock() }
    }
}

struct JournalEditor: View {
    @Environment(\.scenePhase) private var phase
    @ObservedObject var journal: JournalStore
    @State var entry: PrayerEntry
    var body: some View {
        NavigationStack {
            Form {
                Section("Prayer") {
                    TextEditor(text: $entry.text).frame(minHeight: 132)
                    TextField("Scripture or theme", text: $entry.reference)
                    Toggle("Answered", isOn: $entry.answered)
                }
                Section("Gratitude") {
                    TextField("Today I’m grateful for…", text: $entry.gratitude, axis: .vertical)
                }
                Text("Save before leaving. Your journal locks when the app moves to the background.")
                if !journal.message.isEmpty { Text(journal.message) }
            }
            .privacySensitive()
            .autocorrectionDisabled()
            .navigationTitle("Journal entry")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { journal.draft = nil } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { journal.save(entry) }
                        .disabled((entry.text+entry.gratitude).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .interactiveDismissDisabled()
        .overlay { if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() } }
    }
}
