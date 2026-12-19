import Foundation
import Network
import SwiftUI

struct Device: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var host: String
    var port: Int = 5555
    var manufacturer: String = ""
    var model: String = ""
    var androidVersion: String = ""
    var sdk: String = ""
}

enum DeviceStatus: Equatable {
    case unknown
    case checking
    case online
    case offline
    case disconnected   // diputuskan manual oleh pengguna
}

@MainActor
final class DeviceStore: ObservableObject {
    @Published var devices: [Device] = []
    @Published var status: [UUID: DeviceStatus] = [:]

    private let key = "tvdebug.devices"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Device].self, from: data) {
            devices = saved
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(devices) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func status(of device: Device) -> DeviceStatus { status[device.id] ?? .unknown }

    func add(_ device: Device) {
        devices.append(device)
        persist()
        Task { await refresh(device) }
    }

    func update(_ device: Device) {
        guard let i = devices.firstIndex(where: { $0.id == device.id }) else { return }
        devices[i] = device
        persist()
    }

    func remove(_ device: Device) {
        devices.removeAll { $0.id == device.id }
        status[device.id] = nil
        persist()
    }

    func disconnect(_ device: Device) {
        status[device.id] = .disconnected
    }

    func refreshAll() async {
        for d in devices where status(of: d) != .disconnected {
            await refresh(d)
        }
    }

    /// Hubungkan penuh (termasuk autentikasi) dan ambil info perangkat.
    func refresh(_ device: Device) async {
        status[device.id] = .checking
        do {
            let info = try await ADBClient.run(device, idle: 20) { c -> [String] in
                let out = try await c.shell("getprop ro.product.manufacturer; getprop ro.product.model; getprop ro.build.version.release; getprop ro.build.version.sdk")
                return out.components(separatedBy: "\n")
            }
            var d = device
            if info.count >= 4 {
                d.manufacturer = info[0].trimmingCharacters(in: .whitespaces)
                d.model = info[1].trimmingCharacters(in: .whitespaces)
                d.androidVersion = info[2].trimmingCharacters(in: .whitespaces)
                d.sdk = info[3].trimmingCharacters(in: .whitespaces)
            }
            update(d)
            status[device.id] = .online
        } catch {
            status[device.id] = .offline
        }
    }
}

enum ADBClient {
    /// Buka sesi ADB baru, jalankan `body`, lalu tutup sesi.
    static func run<T>(_ device: Device, idle: TimeInterval = 20,
                       _ body: (ADBConnection) async throws -> T) async throws -> T {
        let conn = ADBConnection(host: device.host, port: UInt16(clamping: device.port))
        defer { conn.close() }
        try await conn.connect()
        conn.idleLimit = idle
        return try await body(conn)
    }

    /// Install APK: kirim ke /data/local/tmp lalu `pm install -r`.
    static func installAPK(on device: Device, fileURL: URL,
                           progress: @escaping (Double) -> Void) async throws -> String {
        try await run(device, idle: 30) { c in
            let remote = "/data/local/tmp/tvdebug_install.apk"
            try await c.push(fileURL: fileURL, to: remote, mode: 0o644, progress: progress)
            let result = try await c.shell("pm install -r \(remote)", idle: 180)
            _ = try? await c.shell("rm -f \(remote)")
            return result
        }
    }
}

/// Escape argumen untuk shell Android agar aman dipakai di dalam tanda kutip tunggal.
func shellQuote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}
