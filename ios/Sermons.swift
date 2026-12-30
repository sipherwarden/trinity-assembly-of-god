import SwiftUI
import AVKit
import AVFoundation

@MainActor
final class SermonAudio: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var selected: ChurchPost?
    @Published var player: AVPlayer?
    @Published var paused = false
    @Published var status = ""
    @Published var rate: Float = 1
    let speech = AVSpeechSynthesizer()
    private var watching: NSKeyValueObservation?
    private var end: NSObjectProtocol?
    private var queue: [ChurchPost] = []
    var hasNext: Bool { !queue.isEmpty }
    override init() {
        super.init()
        speech.delegate = self
    }
    func play(_ post: ChurchPost, remaining: [ChurchPost] = []) {
        stop()
        queue = remaining
        selected = post
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        if post.kind == "reading" {
            let phrase = AVSpeechUtterance(string: [post.title, post.day, post.body].joined(separator: ". "))
            phrase.voice = AVSpeechSynthesisVoice(language: "en-US")
            phrase.rate = AVSpeechUtteranceDefaultSpeechRate * rate
            speech.speak(phrase)
            return
        }
        guard let url = post.playable else { status = "Open this recording on its host."; return }
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        player = p
        let resume = UserDefaults.standard.double(forKey: "position." + post.id)
        if resume > 5 { p.seek(to: CMTime(seconds: resume, preferredTimescale: 600)) }
        watching = item.observe(\.status, options: [.new]) { [weak self] media, _ in
            if media.status == .failed {
                Task { @MainActor in self?.status = "Playback failed. Try the original link." }
            }
        }
        end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard self?.selected?.id == post.id else { return }
                self?.next()
                UserDefaults.standard.removeObject(forKey: "position." + post.id)
            }
        }
        p.playImmediately(atRate: rate)
    }
    func stop() {
        if let end { NotificationCenter.default.removeObserver(end); self.end = nil }
        watching = nil
        if let player, let id = selected?.id {
            player.pause()
            let time = player.currentTime().seconds
            if time.isFinite { UserDefaults.standard.set(time, forKey: "position." + id) }
        }
        speech.stopSpeaking(at: .immediate)
        player = nil
        selected = nil
        queue = []
        paused = false
        status = ""
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func pauseOrResume() {
        if paused { speech.continueSpeaking() } else { speech.pauseSpeaking(at: .word) }
        paused.toggle()
    }
    func next() {
        if let first = queue.first { play(first, remaining: Array(queue.dropFirst())) }
        else { stop() }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in if self.selected?.kind == "reading" && !self.speech.isSpeaking { self.next() } }
    }
}

struct SermonPlayer: View {
    @EnvironmentObject private var church: SundayModel
    @StateObject private var audio = SermonAudio()
    @AppStorage("savedSermonIDs") private var saved = Data()
    @State private var filter = 0
    @State private var query = ""
    private var ids: [String] { (try? JSONDecoder().decode([String].self, from: saved)) ?? [] }
    private var tracks: [ChurchPost] {
        let readings = MinistryLibrary.shared.guides.enumerated().map { i, row in
            ChurchPost(id: "guide-\(i)", kind: "reading", title: row[0], day: row[1], body: row[2])
        }
        return church.feed.entries.filter { $0.kind == "sermon" || ($0.kind == "series" && $0.link != nil) } + readings
    }
    private func saveOrder(_ array: [String]) { saved = (try? JSONEncoder().encode(array)) ?? Data() }
    var body: some View {
        let all = tracks
        let playlist = ids.compactMap { id in all.first { $0.id == id } }
        let shown = (filter == 1 ? playlist : all).filter { query.isEmpty || ($0.title + " " + $0.day).localizedCaseInsensitiveContains(query) }
        let playable = playlist.filter { $0.kind == "reading" || $0.playable != nil }
        List {
            if let track = audio.selected {
                Section("Now playing") {
                    Text(track.title).bold()
                    if let player = audio.player {
                        VideoPlayer(player: player).frame(height: 188)
                    } else if track.kind == "reading" {
                        Text(track.body)
                        Button(audio.paused ? "Resume" : "Pause") { audio.pauseOrResume() }
                    }
                    if !audio.status.isEmpty { Text(audio.status) }
                    if audio.hasNext { Button("Next in playlist") { audio.next() } }
                    Button("Stop") { audio.stop() }
                }
            }
            Section {
                Picker("Library", selection: $filter) {
                    Text("All").tag(0); Text("Playlist").tag(1)
                }.pickerStyle(.segmented)
                if !all.contains(where: { $0.kind != "reading" }) {
                    Text(church.feed.incomplete ? "Waiting for church recordings. Reading guides are available offline." : "No recordings published yet. Listen to a written guide using your device voice.").font(.subheadline)
                }
                if let first = playable.first {
                    Button("Play saved audio in order") { audio.play(first, remaining: Array(playable.dropFirst())) }
                }
                if filter == 1 && playlist.isEmpty { Text("Use the bookmark beside a recording or guide to add it here.") }
            }
            ForEach(shown) { track in
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(track.title).font(.headline)
                        Spacer()
                        Button {
                            var values = ids
                            if values.contains(track.id) { values.removeAll { $0 == track.id } } else { values.append(track.id) }
                            saveOrder(values)
                        } label: {
                            Image(systemName: ids.contains(track.id) ? "bookmark.fill" : "bookmark")
                        }.accessibilityLabel(ids.contains(track.id) ? "Remove from playlist" : "Save to playlist")
                    }
                    Text((track.kind == "reading" ? "Device reading · " : "Published · ") + track.day).font(.caption)
                    if track.kind == "reading" || track.playable != nil {
                        Button("Play", systemImage: "play.fill") { audio.play(track) }
                    }
                    if let url = track.link { Link("Open original", destination: url) }
                    if filter == 1, let index = ids.firstIndex(of: track.id), index > 0 {
                        Button("Move up") { var order = ids; order.swapAt(index,index-1); saveOrder(order) }
                    }
                }.buttonStyle(.borderless).padding(.vertical, 6)
            }
        }
        .navigationTitle("Sermons")
        .searchable(text: $query, prompt: "Title or passage")
        .task { await church.refresh() }
        .refreshable { await church.refresh() }
        .onDisappear { audio.stop() }
    }
}
