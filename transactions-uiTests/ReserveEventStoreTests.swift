import Foundation
import Testing
@testable import transactions_ui

@Suite("ReserveEventStore")
struct ReserveEventStoreTests {

    private func event(reserve: UUID = UUID(),
                       type: ReserveEventType = .allocation, amount: Double = 100) -> ReserveEvent {
        ReserveEvent(date: Date(timeIntervalSince1970: 1_700_000_000),
                     reserveID: reserve, type: type, amount: amount)
    }

    /// Pre-pool event JSON: every event carries an `accountID` key.
    private func legacyEventsJSON(count: Int) -> String {
        let rows = (0..<count).map { _ in
            """
            {"accountID":"\(UUID().uuidString)","amount":50,"date":"2025-01-01T00:00:00Z",\
            "id":"\(UUID().uuidString)","reserveID":"\(UUID().uuidString)","type":"allocation"}
            """
        }
        return "[" + rows.joined(separator: ",") + "]"
    }

    @Test func appendPersistsAcrossInstances() throws {
        let dir = TempDataDirectory()
        let url = dir.file("reserveEvents.json")
        let store = ReserveEventStore(fileURL: url)
        try store.load()
        let e = event()
        try store.append(e)
        #expect(store.events.count == 1)

        let reloaded = ReserveEventStore(fileURL: url)
        try reloaded.load()
        #expect(reloaded.events == [e])
    }

    @Test func removeAllByReserveCascades() throws {
        let dir = TempDataDirectory()
        let store = ReserveEventStore(fileURL: dir.file("reserveEvents.json"))
        try store.load()
        let keep = UUID(); let drop = UUID()
        try store.append(event(reserve: drop))
        try store.append(event(reserve: drop))
        try store.append(event(reserve: keep))
        try store.removeAll(reserveID: drop)
        #expect(store.events.count == 1)
        #expect(store.events[0].reserveID == keep)
    }

    @Test func removeByEventIDRemovesOnlyThatEvent() throws {
        let dir = TempDataDirectory()
        let store = ReserveEventStore(fileURL: dir.file("reserveEvents.json"))
        try store.load()
        let keep = event(amount: 10)
        let drop = event(amount: 20)
        try store.append(keep)
        try store.append(drop)
        try store.remove(eventID: drop.id)
        #expect(store.events == [keep])
    }

    @Test func removeByEventIDPersistsAcrossInstances() throws {
        let dir = TempDataDirectory()
        let url = dir.file("reserveEvents.json")
        let store = ReserveEventStore(fileURL: url)
        try store.load()
        let keep = event(amount: 10)
        let drop = event(amount: 20)
        try store.append(keep)
        try store.append(drop)
        try store.remove(eventID: drop.id)

        let reloaded = ReserveEventStore(fileURL: url)
        try reloaded.load()
        #expect(reloaded.events == [keep])
    }

    @Test func legacyFileStripsAccountIDOnFirstAppend() throws {
        let dir = TempDataDirectory()
        let url = dir.file("reserveEvents.json")
        try Data(legacyEventsJSON(count: 2).utf8).write(to: url)

        let store = ReserveEventStore(fileURL: url)
        try store.load()
        #expect(store.events.count == 2)
        try store.append(event())

        let raw = try String(contentsOf: url, encoding: .utf8)
        #expect(!raw.contains("accountID"))
        let reloaded = ReserveEventStore(fileURL: url)
        try reloaded.load()
        #expect(reloaded.events.count == 3)
    }

    @Test func loadIgnoresLegacyReservationsFile() throws {
        let dir = TempDataDirectory()
        let legacy = """
        [{"accountID":"\(UUID().uuidString)","amount":250,"id":"\(UUID().uuidString)",\
        "reserveID":"\(UUID().uuidString)","updatedAt":"2020-09-13T12:26:40Z"}]
        """
        try Data(legacy.utf8).write(to: dir.file("reservations.json"))

        let store = ReserveEventStore(fileURL: dir.file("reserveEvents.json"))
        try store.load()
        #expect(store.events.isEmpty)
    }

    @Test func setLinkReplacesOnlyTheHash() throws {
        let dir = TempDataDirectory()
        let url = dir.file("reserveEvents.json")
        let store = ReserveEventStore(fileURL: url)
        try store.load()
        let original = event()
        try store.append(original)

        try store.setLink(eventID: original.id, hash: "h1")
        let reloaded = ReserveEventStore(fileURL: url)
        try reloaded.load()
        var expected = original
        expected.transactionContentHash = "h1"
        #expect(reloaded.events == [expected])

        try store.setLink(eventID: original.id, hash: nil)
        let cleared = ReserveEventStore(fileURL: url)
        try cleared.load()
        #expect(cleared.events == [original])
    }

    @Test func setLinkUnknownIDIsNoOp() throws {
        let dir = TempDataDirectory()
        let store = ReserveEventStore(fileURL: dir.file("reserveEvents.json"))
        try store.load()
        let e = event()
        try store.append(e)
        try store.setLink(eventID: UUID(), hash: "x")
        #expect(store.events == [e])
    }
}
