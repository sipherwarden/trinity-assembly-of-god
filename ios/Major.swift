import SwiftUI

struct TrinityBackdrop: View {
    let photo: String
    var body: some View {
        GeometryReader { size in
            ZStack {
                Color(red: 0.14, green: 0.22, blue: 0.17)
                AsyncImage(url: Trinity.site.appendingPathComponent("assets/photo-" + photo + ".webp")) { result in
                    if let image = result.image {
                        image.resizable().scaledToFill()
                            .frame(width: size.size.width, height: size.size.height).clipped()
                    }
                }
                LinearGradient(colors: [.black.opacity(0.55), Color(red: 0.07, green: 0.15, blue: 0.1).opacity(0.86)], startPoint: .topTrailing, endPoint: .bottomLeading)
            }.frame(width: size.size.width, height: size.size.height).clipped()
        }.accessibilityHidden(true)
    }
}

struct ReadingActivity: View {
    @EnvironmentObject private var progress: ReadingProgress
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @AppStorage("studyGoal") private var goal = 3
    let now: Date
    private var completed: [StudyLesson] {
        MinistryLibrary.shared.studies.flatMap(\.lessons).filter { progress.completed($0) }.sorted {
            (progress.records[$0.id] ?? 0) > (progress.records[$1.id] ?? 0)
        }
    }
    var body: some View {
        let days = ReadingWeek.counts(progress.records, now: now)
        let total = days.filter { $0 > 0 }.count
        let peak = max(1, days.max() ?? 1)
        Section {
            VStack(alignment: .leading, spacing: 14) {
                Text("LAST 7 DAYS · EASTERN").font(.caption.bold()).tracking(1)
                Text("\(total) of \(goal) study days").font(.title2.bold())
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(0..<7, id: \.self) { n in
                        let date = ChurchDates.calendar.date(byAdding: .day, value: n-6, to: now)!
                        VStack(spacing: 5) {
                            Text(String(days[n])).font(.caption.bold())
                            Capsule().fill(days[n] > 0 ? Color(red: 1, green: 0.87, blue: 0.66) : Color.white.opacity(0.4))
                                .frame(maxWidth: 24).frame(height: 6 + 56 * CGFloat(days[n]) / CGFloat(peak))
                            Text(ReadingWeek.label(date, pattern: "EEE")).font(.caption2)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(ReadingWeek.label(date, pattern: "EEEE, MMM d") + " · \(days[n]) lessons")
                    }
                }
                if total >= goal { Label("Goal reached", systemImage: "checkmark.seal.fill") }
            }.foregroundStyle(.white).padding(.vertical, 12)
                .listRowBackground(TrinityBackdrop(photo: "view"))
            Stepper("Goal · \(goal) days", value: $goal, in: 1...7)
            Text("Complete a lesson to count a day. The chart uses the latest completion date for each checked lesson.").font(.footnote)
        }.animation(reducedMotion ? nil : .easeInOut, value: goal)
        Section("Achievements") {
            ForEach([1,10,50,100,200], id: \.self) { count in
                Label(count == 1 ? "First lesson" : "\(count) lessons", systemImage: progress.count >= count ? "checkmark.seal.fill" : "circle")
                    .accessibilityValue(progress.count >= count ? "Earned" : "In progress")
            }
        }
        Section("Reading history") {
            if completed.isEmpty { Text("Your completed lessons will appear here.") }
            ForEach(completed.prefix(4)) { lesson in historyLink(lesson) }
            if completed.count > 4 {
                NavigationLink("All completed lessons") {
                    List(completed) { lesson in historyLink(lesson) }.navigationTitle("History")
                }
            }
        }
    }
    private func historyLink(_ lesson: StudyLesson) -> some View {
        NavigationLink {
            LessonView(lesson: lesson)
        } label: {
            VStack(alignment: .leading) {
                Text(lesson.name)
                Text(ReadingWeek.label(Date(timeIntervalSince1970: progress.records[lesson.id] ?? 0), pattern: "MMM d, yyyy") + " · " + lesson.reference)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct TrinityInbox: View {
    @EnvironmentObject private var church: SundayModel
    @EnvironmentObject private var progress: ReadingProgress
    @AppStorage("readNotices") private var stored = Data()
    @AppStorage("inboxStudy") private var study = true
    @AppStorage("inboxSunday") private var sunday = true
    @AppStorage("inboxNews") private var news = true
    @State private var unreadOnly = false
    private var readIDs: Set<String> {
        Set((try? JSONDecoder().decode([String].self, from: stored)) ?? [])
    }
    private func mark(_ ids: [String], read: Bool) {
        let old = (try? JSONDecoder().decode([String].self, from: stored)) ?? []
        stored = (try? JSONEncoder().encode(Array(((read ? ids : []) + old.filter { !ids.contains($0) }).prefix(350)))) ?? Data()
    }
    private func messages(_ date: Date) -> [ChurchPost] {
        let feed = church.feed
        let today = ChurchDates.key(date)
        var rows = feed.entries.filter { $0.kind == "alert" || (news && ["article","news","bulletin"].contains($0.kind)) }
        if !feed.notice.isEmpty {
            rows.insert(ChurchPost(id: "notice-"+feed.notice, kind: "alert", title: "From Trinity", day: today, body: feed.notice), at: 0)
        }
        if feed.canceled.contains(today) {
            rows.insert(ChurchPost(id: "cancel-"+today, kind: "alert", title: "Service canceled", day: today, body: "Today’s regular service is canceled."), at: 0)
        }
        if sunday {
            let next = ChurchDates.next(feed.canceled, from: date)
            let day = ChurchDates.key(next)
            rows.append(ChurchPost(id: "worship-"+day, kind: "service", title: "Worship at Trinity", day: day, body: ChurchDates.label(next) + " · 10:30 AM Eastern"))
        }
        if study && progress.count < 200 {
            let prompt = progress.continuation?.name ?? "Choose a study plan"
            rows.append(ChurchPost(id: "study-"+today, kind: "study", title: "Today’s study", day: today, body: prompt))
        }
        return rows
    }
    var body: some View {
        TimelineView(.everyMinute) { clock in
            let all = messages(clock.date)
            let selected = all.filter { !unreadOnly || !readIDs.contains($0.id) }
            List {
                Section {
                    Toggle("Unread only", isOn: $unreadOnly)
                    Button("Mark all as read") { mark(all.map(\.id), read: true) }
                        .disabled(all.allSatisfy { readIDs.contains($0.id) })
                    if church.feed.incomplete { Text("Live updates unavailable. Check with Trinity for schedule changes.").font(.footnote) }
                }
                Section("Updates") {
                    if selected.isEmpty { Text("You’re caught up.") }
                    ForEach(selected) { message in
                        VStack(alignment: .leading, spacing: 8) {
                            Label(message.title, systemImage: readIDs.contains(message.id) ? "envelope.open" : "envelope.badge.fill").font(.headline)
                            Text(message.body)
                            Text(message.day).font(.caption).foregroundStyle(.secondary)
                            Button(readIDs.contains(message.id) ? "Mark unread" : "Mark read") {
                                mark([message.id], read: !readIDs.contains(message.id))
                            }.buttonStyle(.borderless)
                        }.padding(.vertical, 6)
                    }
                }
                Section("Open") {
                    NavigationLink("Sunday bulletin") { SundayBulletin(now: clock.date) }
                    NavigationLink("Bible study") { StudyLibraryView() }
                }
                Section("In this inbox") {
                    Toggle("Church news", isOn: $news)
                    Toggle("Service reminders", isOn: $sunday)
                    Toggle("Study reminders", isOn: $study)
                    Text("Urgent alerts always appear. These choices only affect this inbox.").font(.footnote)
                    NavigationLink("Phone notification settings") { AlertPreferences() }
                }
            }
        }.navigationTitle("Inbox").task { await church.refresh() }.refreshable { await church.refresh() }
    }
}

struct SpanishHome: View {
    private let readings: [[String]] = [["Paz en la tormenta","Marcos 4:35–41","Los discípulos despiertan a Jesús cuando el agua entra en la barca. En medio del miedo, pueden acudir a él.","¿Qué preocupación quieres llevar hoy a Jesús?","Señor, ayúdame a confiar en ti cuando tengo miedo."],["Un lugar en la mesa","Lucas 19:1–10","Jesús se detiene bajo el árbol y llama a Zaqueo por su nombre. La visita cambia la manera en que Zaqueo trata a sus vecinos.","¿A quién podrías invitar a compartir una comida?","Jesús, enséñame a recibir a los demás con alegría."],["Tiempo para escuchar","Lucas 10:38–42","Marta está ocupada con los preparativos. María se sienta a escuchar a Jesús. En un día lleno de tareas, también podemos hacer una pausa.","¿Qué puedes dejar para después mientras oras?","Señor, dame un corazón atento a tu palabra."],["Una mano cercana","Lucas 10:25–37","El samaritano ve al herido, se acerca y cuida de él. Su compasión se convierte en ayuda concreta.","¿Qué necesidad de tu comunidad puedes atender esta semana?","Dios, abre mis ojos para reconocer a mi prójimo."],["Orar con sencillez","Mateo 6:5–13","Jesús enseña a pedir el pan de cada día y a buscar el perdón. Podemos hablar con Dios de nuestras necesidades cotidianas.","¿Qué necesitas pedirle a Dios hoy?","Padre, gracias por escucharme. Enséñame a perdonar."],["Compartir lo que tenemos","Juan 6:1–13","Entre la multitud hay un muchacho con cinco panes y dos peces. Jesús da gracias y comparte el alimento hasta que todos quedan satisfechos.","¿Qué pequeño recurso tienes para compartir?","Señor, recibe lo que tengo y úsalo para el bien de otros."],["Recordar la esperanza","Lucas 24:13–35","Dos discípulos caminan hacia Emaús con tristeza. Jesús camina con ellos y les ayuda a entender las Escrituras.","¿Con quién podrías conversar sobre lo que has leído?","Jesús, acompáñame en el camino y renueva mi esperanza."]]
    @State private var chosen = 0
    var body: some View {
        let entry = readings[chosen]
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Trinity Assembly of God").font(.title2.bold())
                    Text("Somos una iglesia de las Asambleas de Dios en Johnson City. Nos reunimos los domingos de 10:30 a. m. a 12:30 p. m., hora del Este.")
                    Text("617 University Parkway · Johnson City, TN 37604").bold()
                }.foregroundStyle(.white).padding(.vertical, 14).listRowBackground(TrinityBackdrop(photo: "worship3"))
                Link("Cómo llegar", destination: URL(string: "https://maps.apple.com/?daddr=617+University+Parkway+Johnson+City+TN")!)
                Link("Llamar a la iglesia", destination: URL(string: "tel:+14239264061")!)
            }
            Section("Una semana de reflexión") {
                Picker("Día", selection: $chosen) {
                    ForEach(readings.indices, id: \.self) { i in Text("Día \(i+1)").tag(i) }
                }
                Text(entry[0]).font(.title2.bold())
                Text(entry[1]).bold()
                Text(entry[2])
                Text(entry[3]).bold()
                Text(entry[4]).italic()
                Button(chosen == 6 ? "Volver al primer día" : "Día siguiente") { chosen = (chosen + 1) % 7 }
            }
            Section("Información") {
                ChurchLink("Planifica tu visita", "car", "es/visita")
                ChurchLink("Nuestras creencias", "book", "es/fe")
                ChurchLink("Noticias y recordatorios", "bell", "es/noticias")
            }
        }
        .navigationTitle("Español")
        .environment(\.locale, Locale(identifier: "es"))
    }
}
