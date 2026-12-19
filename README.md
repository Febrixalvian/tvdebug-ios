# TV Debug (iOS 16+)

Aplikasi iPhone/iPad untuk mengelola Android TV lewat ADB di jaringan WiFi: install APK, tetap terjaga, restart, jelajah file, kelola aplikasi, remote, dan shell.

Dibuat dengan Swift + SwiftUI. Protokol ADB (koneksi TCP, autentikasi RSA, shell, sync/push) ditulis langsung di `Sources/ADB`, jadi tidak butuh library pihak ketiga.

## Struktur

```
project.yml                  konfigurasi XcodeGen (membuat TVDebug.xcodeproj)
Sources/
  TVDebugApp.swift           entry point, tab bar
  ADB/ADBKey.swift           kunci RSA di Keychain, tanda tangan AUTH, format kunci publik Android
  ADB/ADBConnection.swift    protokol ADB: CNXN/AUTH/OPEN/WRTE, shell, push file
  Models/Device.swift        model perangkat, penyimpanan, ADBClient
  UI/                        layar Perangkat, Detail, File, Aplikasi, Alat, Lainnya
.github/workflows/build-ipa.yml   build IPA tanpa tanda tangan di GitHub Actions
```

## Cara mendapatkan IPA

IPA hanya bisa dibuat di macOS dengan Xcode. Ada dua jalur.

### A. Tanpa Mac: GitHub Actions

1. Buat repository GitHub baru (boleh private), unggah seluruh isi folder ini.
2. Buka tab **Actions** › **Build IPA** › **Run workflow**.
3. Setelah selesai, unduh artifact **TVDebug-ipa** (berisi `TVDebug.ipa`).
4. IPA ini belum bertanda tangan. Pasang ke iPhone lewat **AltStore** atau **Sideloadly** dengan Apple ID kamu (akun gratis: berlaku 7 hari, lalu pasang ulang).

### B. Dengan Mac

```
brew install xcodegen
xcodegen generate
open TVDebug.xcodeproj
```

Pilih Team di Signing & Capabilities, hubungkan iPhone, lalu Run. Untuk IPA: Product › Archive › Distribute App › Ad Hoc / Development.

## Menyiapkan TV

1. Aktifkan Opsi Pengembang (Pengaturan › Preferensi Perangkat › Tentang › tekan Build 7 kali).
2. Aktifkan USB debugging dan Network debugging.
3. Catat IP TV, tambahkan di tab Perangkat dengan port 5555.
4. Saat pertama terhubung, setujui dialog debugging di layar TV (centang "Selalu izinkan").

## Batasan yang perlu diketahui

- Hanya mendukung ADB TCP biasa (port 5555). **Wireless debugging Android 11+** (kode pairing, port acak, TLS) belum didukung. Jika TV hanya punya opsi itu, aktifkan port 5555 sekali dari komputer: `adb tcpip 5555`.
- Kode belum pernah dikompilasi atau diuji di perangkat nyata saat ditulis. Kemungkinan ada error build kecil atau perilaku yang perlu disesuaikan dengan TV tertentu.
- Install APK memakai `pm install -r`. APK yang sangat besar (split/AAB) tidak didukung.
