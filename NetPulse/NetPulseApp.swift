import SwiftUI

@main
@MainActor
struct NetPulseApp: App {
    @State private var cellPath = CellularPathMonitor()
    @State private var cell = CellularMonitor()
    @State private var scanner = NodeScanner()
    @State private var dns = DNSViewModel()
    @State private var applier = DNSProfileApplier()
    @State private var mapper = SignalMapper()

    var body: some Scene {
        WindowGroup {
            RootView(
                cellPath: cellPath,
                cell: cell,
                scanner: scanner,
                dns: dns,
                applier: applier,
                mapper: mapper
            )
            .task {
                cellPath.start()
                cell.startPolling()
                await applier.refresh()
            }
        }
    }
}
