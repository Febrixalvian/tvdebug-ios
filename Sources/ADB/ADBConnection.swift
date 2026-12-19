import Foundation
import Network

enum ADBError: LocalizedError {
    case timeout
    case closed
    case unauthorized
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .timeout:
            return "Waktu habis. Pastikan TV menyala, satu jaringan WiFi, dan Wireless debugging/ADB aktif."
        case .closed:
            return "Koneksi ditutup oleh perangkat."
        case .unauthorized:
            return "Perangkat menolak izin. Setujui dialog \"Izinkan debugging\" di layar TV, lalu coba lagi."
        case .failed(let message):
            return message
        }
    }
}

/// Satu sesi ADB lewat TCP (default port 5555). Dipakai untuk satu rangkaian operasi,
/// lalu ditutup. Jangan dipakai paralel dari beberapa Task.
final class ADBConnection {
    // Kode perintah protokol ADB
    private static let A_CNXN: UInt32 = 0x4e584e43
    private static let A_AUTH: UInt32 = 0x48545541
    private static let A_OPEN: UInt32 = 0x4e45504f
    private static let A_OKAY: UInt32 = 0x59414b4f
    private static let A_CLSE: UInt32 = 0x45534c43
    private static let A_WRTE: UInt32 = 0x45545257

    private let conn: NWConnection
    private let queue = DispatchQueue(label: "tvdebug.adb")
    private var nextLocalId: UInt32 = 1
    private var maxData = 4096
    private var inbox = Data()   // data stream yang datang saat menunggu OKAY

    private(set) var banner = ""

    // Watchdog berbasis aktivitas: batal jika tidak ada lalu lintas selama `idleLimit` detik.
    var idleLimit: TimeInterval = 8
    private let lock = NSLock()
    private var lastActivity = Date()
    private var timedOut = false
    private var watchdog: Task<Void, Never>?

    init(host: String, port: UInt16) {
        conn = NWConnection(host: NWEndpoint.Host(host),
                            port: NWEndpoint.Port(rawValue: port) ?? 5555,
                            using: .tcp)
    }

    deinit { close() }

    func close() {
        watchdog?.cancel()
        watchdog = nil
        conn.cancel()
    }

    // MARK: - Watchdog

    private func touch() {
        lock.lock(); lastActivity = Date(); lock.unlock()
    }

    /// Mengembalikan true (dan menandai timeout) bila sudah terlalu lama tanpa aktivitas.
    private func checkIdleExpired() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if Date().timeIntervalSince(lastActivity) > idleLimit {
            timedOut = true
            return true
        }
        return false
    }

    private func startWatchdog() {
        touch()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, !Task.isCancelled else { return }
                if self.checkIdleExpired() {
                    self.conn.cancel()
                    return
                }
            }
        }
    }

    private func mapError(_ error: Error) -> Error {
        lock.lock(); defer { lock.unlock() }
        return timedOut ? ADBError.timeout : error
    }

    // MARK: - Transport

    private func openTransport() async throws {
        startWatchdog()
        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                var finished = false
                conn.stateUpdateHandler = { state in
                    guard !finished else { return }
                    switch state {
                    case .ready:
                        finished = true; cont.resume()
                    case .failed(let e), .waiting(let e):
                        finished = true; cont.resume(throwing: e)
                    case .cancelled:
                        finished = true; cont.resume(throwing: ADBError.closed)
                    default:
                        break
                    }
                }
                conn.start(queue: queue)
            }
        } catch {
            throw mapError(error)
        }
        touch()
    }

    private func sendRaw(_ data: Data) async throws {
        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                conn.send(content: data, completion: .contentProcessed { error in
                    if let error { cont.resume(throwing: error) } else { cont.resume() }
                })
            }
            touch()
        } catch {
            throw mapError(error)
        }
    }

    private func recvExactly(_ count: Int) async throws -> Data {
        var buffer = Data()
        while buffer.count < count {
            let want = count - buffer.count
            do {
                let chunk: Data = try await withCheckedThrowingContinuation { cont in
                    conn.receive(minimumIncompleteLength: 1, maximumLength: want) { data, _, isComplete, error in
                        if let error {
                            cont.resume(throwing: error)
                        } else if let data, !data.isEmpty {
                            cont.resume(returning: data)
                        } else if isComplete {
                            cont.resume(throwing: ADBError.closed)
                        } else {
                            cont.resume(returning: Data())
                        }
                    }
                }
                buffer.append(chunk)
                touch()
            } catch {
                throw mapError(error)
            }
        }
        return buffer
    }

    // MARK: - Pesan ADB

    private struct Message {
        var cmd: UInt32
        var arg0: UInt32
        var arg1: UInt32
        var data: Data
    }

    private func send(_ cmd: UInt32, _ arg0: UInt32, _ arg1: UInt32, _ payload: Data = Data()) async throws {
        var packet = Data()
        packet.appendLE(cmd)
        packet.appendLE(arg0)
        packet.appendLE(arg1)
        packet.appendLE(UInt32(payload.count))
        packet.appendLE(payload.reduce(UInt32(0)) { $0 &+ UInt32($1) })
        packet.appendLE(cmd ^ 0xffffffff)
        packet.append(payload)
        try await sendRaw(packet)
    }

    private func readMessage() async throws -> Message {
        let headerData = try await recvExactly(24)
        let header = [UInt8](headerData)
        func word(_ offset: Int) -> UInt32 {
            UInt32(header[offset]) | UInt32(header[offset + 1]) << 8 |
            UInt32(header[offset + 2]) << 16 | UInt32(header[offset + 3]) << 24
        }
        let length = Int(word(12))
        guard length <= 1_048_576 else { throw ADBError.failed("Paket ADB tidak valid.") }
        var payload = Data()
        if length > 0 {
            payload = try await recvExactly(length)
        }
        return Message(cmd: word(0), arg0: word(4), arg1: word(8), data: payload)
    }

    // MARK: - Handshake

    func connect() async throws {
        try await openTransport()
        idleLimit = 45 // beri waktu pengguna menyetujui dialog di TV

        try await send(Self.A_CNXN, 0x0100_0000, 256 * 1024, Data("host::\0".utf8))

        var sentSignature = false
        var sentPublicKey = false
        while true {
            let m = try await readMessage()
            switch m.cmd {
            case Self.A_CNXN:
                maxData = max(4096, min(Int(m.arg1), 256 * 1024))
                banner = String(decoding: m.data, as: UTF8.self)
                idleLimit = 20
                return
            case Self.A_AUTH where m.arg0 == 1: // TOKEN
                if !sentSignature {
                    let signature = try ADBKey.shared.sign(token: m.data)
                    try await send(Self.A_AUTH, 2, 0, signature)
                    sentSignature = true
                } else if !sentPublicKey {
                    let key = try ADBKey.shared.androidPublicKeyPayload(label: "tvdebug@ios")
                    try await send(Self.A_AUTH, 3, 0, key)
                    sentPublicKey = true
                } else {
                    throw ADBError.unauthorized
                }
            default:
                continue
            }
        }
    }

    // MARK: - Stream

    private func openStream(_ service: String) async throws -> (local: UInt32, remote: UInt32) {
        let local = nextLocalId
        nextLocalId += 1
        try await send(Self.A_OPEN, local, 0, Data((service + "\0").utf8))
        while true {
            let m = try await readMessage()
            if m.cmd == Self.A_OKAY && m.arg1 == local { return (local, m.arg0) }
            if m.cmd == Self.A_CLSE && m.arg1 == local {
                throw ADBError.failed("Perangkat menolak layanan \"\(service.split(separator: ":").first ?? "")\".")
            }
        }
    }

    // MARK: - Shell

    /// Jalankan perintah shell dan kembalikan seluruh output (stdout+stderr).
    func shell(_ command: String, idle: TimeInterval = 20) async throws -> String {
        idleLimit = idle
        let (local, remote) = try await openStream("shell:\(command)")
        var output = Data()
        while true {
            let m = try await readMessage()
            guard m.arg1 == local else { continue }
            switch m.cmd {
            case Self.A_WRTE:
                output.append(m.data)
                try await send(Self.A_OKAY, local, remote)
            case Self.A_CLSE:
                try? await send(Self.A_CLSE, local, remote)
                let text = String(decoding: output, as: UTF8.self)
                return text.replacingOccurrences(of: "\r\n", with: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            default:
                continue
            }
        }
    }

    // MARK: - Kirim file (sync)

    /// Tulis satu WRTE lalu tunggu OKAY dari perangkat (flow control ADB).
    private func writeStream(_ local: UInt32, _ remote: UInt32, _ data: Data) async throws {
        try await send(Self.A_WRTE, local, remote, data)
        while true {
            let m = try await readMessage()
            guard m.arg1 == local else { continue }
            switch m.cmd {
            case Self.A_OKAY:
                return
            case Self.A_WRTE:
                inbox.append(m.data)
                try await send(Self.A_OKAY, local, remote)
            case Self.A_CLSE:
                throw ADBError.closed
            default:
                continue
            }
        }
    }

    private func syncPacket(_ id: String, _ payload: Data) -> Data {
        var d = Data(id.utf8)
        d.appendLE(UInt32(payload.count))
        d.append(payload)
        return d
    }

    /// Baca respons sync 8 byte (id + panjang) dari stream.
    private func readSyncStatus(_ local: UInt32, _ remote: UInt32) async throws -> (id: String, body: Data) {
        while inbox.count < 8 {
            let m = try await readMessage()
            guard m.arg1 == local else { continue }
            if m.cmd == Self.A_WRTE {
                inbox.append(m.data)
                try await send(Self.A_OKAY, local, remote)
            } else if m.cmd == Self.A_CLSE {
                throw ADBError.closed
            }
        }
        let head = [UInt8](inbox.prefix(8))
        let id = String(decoding: head[0..<4], as: UTF8.self)
        let len = Int(UInt32(head[4]) | UInt32(head[5]) << 8 | UInt32(head[6]) << 16 | UInt32(head[7]) << 24)
        inbox.removeFirst(8)
        var body = Data()
        if id == "FAIL" {
            while inbox.count < len {
                let m = try await readMessage()
                guard m.arg1 == local else { continue }
                if m.cmd == Self.A_WRTE {
                    inbox.append(m.data)
                    try await send(Self.A_OKAY, local, remote)
                } else if m.cmd == Self.A_CLSE {
                    break
                }
            }
            body = Data(inbox.prefix(len))
            inbox.removeFirst(min(len, inbox.count))
        }
        return (id, body)
    }

    /// Kirim file lokal ke perangkat, mis. /data/local/tmp/app.apk.
    func push(fileURL: URL, to remotePath: String, mode: Int = 0o644,
              progress: ((Double) -> Void)? = nil) async throws {
        idleLimit = 30
        let total = (try FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        inbox.removeAll()
        let (local, remote) = try await openStream("sync:")

        try await writeStream(local, remote, syncPacket("SEND", Data("\(remotePath),\(mode)".utf8)))

        let chunkSize = min(64 * 1024, maxData - 8)
        var sent: Int64 = 0
        while true {
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }
            try await writeStream(local, remote, syncPacket("DATA", chunk))
            sent += Int64(chunk.count)
            if total > 0 { progress?(Double(sent) / Double(total)) }
        }

        var done = Data("DONE".utf8)
        done.appendLE(UInt32(Date().timeIntervalSince1970))
        try await writeStream(local, remote, done)

        let status = try await readSyncStatus(local, remote)
        if status.id == "FAIL" {
            throw ADBError.failed("Gagal mengirim file: \(String(decoding: status.body, as: UTF8.self))")
        }
        guard status.id == "OKAY" else { throw ADBError.failed("Respons sync tidak dikenal (\(status.id)).") }

        var quit = Data("QUIT".utf8)
        quit.appendLE(0)
        try? await writeStream(local, remote, quit)
        try? await send(Self.A_CLSE, local, remote)
        progress?(1)
    }
}
