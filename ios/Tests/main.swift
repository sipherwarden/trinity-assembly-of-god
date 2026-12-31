import Foundation

func decode<T: Decodable>(_ type: T.Type, _ path: String) throws -> T {
    try JSONDecoder().decode(type, from: Data(contentsOf: URL(fileURLWithPath: path)))
}

let books = try decode([ScriptureBook].self, "public/connect/kjv.json")
let library = try decode(MinistryLibrary.self, "ios/Library.json")
let daily = try decode([[String]].self, "public/daily.json")
let lessons = library.studies.flatMap(\.lessons)
precondition(books.count == 66 && daily.count == 190 && library.studies.count == 21)
precondition(lessons.count == 200 && Set(lessons.map(\.id)).count == 200)
precondition(library.questions.count == 600 && library.homeCourse.count == 30)
var references = lessons.map(\.reference)
references += daily.map { $0[0] }
references += library.questions.map(\.reference)
references += library.journeys.flatMap(\.stops).map(\.reference)
references += (library.homeCourse + library.homeStories).map { $0[1] }
precondition(references.count == 1045)
for ref in references {
    precondition(Passage(ref, in: books) != nil, "Unresolved reference " + ref)
}
for ref in ["", "Acts 0:0", "John 123:1", "Psalm 23:99", "1 John", "1:20", "Unknown 1:1"] {
    precondition(Passage(ref, in: books) == nil)
}
for row in library.homeCourse {
    let passage = Passage(row[1], in: books)!
    precondition(passage.lines[passage.verse-1] == row[3])
}
print("Verified chapter lookup for all 1045 Scripture references")

func utc(_ time: String) -> Date {
    ISO8601DateFormatter().date(from: time)!
}
let spring = utc("2026-03-08T14:30:00Z")
let fall = utc("2026-11-01T15:30:00Z")
precondition(ChurchDates.next([], from: utc("2026-03-07T21:00:00Z")) == spring)
precondition(ChurchDates.next([], from: spring.addingTimeInterval(7199)) == spring)
precondition(ChurchDates.next([], from: spring.addingTimeInterval(7200)) == utc("2026-03-15T14:30:00Z"))
precondition(ChurchDates.next(["2026-03-08"], from: spring) == utc("2026-03-15T14:30:00Z"))
precondition(ChurchDates.next([], from: utc("2026-11-01T05:30:00Z")) == fall)
precondition(ChurchDates.key(utc("2026-11-02T02:00:00Z")) == "2026-11-01")
print("Verified Johnson City daylight saving, service end and cancellation rules")

func json(_ value: String) -> Data { Data(value.utf8) }
let posts = json(#"[{"id":"1","kind":"event","title":"Event","body":"","day":"2026-04-02"}]"#)
let community = json(#"{"items":[{"id":"2","kind":"sermon","title":"Recording","body":"","day":"2026-04-01","url":"https://example.org/audio.MP3?id=1"}]}"#)
let services = json(#"[{"id":"3","kind":"setlist","title":"Music","body":"","day":"2026-04-03","label":""}]"#)
let changes = json(#"window.trinityUpdates={"cancel":["2026-04-05"],"messages":[],"notice":"Check the schedule"};"#)
let feed = ChurchFeed.decode(publicData: posts, communityData: community, serviceData: services, changesData: changes)
precondition(!feed.incomplete && feed.canceled == ["2026-04-05"])
precondition(feed.entries.map(\.id) == ["3","1","2"])
var track = feed.entries.last!
precondition(track.playable != nil)
track.url = "https://example.org/watch"
precondition(track.playable == nil && track.link != nil)
track.url = "http://example.org/track.mp3"
precondition(track.link == nil)
let partial = ChurchFeed.decode(publicData: nil, communityData: community, serviceData: json("bad"), changesData: nil)
precondition(partial.incomplete && partial.entries.count == 1)
print("Verified feed parsing, partial outages and recording links")

let weekly = ReadingWeek.counts(["a": spring.timeIntervalSince1970, "b": spring.timeIntervalSince1970+60, "c": -spring.timeIntervalSince1970, "d": utc("2026-03-08T03:10:00Z").timeIntervalSince1970, "e": utc("2026-02-05T13:00:00Z").timeIntervalSince1970], now: spring)
precondition(weekly == [0,0,0,0,0,1,2])
print("Verified seven-day study activity in Eastern time")
