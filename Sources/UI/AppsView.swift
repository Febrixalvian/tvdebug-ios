import SwiftUI

struct AppsView: View {
    var body: some View {
        DeviceGate(title: "Aplikasi") { device in
            AppsContent(device: device)
        }
    }
}

struct AppsContent: View {
    let device: Device

    @State private var packages: [String] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var search = ""
    @State private var includeSystem = false
    @State private var selected: String?
    @State private var message: String?
    @State private var confirmUninstall: String?

    private var filtered: [String] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? packages : packages.filter { $0.lowercased().contains(q) }
    }

    var body: some View {
        List {
            if loading && packages.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .listRowBackground(Color.clear)
            }
            if let errorText {
                Text(errorText).font(.footnote).foregroundColor(.secondary)
                    .listRowBackground(Color.clear)
            }
            ForEach(filtered, id: \.self) { pkg in
                Button { selected = pkg } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "app.fill")
                            .foregroundColor(.accentBlue)
                            .frame(width: 28)
                        Text(pkg)
                            .font(.system(.subheadline, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.card)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .searchable(text: $search, prompt: "Cari paket")
        .refreshable { await load() }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Menu {
                    Button {
                        includeSystem = false
                    } label: {
                        Label("Aplikasi terpasang", systemImage: includeSystem ? "" : "checkmark")
                    }
                    Button {
                        includeSystem = true
                    } label: {
                        Label("Termasuk sistem", systemImage: includeSystem ? "checkmark" : "")
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
        }
        .task(id: includeSystem) { await load() }
        .confirmationDialog(selected ?? "", isPresented: Binding(get: { selected != nil },
                                                                 set: { if !$0 { selected = nil } }),
                            titleVisibility: .visible) {
            if let pkg = selected {
                Button("Buka") { Task { await launch(pkg) } }
                Button("Paksa berhenti") {
                    Task { await run("am force-stop \(pkg)", success: "Aplikasi dihentikan.") }
                }
                Button("Hapus data") {
                    Task { await run("pm clear \(pkg)", success: nil) }
                }
                Button("Copot pemasangan", role: .destructive) { confirmUninstall = pkg }
                Button("Batal", role: .cancel) {}
            }
        }
        .alert("Copot pemasangan?",
               isPresented: Binding(get: { confirmUninstall != nil },
                                    set: { if !$0 { confirmUninstall = nil } })) {
            Button("Batal", role: .cancel) { confirmUninstall = nil }
            Button("Copot", role: .destructive) {
                if let pkg = confirmUninstall {
                    Task {
                        await run("pm uninstall \(pkg)", success: nil)
                        await load()
                    }
                }
                confirmUninstall = nil
            }
        } message: {
            Text(confirmUninstall ?? "")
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
        let flag = includeSystem ? "" : "-3"
        do {
            let out = try await ADBClient.run(device) { c in
                try await c.shell("pm list packages \(flag)")
            }
            packages = out.split(separator: "\n")
                .map { $0.replacingOccurrences(of: "package:", with: "").trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .sorted()
            if packages.isEmpty { errorText = "Tidak ada aplikasi ditemukan." }
        } catch {
            packages = []
            errorText = error.localizedDescription
        }
        loading = false
    }

    private func run(_ command: String, success: String?) async {
        do {
            let out = try await ADBClient.run(device) { c in
                try await c.shell(command)
            }
            message = out.isEmpty ? (success ?? "Selesai.") : out
        } catch {
            message = error.localizedDescription
        }
    }

    private func launch(_ pkg: String) async {
        do {
            let result = try await ADBClient.run(device) { c -> String in
                let first = try await c.shell("monkey -p \(pkg) -c android.intent.category.LEANBACK_LAUNCHER 1")
                if first.contains("No activities found") {
                    return try await c.shell("monkey -p \(pkg) -c android.intent.category.LAUNCHER 1")
                }
                return first
            }
            if result.contains("No activities found") {
                message = "Aplikasi ini tidak punya layar peluncur."
            }
        } catch {
            message = error.localizedDescription
        }
    }
}
