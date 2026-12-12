import Foundation

/// Append-only store for `ReserveEvent`s, backed by `reserveEvents.json`.
/// This log is the single source of truth for reserve state — each reserve's
/// held amount consumed by the rest of the app is *derived* from it via
/// `foldEvents(_:)`. The one in-place mutation is `setLink`, which
/// touches only the provenance `transactionContentHash` (no money math reads it).
final class ReserveEventStore {

    private let fileURL: URL
    private(set) var events: [ReserveEvent] = []

    init(fileURL: URL) { self.fileURL = fileURL }

    /// Load `reserveEvents.json`; a missing file means an empty log.
    func load() throws {
        events = try AtomicJSONFile.load([ReserveEvent].self, from: fileURL) ?? []
    }

    func save() throws {
        try AtomicJSONFile.save(events, to: fileURL)
    }

    func append(_ event: ReserveEvent) throws {
        events.append(event)
        try save()
    }

    /// Set or clear the linked transaction on one event, leaving every other
    /// field untouched. An unknown id is a no-op (nothing is written). The
    /// app-level policy (`AppViewModel.setReserveEventLink`) restricts this to
    /// allocation/release events — a use *is* its link.
    func setLink(eventID: UUID, hash: String?) throws {
        guard let index = events.firstIndex(where: { $0.id == eventID }) else { return }
        events[index].transactionContentHash = hash
        try save()
    }

    /// Hard-remove a single event by id. Backs the per-row delete in the Activity
    /// table. This store primitive can remove any event type, but the app-level
    /// policy (`AppViewModel.deleteReserveEvent`) restricts the per-row delete to
    /// `.use` events. Foldd nets below 0.005 are dropped, so held never renders
    /// negative even if a deletion leaves a reserve net-negative.
    func remove(eventID: UUID) throws {
        events.removeAll { $0.id == eventID }
        try save()
    }

    /// Cascade: drop every event for this reserve. Called on reserve deletion.
    func removeAll(reserveID: UUID) throws {
        events.removeAll { $0.reserveID == reserveID }
        try save()
    }

    /// Wipe all events. DEBUG reset helper.
    func removeAll() throws {
        events.removeAll()
        try save()
    }
}
