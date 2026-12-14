import SwiftUI

struct RootView: View {
    let cellPath: CellularPathMonitor
    let cell: CellularMonitor
    let scanner: NodeScanner
    let dns: DNSViewModel
    let applier: DNSProfileApplier
    let mapper: SignalMapper

    var body: some View {
        TabView {
            CellularView(cellPath: cellPath, cell: cell, scanner: scanner)
                .tabItem { Label("蜂窝", systemImage: "antenna.radiowaves.left.and.right") }

            FieldTestView()
                .tabItem { Label("工程", systemImage: "dial.medium.fill") }

            MapperView(mapper: mapper, cell: cell)
                .tabItem { Label("测绘", systemImage: "mappin.and.ellipse") }

            ProbeView(scanner: scanner)
                .tabItem { Label("探测", systemImage: "gauge.with.dots.needle.33percent") }

            DNSView(dns: dns, applier: applier)
                .tabItem { Label("解析", systemImage: "network") }

            AdviceView(cellPath: cellPath, cell: cell, scanner: scanner, dns: dns, applier: applier, mapper: mapper)
                .tabItem { Label("建议", systemImage: "checklist") }
        }
        .tint(Theme.accent)
    }
}
