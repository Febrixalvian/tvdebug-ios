import SwiftUI
import UIKit

/// Menjaga satu koneksi ADB tetap terbuka selama tab Alat dipakai, supaya tombol remote responsif.
@MainActor
final class RemoteSession: ObservableObject {
    @Published var lastError: String?

    private var conn: ADBConnection?
    private var queue: [String] = []
    private var running = false

    func send(_ command: String, to device: Device) {
        queue.append(command)
        guard !running else { return }
        running = true
        Task { await drain(device) }
    }

    func close() {
        conn?.close()
        conn = nil
        queue.removeAll()
    }

    private func ensureConnection(_ device: Device) async throws -> ADBConnection {
        if let conn { return conn }
        let c = ADBConnection(host: device.host, port: UInt16(clamping: device.port))
        do {
            try await c.connect()
        } catch {
            c.close()
            throw error
        }
        conn = c
        return c
    }

    private func drain(_ device: Device) async {
        while !queue.isEmpty {
            let command = queue.removeFirst()
            var attempt = 0
            while attempt < 2 {
                attempt += 1
                do {
                    let c = try await ensureConnection(device)
                    _ = try await c.shell(command, idle: 15)
                    lastError = nil
                    break
                } catch {
                    conn?.close()
                    conn = nil
                    if attempt == 2 {
                        lastError = error.localizedDescription
                        queue.removeAll()
                    }
                }
            }
        }
        running = false
    }
}

struct ToolsView: View {
    var body: some View {
        DeviceGate(title: "Alat") { device in
            ToolsContent(device: device)
        }
    }
}

struct ToolsContent: View {
    let device: Device

    @StateObject private var remote = RemoteSession()
    @State private var textToSend = ""
    @State private var command = ""
    @State private var output = ""
    @State private var running = false

    private let presets: [(String, String)] = [
        ("Info sistem", "getprop | grep -E 'ro.product|ro.build.version|ro.build.fingerprint'"),
        ("Layar", "wm size; wm density"),
        ("Memori", "cat /proc/meminfo | head -n 6"),
        ("Jaringan", "ip addr show wlan0; ip addr show eth0"),
        ("Penyimpanan", "df -h /data /sdcard"),
        ("Proses", "top -n 1 -b | head -n 15"),
        ("Aktivitas aktif", "dumpsys activity activities | grep -E 'mResumedActivity|topResumedActivity'")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                remoteSection
                textSection
                terminalSection
            }
            .padding()
        }
        .onDisappear { remote.close() }
    }

    // MARK: - Remote

    private func key(_ title: String, _ icon: String?, _ code: Int, wide: Bool = false) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            remote.send("input keyevent \(code)", to: device)
        } label: {
            Group {
                if let icon { Image(systemName: icon) } else { Text(title) }
            }
            .font(.title3.weight(.semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Color.cardHigh, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var remoteSection: some View {
        VStack(spacing: 12) {
            SectionLabel(text: "Remote")
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    key("Atas", "chevron.up", 19)
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                }
                HStack(spacing: 10) {
                    key("Kiri", "chevron.left", 21)
                    key("OK", nil, 23)
                    key("Kanan", "chevron.right", 22)
                }
                HStack(spacing: 10) {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    key("Bawah", "chevron.down", 20)
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                }
                HStack(spacing: 10) {
                    key("Kembali", "arrow.uturn.backward", 4)
                    key("Home", "house", 3)
                    key("Menu", "line.3.horizontal", 82)
                }
                HStack(spacing: 10) {
                    key("Vol -", "speaker.minus", 25)
                    key("Bisu", "speaker.slash", 164)
                    key("Vol +", "speaker.plus", 24)
                }
                HStack(spacing: 10) {
                    key("Putar/Jeda", "playpause", 85)
                    key("Daya", "power", 26)
                }
            }
            if let err = remote.lastError {
                Text(err).font(.footnote).foregroundColor(.danger)
            }
        }
        .card()
    }

    // MARK: - Teks

    private var textSection: some View {
        VStack(spacing: 12) {
            SectionLabel(text: "Ketik ke TV")
            HStack(spacing: 10) {
                TextField("Teks untuk kolom input di TV", text: $textToSend)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Kirim") {
                    let escaped = textToSend.replacingOccurrences(of: " ", with: "%s")
                    remote.send("input text \(shellQuote(escaped))", to: device)
                    textToSend = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(textToSend.isEmpty)
            }
        }
        .card()
    }

    // MARK: - Terminal

    private var terminalSection: some View {
        VStack(spacing: 12) {
            SectionLabel(text: "Shell")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(presets, id: \.0) { preset in
                        Button(preset.0) {
                            command = preset.1
                            Task { await execute() }
                        }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.cardHigh, in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 10) {
                TextField("Perintah, mis. ls /sdcard", text: $command)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { Task { await execute() } }
                Button {
                    Task { await execute() }
                } label: {
                    if running { ProgressView() } else { Image(systemName: "play.fill") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(command.trimmingCharacters(in: .whitespaces).isEmpty || running)
            }
            if !output.isEmpty {
                ScrollView(.horizontal) {
                    Text(output)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .card()
    }

    private func execute() async {
        let cmd = command.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty else { return }
        running = true
        do {
            let out = try await ADBClient.run(device) { c in
                try await c.shell(cmd, idle: 30)
            }
            output = out.isEmpty ? "(tidak ada keluaran)" : out
        } catch {
            output = error.localizedDescription
        }
        running = false
    }
}
