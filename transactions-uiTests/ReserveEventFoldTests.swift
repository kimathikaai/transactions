import Foundation
import Testing
@testable import transactions_ui

@Suite("ReserveEventFold")
struct ReserveEventFoldTests {

    @Test func reserveEventRoundTripsThroughCodec() throws {
        let event = ReserveEvent(
            id: UUID(),
            date: Date(timeIntervalSince1970: 1_700_000_000),
            reserveID: UUID(), type: .release, amount: 42.5, note: "partial withdraw"
        )
        let data = try AtomicJSONFile.encoder().encode(event)
        let decoded = try AtomicJSONFile.decoder().decode(ReserveEvent.self, from: data)
        #expect(decoded == event)
    }

    @Test func reserveEventEncodesNilNoteAsAbsent() throws {
        let event = ReserveEvent(reserveID: UUID(), type: .allocation, amount: 10, note: nil)
        let data = try AtomicJSONFile.encoder().encode(event)
        let json = String(decoding: data, as: UTF8.self)
        #expect(!json.contains("note"))
    }

    @Test func foldSumsAllocationsMinusReleasesPerReserve() {
        let reserve = UUID()
        let events = [
            ReserveEvent(reserveID: reserve, type: .allocation, amount: 50),
            ReserveEvent(reserveID: reserve, type: .allocation, amount: 30),
            ReserveEvent(reserveID: reserve, type: .release, amount: 20),
        ]
        #expect(foldEvents(events) == [reserve: 60])
    }

    @Test func foldDropsNearZeroReserves() {
        let reserve = UUID()
        let events = [
            ReserveEvent(reserveID: reserve, type: .allocation, amount: 25),
            ReserveEvent(reserveID: reserve, type: .release, amount: 25),
        ]
        #expect(foldEvents(events).isEmpty)
    }

    @Test func foldSeparatesDistinctReserves() {
        let reserveA = UUID(); let reserveB = UUID()
        let events = [
            ReserveEvent(reserveID: reserveA, type: .allocation, amount: 10),
            ReserveEvent(reserveID: reserveB, type: .allocation, amount: 40),
        ]
        #expect(foldEvents(events) == [reserveA: 10, reserveB: 40])
    }

    @Test func legacyAccountIDKeyIsIgnoredOnDecode() throws {
        let json = """
        [{"accountID":"\(UUID().uuidString)","amount":50,"date":"2025-01-01T00:00:00Z",\
        "id":"\(UUID().uuidString)","reserveID":"\(UUID().uuidString)","type":"allocation"}]
        """
        let decoded = try AtomicJSONFile.decoder().decode([ReserveEvent].self, from: Data(json.utf8))
        #expect(decoded.count == 1)
        #expect(decoded[0].amount == 50)
        #expect(decoded[0].type == .allocation)
    }

    @Test func encodedEventHasNoAccountIDKey() throws {
        let event = ReserveEvent(reserveID: UUID(), type: .allocation, amount: 10)
        let data = try AtomicJSONFile.encoder().encode(event)
        #expect(!String(decoding: data, as: UTF8.self).contains("accountID"))
    }

    @Test func foldOfEmptyLogIsEmpty() {
        #expect(foldEvents([]).isEmpty)
    }

    // MARK: - use

    @Test func legacyExerciseRawValueDecodesAsUse() throws {
        // Ledgers written before the "exercise" → "use" rename persisted the
        // event type as the raw string "exercise". The tolerant decoder maps it.
        let json = """
        {"id":"\(UUID().uuidString)","date":"2024-01-01T00:00:00Z","reserveID":"\(UUID().uuidString)",\
        "accountID":"\(UUID().uuidString)","type":"exercise","amount":25}
        """
        let decoded = try AtomicJSONFile.decoder().decode(ReserveEvent.self, from: Data(json.utf8))
        #expect(decoded.type == .use)
    }

    @Test func useEncodesRawValueAsUse() throws {
        let event = ReserveEvent(reserveID: UUID(), type: .use, amount: 10)
        let data = try AtomicJSONFile.encoder().encode(event)
        let str = String(decoding: data, as: UTF8.self)
        #expect(str.contains("\"use\""))
        #expect(!str.contains("exercise"))
    }

    @Test func reserveEventRoundTripsWithTransactionHash() throws {
        let event = ReserveEvent(
            id: UUID(),
            date: Date(timeIntervalSince1970: 1_700_000_000),
            reserveID: UUID(), type: .use, amount: 60, note: "flight",
            transactionContentHash: "abc123def456"
        )
        let data = try AtomicJSONFile.encoder().encode(event)
        let decoded = try AtomicJSONFile.decoder().decode(ReserveEvent.self, from: data)
        #expect(decoded == event)
        #expect(decoded.transactionContentHash == "abc123def456")
    }

    @Test func reserveEventEncodesNilTransactionHashAsAbsent() throws {
        let event = ReserveEvent(reserveID: UUID(), type: .allocation, amount: 10)
        let data = try AtomicJSONFile.encoder().encode(event)
        let json = String(decoding: data, as: UTF8.self)
        #expect(!json.contains("transactionContentHash"))
    }

    @Test func foldSubtractsUsesLikeReleases() {
        let reserve = UUID()
        let events = [
            ReserveEvent(date: Date(timeIntervalSince1970: 10),
                         reserveID: reserve, type: .allocation, amount: 50),
            ReserveEvent(date: Date(timeIntervalSince1970: 20),
                         reserveID: reserve, type: .use, amount: 20,
                         transactionContentHash: "tx1"),
        ]
        #expect(foldEvents(events) == [reserve: 30])   // held = 50 − 20
    }

    @Test func usedSumsOnlyUseEvents() {
        let reserve = UUID()
        let events = [
            ReserveEvent(reserveID: reserve, type: .allocation, amount: 100),
            ReserveEvent(reserveID: reserve, type: .release, amount: 10),
            ReserveEvent(reserveID: reserve, type: .use, amount: 20,
                         transactionContentHash: "tx1"),
            ReserveEvent(reserveID: reserve, type: .use, amount: 5,
                         transactionContentHash: "tx2"),
        ]
        #expect(used(of: reserve, events: events) == 25)
    }

    @Test func usedTransactionIDsCollectsLinkedHashes() {
        let reserve = UUID()
        let events = [
            ReserveEvent(reserveID: reserve, type: .allocation, amount: 100),
            ReserveEvent(reserveID: reserve, type: .use, amount: 20,
                         transactionContentHash: "tx1"),
            ReserveEvent(reserveID: reserve, type: .use, amount: 5,
                         transactionContentHash: "tx2"),
        ]
        #expect(usedTransactionIDs(events: events) == ["tx1", "tx2"])
    }

    @Test func filledIsInvariantToExercising() {
        let reserve = Reserve(id: UUID(), name: "Vacation", emoji: "🏖️", colorHex: "#000",
                              target: 2_000, tagline: "",
                              createdAt: Date(timeIntervalSince1970: 0), sortOrder: 0)
        // Allocate 1000; held = 1000, used = 0, filled = 1000.
        var events = [
            ReserveEvent(reserveID: reserve.id, type: .allocation, amount: 1_000),
        ]
        let before = filled(of: reserve, heldByReserve: foldEvents(events), events: events)
        #expect(before == 1_000)

        // Use 600; held = 400, used = 600, filled still 1000.
        events.append(ReserveEvent(reserveID: reserve.id, type: .use,
                                   amount: 600, transactionContentHash: "tx1"))
        let after = filled(of: reserve, heldByReserve: foldEvents(events), events: events)
        #expect(after == 1_000)
        #expect(held(of: reserve.id, in: foldEvents(events)) == 400)   // held dropped
        #expect(used(of: reserve.id, events: events) == 600)
        #expect(filledProgress(of: reserve, heldByReserve: foldEvents(events), events: events) == 0.5)
    }

    @Test func isAtFilledTargetCountsHeldPlusUsed() {
        let reserve = Reserve(id: UUID(), name: "Bike", emoji: "🚲", colorHex: "#000",
                              target: 800, tagline: "",
                              createdAt: Date(timeIntervalSince1970: 0), sortOrder: 0)
        // Allocate 800, use 800: held 0, used 800, filled 800 → at target.
        let events = [
            ReserveEvent(reserveID: reserve.id, type: .allocation, amount: 800),
            ReserveEvent(reserveID: reserve.id, type: .use, amount: 800,
                         transactionContentHash: "tx1"),
        ]
        let folded = foldEvents(events)
        #expect(held(of: reserve.id, in: folded) == 0)        // nothing held
        #expect(isAtFilledTarget(reserve, heldByReserve: folded, events: events))
        #expect(!isAtTarget(reserve, heldByReserve: folded))              // held-only view is not at target
    }
}
