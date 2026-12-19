import SwiftUI

struct DevicesView: View {
    @EnvironmentObject var store: DeviceStore
    @EnvironmentObject var session: Session
    @State private var showAdd = false
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    if store.devices.isEmpty {
                        EmptyState(systemImage: "tv",
                                   title: "Belum ada perangkat",
                                   message: "Tekan + untuk menambahkan Android TV lewat alamat IP.")
                            .padding(.top, 60)
                    }
                    ForEach(store.devices) { device in
                        NavigationLink(value: device.id) {
                            DeviceRow(device: device,
                                      status: store.status(of: device),
                                      selected: session.selectedID == device.id)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .background(Color.bg.ignoresSafeArea())
            .navigationTitle("Perangkat")
            .navigationDestination(for: UUID.self) { id in
                DeviceDetailView(deviceID: id)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showAdd) { AddDeviceView() }
            .refreshable { await store.refreshAll() }
            .task {
                guard !didLoad else { return }
                didLoad = true
                if session.selectedID == nil { session.selectedID = store.devices.first?.id }
                await store.refreshAll()
            }
        }
    }
}

struct DeviceRow: View {
    let device: Device
    let status: DeviceStatus
    let selected: Bool

    private var subtitle: String {
        let detail = [device.manufacturer, device.model].filter { !$0.isEmpty }.joined(separator: " ")
        return detail.isEmpty ? "\(device.host):\(device.port)" : "\(detail) · \(device.host)"
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "tv")
                .font(.title2)
                .foregroundColor(.accentBlue)
                .frame(width: 52, height: 52)
                .background(Color.accentBlue.opacity(0.16),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(device.name).font(.headline).lineLimit(1)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if status == .checking {
                ProgressView()
            } else {
                Circle()
                    .fill(status == .online ? Color.okGreen : (status == .offline ? Color.danger : Color.gray))
                    .frame(width: 12, height: 12)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.secondary)
        }
        .card()
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(selected ? Color.accentBlue.opacity(0.7) : Color.clear, lineWidth: 1.5)
        )
    }
}

struct AddDeviceView: View {
    @EnvironmentObject var store: DeviceStore
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var host = ""
    @State private var port = "5555"

    private var portValue: Int? {
        guard let p = Int(port), (1...65535).contains(p) else { return nil }
        return p
    }

    private var canSave: Bool {
        !host.trimmingCharacters(in: .whitespaces).isEmpty && portValue != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Perangkat") {
                    TextField("Nama (opsional)", text: $name)
                    TextField("Alamat IP, mis. 192.168.1.2", text: $host)
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    TextField("Port", text: $port)
                        .keyboardType(.numberPad)
                }
                Section {
                    Text("Di TV: Pengaturan › Preferensi Perangkat › Opsi Pengembang › aktifkan USB debugging dan Network debugging. IP TV ada di Pengaturan › Jaringan. HP dan TV harus berada di WiFi yang sama.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.bg.ignoresSafeArea())
            .navigationTitle("Tambah Perangkat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        let cleanHost = host.trimmingCharacters(in: .whitespaces)
                        let cleanName = name.trimmingCharacters(in: .whitespaces)
                        let device = Device(name: cleanName.isEmpty ? cleanHost : cleanName,
                                            host: cleanHost,
                                            port: portValue ?? 5555)
                        store.add(device)
                        session.selectedID = device.id
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
