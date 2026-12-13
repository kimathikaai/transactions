import Foundation

extension Account {
    /// Whether this account participates in the reservoir.
    /// Debt accounts are excluded; everything else (chequing, savings,
    /// investment) counts.
    var isReservoirSource: Bool {
        type != .debt
    }
}

// MARK: - Account computations (over transaction lists)

/// `initialBalance` + Σ effective amount of every transaction on this account.
func netBalance(of account: Account, transactions: [Transaction]) -> Double {
    account.initialBalance + transactions
        .lazy
        .filter { $0.accountID == account.id }
        .reduce(0) { $0 + $1.effectiveAmount }
}

// MARK: - Headroom

/// Whether `amount` fits within `available`, to the cent. Sums of decimal
/// amounts drift (100.10 + 200.20 = 300.29999…), so an exact `<=` would refuse
/// moving exactly the amount the UI shows. Shared by the service guards and
/// the sheets' submit gates so both agree.
func fits(_ amount: Double, within available: Double) -> Bool {
    amount <= available + 0.005
}

// MARK: - Reserve computations (over the held-by-reserve map)

/// Amount currently *held* (still reserved, not yet spent) by this reserve:
/// Σ allocation − Σ release − Σ use. 0 when the reserve holds nothing.
func held(of reserveID: UUID, in heldByReserve: [UUID: Double]) -> Double {
    heldByReserve[reserveID] ?? 0
}

/// Splits the folded map into reserves that still exist and the IDs of ones
/// that don't (dropped in memory only; the event log is never rewritten).
func validateHeld(_ held: [UUID: Double], reserves reserveIDs: Set<UUID>) -> (kept: [UUID: Double], dropped: [UUID]) {
    let kept = held.filter { reserveIDs.contains($0.key) }
    let dropped = held.keys.filter { !reserveIDs.contains($0) }.sorted { $0.uuidString < $1.uuidString }
    return (kept, dropped)
}

/// Whether this reserve has a meaningful target (> 0). Legacy reserves
/// default to 0; the card hides its progress block for those.
func hasTarget(_ reserve: Reserve) -> Bool {
    reserve.target > 0
}

/// Filled fraction of the progress bar, capped at 1. The card shows
/// over-target reserves with a full bar plus the literal amounts.
func progress(of reserve: Reserve, heldByReserve: [UUID: Double]) -> Double {
    guard reserve.target > 0 else { return 0 }
    return min(1, held(of: reserve.id, in: heldByReserve) / reserve.target)
}

/// True when the reserve's held amount has reached or passed the target.
func isAtTarget(_ reserve: Reserve, heldByReserve: [UUID: Double]) -> Bool {
    reserve.target > 0 && held(of: reserve.id, in: heldByReserve) >= reserve.target
}

// MARK: - Use computations (over event log)

/// Σ amount of `.use` events for this reserve — cumulative money that was
/// spent toward the goal. Unlike `held`, this never decreases; it is the
/// "spent" sub-segment of the progress bar.
func used(of reserveID: UUID, events: [ReserveEvent]) -> Double {
    events.lazy
        .filter { $0.reserveID == reserveID && $0.type == .use }
        .reduce(0) { $0 + $1.amount }
}

/// contentHashes of every transaction already linked to a use event.
/// Used to block linking the same expense twice.
func usedTransactionIDs(events: [ReserveEvent]) -> Set<String> {
    Set(events.lazy.filter { $0.type == .use }.compactMap(\.transactionContentHash))
}

/// The filled portion of the reserve's progress bar: held (still reserved) plus
/// used (spent) = Σallocation − Σrelease. This is invariant to using —
/// spending merely shifts money from the held sub-segment to the used one —
/// so the headline percentage does not regress when a goal is spent.
func filled(of reserve: Reserve, heldByReserve: [UUID: Double], events: [ReserveEvent]) -> Double {
    held(of: reserve.id, in: heldByReserve) + used(of: reserve.id, events: events)
}

/// Filled fraction (held + used) of the progress bar, capped at 1.
func filledProgress(of reserve: Reserve, heldByReserve: [UUID: Double], events: [ReserveEvent]) -> Double {
    guard reserve.target > 0 else { return 0 }
    return min(1, filled(of: reserve, heldByReserve: heldByReserve, events: events) / reserve.target)
}

/// True when held + used has reached or passed the target.
func isAtFilledTarget(_ reserve: Reserve, heldByReserve: [UUID: Double], events: [ReserveEvent]) -> Bool {
    reserve.target > 0 && filled(of: reserve, heldByReserve: heldByReserve, events: events) >= reserve.target
}

/// Filter an account list down to the reservoir-eligible subset.
func reservoirSources(_ accounts: [Account]) -> [Account] {
    accounts.filter(\.isReservoirSource)
}

// MARK: - Progress fractions

/// Fraction of a balance that is reserved, clamped to [0, 1]. A non-positive
/// balance yields 1 when anything is reserved (over-committed → full bar), else
/// 0. Used by the reservoir summary bar.
func reservedFraction(reserved: Double, balance: Double) -> Double {
    guard balance > 0 else { return reserved > 0 ? 1 : 0 }
    return min(max(reserved / balance, 0), 1)
}

// MARK: - Event-log fold (source of truth → derived held amounts)

/// Fold the append-only `ReserveEvent` log into each reserve's held amount.
/// Allocations add; releases and uses subtract. Reserves whose net falls below
/// 0.005 are dropped (fully released/spent).
func foldEvents(_ events: [ReserveEvent]) -> [UUID: Double] {
    var running: [UUID: Double] = [:]
    for event in events {
        let delta = event.type == .allocation ? event.amount : -event.amount
        running[event.reserveID, default: 0] += delta
    }
    return running.filter { $0.value >= 0.005 }
}
