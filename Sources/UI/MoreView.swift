import SwiftUI

struct MoreView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Cara menghubungkan TV") {
                    step("1", "Aktifkan Opsi Pengembang: Pengaturan › Preferensi Perangkat › Tentang › tekan \"Build\" 7 kali.")
                    step("2", "Di Opsi Pengembang, aktifkan USB debugging dan Network debugging (ADB over network).")
                    step("3", "Catat alamat IP TV di Pengaturan › Jaringan, lalu tambahkan di tab Perangkat (port 5555).")
                    step("4", "Saat pertama terhubung, TV menampilkan dialog \"Izinkan debugging\". Centang \"Selalu izinkan\" lalu pilih Izinkan.")
                }
                .listRowBackground(Color.card)

                Section("Batasan") {
                    Text("Aplikasi ini memakai ADB lewat TCP biasa (port 5555). Fitur Wireless debugging Android 11+ yang memakai kode pairing dan port acak belum didukung. Jika TV kamu hanya punya opsi itu, aktifkan port 5555 sekali lewat komputer: adb tcpip 5555.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Text("HP dan TV harus berada di jaringan WiFi yang sama. Saat pertama membuka aplikasi, izinkan akses Jaringan Lokal.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .listRowBackground(Color.card)

                Section("Tentang") {
                    HStack {
                        Text("TV Debug")
                        Spacer()
                        Text("1.0").foregroundColor(.secondary)
                    }
                    Text("Kunci ADB dibuat di HP ini dan disimpan di Keychain. Tidak ada data yang dikirim ke server mana pun.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .listRowBackground(Color.card)
            }
            .scrollContentBackground(.hidden)
            .background(Color.bg.ignoresSafeArea())
            .navigationTitle("Lainnya")
        }
    }

    private func step(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.footnote.weight(.bold))
                .frame(width: 24, height: 24)
                .background(Color.accentBlue.opacity(0.25), in: Circle())
            Text(text).font(.subheadline)
        }
        .padding(.vertical, 2)
    }
}
