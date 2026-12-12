import Foundation
import Testing
@testable import transactions_ui

/// Guards that the committed demo JSON files decode cleanly into the
/// record structs. If someone renames a field on disk without updating the
/// struct (or vice versa), this fails immediately rather than at app launch.
@Suite("Committed Data Decodes")
struct CommittedDataDecodesTests {

    @Test func accountsFileDecodes() throws {
        let records: [Account]? = try AtomicJSONFile.load(
            [Account].self, from: DataPaths.accountsFile(for: .demo)
        )
        #expect(records != nil)
        #expect((records ?? []).isEmpty == false)
    }

    @Test func reservesFileDecodes() throws {
        _ = try AtomicJSONFile.load([Reserve].self, from: DataPaths.reservesFile(for: .demo))
    }

    @Test func reserveEventsFileDecodes() throws {
        let events = try AtomicJSONFile.load([ReserveEvent].self, from: DataPaths.reserveEventsFile(for: .demo))
        #expect((events ?? []).isEmpty == false)
    }

    @Test func editsFileDecodes() throws {
        _ = try AtomicJSONFile.load([String: TransactionEdit].self, from: DataPaths.editsFile(for: .demo))
    }

    @Test func linksFileDecodes() throws {
        let file = try AtomicJSONFile.load(LinksFile.self, from: DataPaths.linksFile(for: .demo))
        #expect(file != nil)
    }
}
