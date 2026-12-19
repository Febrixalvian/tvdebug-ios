import SwiftUI

struct RemoteFile: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let isDirectory: Bool
    let isLink: Bool
    let size: String

    /// Parse keluaran `ls -lA` (toybox/Android).
    static func parse(_ output: String) -> [RemoteFile] {
        var result: [RemoteFile] = []
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 7, omittingEmptySubsequences: true)
            guard parts.count == 8, parts[0].count == 10,
                  let kind = parts[0].first, "d-lcbps".contains(kind) else { continue }
            var name = String(parts[7])
            let isLink = kind == "l"
            if isLink, let range = name.range(of: " -> ") { name = String(name[..<range.lowerBound]) }
            let bytes = Int64(parts[4]) ?? 0
            let sizeText = kind == "d" ? "" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            result.append(RemoteFile(name: name, isDirectory: kind == "d", isLink: isLink, size: sizeText))
        }
        return result.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

struct FilesView: View {
    var body: some View {
        DeviceGate(title: "File") { device in
            FilesContent(device: device)
        }
    }
}

struct FilesContent: View {
    let device: Device

    @State private var path = "/sdcard"
    @State private var items: [RemoteFile] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var showImporter = false
    @State private var busyText: String?
    @State private var progress: Double?
    @State private var pendingDelete: RemoteFile?
    @State private var message: String?

    private func child(_ name: String) -> String {
        path == "/" ? "/\(name)" : "\(path)/\(name)"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    path = (path as NSString).deletingLastPathComponent
                    if path.isEmpty { path = "/" }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .disabled(path == "/")
                Text(path)
                    .font(.system(.footnote, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer()
                Button { path = "/sdcard" } label: { Image(systemName: "house") }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)

            if let busyText {
                VStack(spacing: 8) {
                    HStack { ProgressView(); Text(busyText).font(.subheadline); Spacer() }
                    if let progress { ProgressView(value: progress) }
                }
                .card()
                .padding(.horizontal)
            }

            List {
                if loading && items.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                }
                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .listRowBackground(Color.clear)
                }
                ForEach(items) { item in
                    Button {
                        if item.isDirectory || item.isLink { path = child(item.name) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.isDirectory ? "folder.fill" : (item.isLink ? "link" : "doc"))
                                .foregroundColor(item.isDirectory ? .accentBlue : .secondary)
                                .frame(width: 26)
                            Text(item.name).lineLimit(1)
                            Spacer()
                            Text(item.size).font(.caption).foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) { pendingDelete = item } label: {
                            Label("Hapus", systemImage: "trash")
                        }
                    }
                    .listRowBackground(Color.card)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .refreshable { await load() }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { showImporter = true } label: { Image(systemName: "square.and.arrow.up") }
                    .disabled(busyText != nil)
            }
        }
        .task(id: path) { await load() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result {
                Task { await upload(url) }
            }
        }
        .confirmationDialog("Hapus \(pendingDelete?.name ?? "")?",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Hapus", role: .destructive) {
                if let item = pendingDelete { Task { await delete(item) } }
                pendingDelete = nil
            }
            Button("Batal", role: .cancel) { pendingDelete = nil }
        }
        .alert("Info", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func load() async {
        loading = true
        errorText = nil
        let target = path
        do {
            let output = try await ADBClient.run(device) { c in
                try await c.shell("ls -lA \(shellQuote(target + "/"))")
            }
            let parsed = RemoteFile.parse(output)
            items = parsed
            if parsed.isEmpty {
                errorText = output.isEmpty ? "Folder kosong." : output
            }
        } catch {
            items = []
            errorText = error.localizedDescription
        }
        loading = false
    }

    private func upload(_ url: URL) async {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        busyText = "Mengirim \(url.lastPathComponent)…"
        progress = 0
        let remote = child(url.lastPathComponent)
        do {
            try await ADBClient.run(device, idle: 30) { c in
                try await c.push(fileURL: url, to: remote) { p in
                    Task { @MainActor in progress = p }
                }
            }
            message = "File terkirim ke \(remote)"
        } catch {
            message = error.localizedDescription
        }
        busyText = nil
        progress = nil
        await load()
    }

    private func delete(_ item: RemoteFile) async {
        let target = child(item.name)
        do {
            let flag = item.isDirectory ? "-rf" : "-f"
            let out = try await ADBClient.run(device) { c in
                try await c.shell("rm \(flag) \(shellQuote(target))")
            }
            if !out.isEmpty { message = out }
        } catch {
            message = error.localizedDescription
        }
        await load()
    }
}
