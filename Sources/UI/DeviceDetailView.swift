import SwiftUI
import UniformTypeIdentifiers

struct DeviceDetailView: View {
    let deviceID: UUID

    @EnvironmentObject var store: DeviceStore
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    @State private var showImporter = false
    @State private var busyText: String?
    @State private var progress: Double?
    @State private var stayAwake = false
    @State private var message: String?

    @State private var showRename = false
    @State private var newName = ""
    @State private var showPort = false
    @State private var newPort = ""
    @State private var confirmReboot = false
    @State private var confirmDelete = false

    private var device: Device? { store.devices.first { $0.id == deviceID } }

    var body: some View {
        Group {
            if let device {
                content(device)
            } else {
                EmptyState(systemImage: "tv.slash", title: "Perangkat tidak ditemukan", message: "")
            }
        }
        .background(Color.bg.ignoresSafeArea())
        .navigationTitle("Detail Perangkat")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { session.selectedID = deviceID }
        .task { await loadAwakeState() }
    }

    // MARK: - Konten

    @ViewBuilder
    private func content(_ device: Device) -> some View {
        let status = store.status(of: device)
        let ready = status == .online && busyText == nil

        ScrollView {
            VStack(spacing: 22) {
                headerCard(device, status: status)

                SectionLabel(text: "Quick actions")
                HStack(spacing: 12) {
                    QuickActionTile(title: "Install APK", systemImage: "square.and.arrow.up",
                                    disabled: !ready) { showImporter = true }
                    QuickActionTile(title: "Tetap terjaga", systemImage: "sun.max.fill",
                                    highlighted: stayAwake, disabled: !ready) {
                        Task { await toggleAwake(device) }
                    }
                    QuickActionTile(title: "Restart", systemImage: "arrow.clockwise",
                                    tint: .danger, disabled: !ready) { confirmReboot = true }
                }

                if let busyText {
                    VStack(spacing: 10) {
                        HStack {
                            ProgressView()
                            Text(busyText).font(.subheadline)
                            Spacer()
                        }
                        if let progress {
                            ProgressView(value: progress)
                        }
                    }
                    .card()
                }

                SectionLabel(text: "Device actions")
                VStack(spacing: 12) {
                    if status == .disconnected || status == .offline {
                        PillButton(title: "Hubungkan", systemImage: "bolt.fill", kind: .primary,
                                   disabled: busyText != nil) {
                            Task { await store.refresh(device); await loadAwakeState() }
                        }
                    } else {
                        PillButton(title: "Putuskan sambungan", systemImage: "power", kind: .primary,
                                   disabled: status == .checking) {
                            store.disconnect(device)
                        }
                    }
                    PillButton(title: "Ganti Nama Perangkat", systemImage: "pencil") {
                        newName = device.name
                        showRename = true
                    }
                    PillButton(title: "Hapus Perangkat", systemImage: "trash", kind: .danger) {
                        confirmDelete = true
                    }
                }
            }
            .padding()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url):
                Task { await install(url, on: device) }
            case .failure(let error):
                message = error.localizedDescription
            }
        }
        .alert("Ganti Nama", isPresented: $showRename) {
            TextField("Nama perangkat", text: $newName)
            Button("Batal", role: .cancel) {}
            Button("Simpan") {
                var d = device
                let trimmed = newName.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { d.name = trimmed; store.update(d) }
            }
        }
        .alert("Ubah Port", isPresented: $showPort) {
            TextField("Port", text: $newPort).keyboardType(.numberPad)
            Button("Batal", role: .cancel) {}
            Button("Simpan") {
                if let p = Int(newPort), (1...65535).contains(p) {
                    var d = device
                    d.port = p
                    store.update(d)
                    Task { await store.refresh(d) }
                }
            }
        }
        .alert("Info", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
        .confirmationDialog("Restart \(device.name)?", isPresented: $confirmReboot, titleVisibility: .visible) {
            Button("Restart", role: .destructive) { Task { await reboot(device) } }
            Button("Batal", role: .cancel) {}
        }
        .confirmationDialog("Hapus \(device.name) dari daftar?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Hapus", role: .destructive) {
                if session.selectedID == device.id { session.selectedID = nil }
                store.remove(device)
                dismiss()
            }
            Button("Batal", role: .cancel) {}
        }
    }

    private func headerCard(_ device: Device, status: DeviceStatus) -> some View {
        VStack(spacing: 14) {
            StatusPill(status: status)
            Text(device.name)
                .font(.system(size: 28, weight: .heavy))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                .lineLimit(2)
            let sub = [device.manufacturer, device.model].filter { !$0.isEmpty }.joined(separator: " ")
            Text(sub.isEmpty ? "—" : sub)
                .font(.title3)
                .foregroundColor(.secondary)
            if !device.androidVersion.isEmpty {
                Text("Android \(device.androidVersion) (API \(device.sdk))")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            HStack {
                VStack(spacing: 6) {
                    Text("ALAMAT IP").font(.caption.weight(.bold)).foregroundColor(.secondary)
                    Text(device.host).font(.system(.title3, design: .monospaced).weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 6) {
                    Text("PORT").font(.caption.weight(.bold)).foregroundColor(.secondary)
                    HStack(spacing: 8) {
                        Text("\(device.port)").font(.system(.title3, design: .monospaced).weight(.semibold))
                        Button {
                            newPort = "\(device.port)"
                            showPort = true
                        } label: {
                            Image(systemName: "pencil").foregroundColor(.accentBlue)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 16)
            .background(Color.cardHigh, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .frame(maxWidth: .infinity)
        .card(padding: 20)
    }

    // MARK: - Aksi

    private func loadAwakeState() async {
        guard let device, store.status(of: device) == .online else { return }
        if let out = try? await ADBClient.run(device, { c in
            try await c.shell("settings get global stay_on_while_plugged_in")
        }) {
            stayAwake = (Int(out.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) > 0
        }
    }

    private func toggleAwake(_ device: Device) async {
        let target = !stayAwake
        busyText = target ? "Mengaktifkan tetap terjaga…" : "Menonaktifkan tetap terjaga…"
        progress = nil
        do {
            _ = try await ADBClient.run(device) { c in
                try await c.shell("settings put global stay_on_while_plugged_in \(target ? 7 : 0)")
            }
            stayAwake = target
        } catch {
            message = error.localizedDescription
        }
        busyText = nil
    }

    private func reboot(_ device: Device) async {
        busyText = "Mengirim perintah restart…"
        progress = nil
        do {
            _ = try await ADBClient.run(device) { c in
                try await c.shell("reboot", idle: 5)
            }
        } catch ADBError.closed {
            // koneksi terputus karena perangkat restart: ini normal
        } catch ADBError.timeout {
            // idem
        } catch {
            message = error.localizedDescription
            busyText = nil
            return
        }
        busyText = nil
        store.status[device.id] = .offline
        message = "TV sedang restart. Tarik layar ke bawah di daftar perangkat untuk menyegarkan status."
    }

    private func install(_ url: URL, on device: Device) async {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        busyText = "Mengirim \(url.lastPathComponent)…"
        progress = 0
        do {
            let result = try await ADBClient.installAPK(on: device, fileURL: url) { p in
                Task { @MainActor in progress = p }
            }
            message = result.contains("Success")
                ? "\(url.lastPathComponent) berhasil dipasang."
                : "Hasil pemasangan:\n\(result)"
        } catch {
            message = error.localizedDescription
        }
        busyText = nil
        progress = nil
    }
}
