import SwiftUI

@MainActor
final class Session: ObservableObject {
    /// Perangkat yang sedang dipakai oleh tab File, Aplikasi, dan Alat.
    @Published var selectedID: UUID?
}

@main
struct TVDebugApp: App {
    @StateObject private var store = DeviceStore()
    @StateObject private var session = Session()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(session)
                .preferredColorScheme(.dark)
                .tint(.accentBlue)
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            DevicesView()
                .tabItem { Label("Perangkat", systemImage: "tv") }
            FilesView()
                .tabItem { Label("File", systemImage: "doc.text") }
            AppsView()
                .tabItem { Label("Aplikasi", systemImage: "square.grid.2x2") }
            ToolsView()
                .tabItem { Label("Alat", systemImage: "wrench.and.screwdriver") }
            MoreView()
                .tabItem { Label("Lainnya", systemImage: "ellipsis.circle") }
        }
    }
}

/// Pembungkus untuk tab yang butuh perangkat terpilih.
struct DeviceGate<Content: View>: View {
    @EnvironmentObject var store: DeviceStore
    @EnvironmentObject var session: Session

    let title: String
    @ViewBuilder let content: (Device) -> Content

    private var device: Device? {
        store.devices.first { $0.id == session.selectedID }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.bg.ignoresSafeArea()
                if let device {
                    if store.status(of: device) == .disconnected {
                        EmptyState(systemImage: "bolt.slash",
                                   title: "Sambungan diputus",
                                   message: "Buka tab Perangkat lalu tekan Hubungkan.")
                    } else {
                        content(device)
                            .id(device.id)
                    }
                } else {
                    EmptyState(systemImage: "tv.slash",
                               title: "Belum ada perangkat dipilih",
                               message: "Buka tab Perangkat, lalu pilih atau tambahkan Android TV.")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !store.devices.isEmpty {
                        Menu {
                            ForEach(store.devices) { d in
                                Button {
                                    session.selectedID = d.id
                                } label: {
                                    Label(d.name, systemImage: d.id == session.selectedID ? "checkmark" : "tv")
                                }
                            }
                        } label: {
                            Image(systemName: "tv")
                        }
                    }
                }
            }
        }
    }
}
