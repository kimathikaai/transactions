import Foundation

enum ReserveError: Error, Equatable {
    case invalidAmount
    case insufficientFree(requested: Double, available: Double)
    case insufficientReservation(reserveID: UUID, requested: Double, available: Double)
    case transactionAlreadyLinked(contentHash: String)
}

extension ReserveError {
    /// Human-readable message for surfacing in claim/release UIs.
    /// Shared by `ReserveTransferSheet`.
    var userMessage: String {
        switch self {
        case .invalidAmount:
            return "Invalid amount"
        case .insufficientFree(let req, let avail):
            return "Only \(avail.formatted(.cad)) free in reservoir (requested \(req.formatted(.cad)))"
        case .insufficientReservation(_, let req, let avail):
            return "Only \(avail.formatted(.cad)) held (requested \(req.formatted(.cad)))"
        case .transactionAlreadyLinked:
            return "This transaction is already used"
        }
    }
}

/// Mutates `ReserveEventStore` in response to reserve claim/release/use actions.
/// Reserves draw from and return to the reservoir as a whole. Callers pass in
/// the precomputed headroom (reservoir free for claims, the reserve's held
/// amount for releases and uses) so this service doesn't need a view of every
/// transaction — `AppViewModel` computes it. Each action appends an immutable
/// event; held amounts are derived from the log via `foldEvents(_:)`.
struct ReserveService {

    let eventStore: ReserveEventStore

    init(eventStore: ReserveEventStore) {
        self.eventStore = eventStore
    }

    /// Move `amount` from the reservoir's free pool into the reserve by appending
    /// an allocation event. An optional `transactionContentHash` records
    /// provenance only (no uniqueness check).
    func claim(
        amount: Double,
        freeAvailable: Double,
        to reserve: Reserve,
        note: String?,
        transactionContentHash: String? = nil
    ) throws {
        guard amount > 0 else { throw ReserveError.invalidAmount }
        guard fits(amount, within: freeAvailable) else {
            throw ReserveError.insufficientFree(requested: amount, available: freeAvailable)
        }
        try eventStore.append(ReserveEvent(
            reserveID: reserve.id, type: .allocation, amount: amount, note: note,
            transactionContentHash: transactionContentHash
        ))
    }

    /// Move `amount` from the reserve back to the reservoir by appending a
    /// release event. `available` is the reserve's held amount. An optional
    /// `transactionContentHash` records provenance only.
    func release(
        amount: Double,
        from reserve: Reserve,
        available: Double,
        note: String?,
        transactionContentHash: String? = nil
    ) throws {
        guard amount > 0 else { throw ReserveError.invalidAmount }
        guard fits(amount, within: available) else {
            throw ReserveError.insufficientReservation(
                reserveID: reserve.id, requested: amount, available: available
            )
        }
        try eventStore.append(ReserveEvent(
            reserveID: reserve.id, type: .release, amount: amount, note: note,
            transactionContentHash: transactionContentHash
        ))
    }

    /// Record that a real expense transaction spent money held in the reserve.
    /// Draws down the held balance exactly like a release (same `available`
    /// headroom), but tags the event `.use` and links the transaction.
    /// `alreadyLinked` is computed by the caller from the current set of used
    /// transaction hashes.
    func use(
        amount: Double,
        on reserve: Reserve,
        available: Double,
        transactionContentHash: String,
        alreadyLinked: Bool,
        note: String?
    ) throws {
        guard amount > 0 else { throw ReserveError.invalidAmount }
        guard !alreadyLinked else {
            throw ReserveError.transactionAlreadyLinked(contentHash: transactionContentHash)
        }
        guard fits(amount, within: available) else {
            throw ReserveError.insufficientReservation(
                reserveID: reserve.id, requested: amount, available: available
            )
        }
        try eventStore.append(ReserveEvent(
            reserveID: reserve.id, type: .use, amount: amount, note: note,
            transactionContentHash: transactionContentHash
        ))
    }

    /// Delete a reserve and cascade-drop its events. `AppViewModel` calls this
    /// then refreshes its in-memory state.
    func deleteReserve(id: UUID, from reserveStore: ReserveStore) throws {
        try eventStore.removeAll(reserveID: id)
        try reserveStore.delete(id: id)
    }
}
