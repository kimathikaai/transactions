import Foundation
import Testing
@testable import transactions_ui

@Suite("Reserve computations")
struct ReserveModelTests {

    // MARK: - Helpers

    private func reserve(name: String = "Test", target: Double = 0) -> Reserve {
        Reserve(name: name, emoji: "💰", colorHex: "#000",
               target: target, createdAt: Date(timeIntervalSince1970: 0))
    }

    // MARK: - Reserve struct defaults (replaces reservePersists)

    @Test("Reserve has correct default field values")
    func reserveDefaultsAreCorrect() {
        let b = Reserve(name: "House", emoji: "🏠", colorHex: "#80b1d3")
        #expect(b.name == "House")
        #expect(b.emoji == "🏠")
        #expect(b.colorHex == "#80b1d3")
        #expect(b.sortOrder == 0)
        #expect(b.target == 0)
        #expect(b.tagline == "")
    }

    // MARK: - held()

    @Test("held returns the reserve's amount and ignores other reserves")
    func heldReturnsThatReservesAmount() {
        let b = reserve()
        #expect(held(of: b.id, in: [b.id: 15, UUID(): 999]) == 15)
    }

    @Test("held returns 0 when the reserve holds nothing")
    func heldIsZeroWhenAbsent() {
        let b = reserve()
        #expect(held(of: b.id, in: [:]) == 0)
    }

    // MARK: - progress()

    @Test("progress caps at 1.0 when over-funded")
    func progressCapsAtOne() {
        let b = reserve(target: 100)
        let heldByReserve = [b.id: 250.0]
        #expect(progress(of: b, heldByReserve: heldByReserve) == 1.0)
    }

    @Test("progress returns 0 when reserve has no target")
    func progressIsZeroWithoutTarget() {
        let b = reserve(target: 0)
        let heldByReserve = [b.id: 100.0]
        #expect(progress(of: b, heldByReserve: heldByReserve) == 0)
    }

    // MARK: - hasTarget()

    @Test("hasTarget is false at zero and true above zero")
    func hasTargetIsFalseAtZero() {
        #expect(hasTarget(reserve(target: 0)) == false)
        #expect(hasTarget(reserve(target: 1)) == true)
    }

    // MARK: - isAtTarget()

    @Test("isAtTarget is true when total reaches the target")
    func isAtTargetTrueWhenTotalReachesTarget() {
        let b = reserve(target: 50)
        let heldByReserve = [b.id: 50.0]
        #expect(isAtTarget(b, heldByReserve: heldByReserve))
    }

    @Test("isAtTarget is false when reserve has no target even if funded")
    func isAtTargetFalseWithNoTarget() {
        let b = reserve(target: 0)
        let heldByReserve = [b.id: 100.0]
        #expect(isAtTarget(b, heldByReserve: heldByReserve) == false)
    }
}
