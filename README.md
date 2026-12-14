# Penagihan Iuran Sampah — Flutter Native

Aplikasi Android Flutter murni untuk BUMDes Pundung Wangi, Desa Kepundungan.
Aplikasi ini tidak menggunakan WebView, HTML, JavaScript, Tailwind, atau CDN.

## Fitur
- Login petugas dan konfigurasi wilayah Dusun/RW pada perangkat.
- Database awal 318 pelanggan dari tiga dusun.
- Daftar tagihan, pencarian, dan status pembayaran.
- Pembayaran dengan pilihan bulan Januari–Desember pada tahun yang dipilih.
- Bisa memilih satu atau beberapa bulan sekaligus; bulan yang sudah lunas tidak ditampilkan.
- Koreksi/pembatalan pembayaran dengan alasan wajib dan catatan audit koreksi.
- Metode tunai dan QRIS/transfer.
- Tambah dan edit data pelanggan.
- Nonaktifkan/aktifkan kembali pelanggan tanpa menghapus riwayat.
- Hapus pelanggan dari daftar dengan konfirmasi PIN admin; riwayat transaksi tetap disimpan.
- Impor pelanggan melalui file CSV (ID, Nama, RT, RW wajib; Alamat dan Telepon opsional).
- Penghentian layanan pelanggan dengan PIN admin.
- Rekap penerimaan, fee petugas, setoran bersih, tunggakan, dan jurnal.
- Rekap daftar pelanggan yang sudah dan belum membayar.
- PDF berisi daftar lunas/belum lunas, ringkasan jurnal, identitas petugas, ID laporan, dan QR Code ringkasan digital.
- Penyimpanan lokal menggunakan SharedPreferences.

## Akun awal
- Username: `petugas`
- Password: `123456`
- PIN sekuriti/reset dan berhenti layanan: `admin123`

Ganti kredensial setelah konfigurasi awal. PIN yang tertanam pada aplikasi bukan pengganti autentikasi server.

## Struktur
- `lib/main.dart`: seluruh UI dan logika Flutter.
- `assets/customers.json`: database awal 318 pelanggan.
- `assets/app_logo.png`: logo dan ikon aplikasi.
- `.github/workflows/build.yml`: build APK otomatis melalui GitHub Actions.

## Build lokal
```bash
flutter pub get
dart run flutter_launcher_icons
flutter analyze
flutter build apk --release
```

APK berada di `build/app/outputs/flutter-apk/app-release.apk`.

## Build GitHub
Unggah seluruh isi folder proyek ke repository GitHub, pastikan branch bernama `main`, lalu buka tab **Actions**. Workflow akan berjalan saat ada push atau dapat dijalankan manual. APK tersedia pada bagian **Artifacts** dari workflow yang selesai.

## Catatan data
Data transaksi disimpan lokal pada perangkat. Versi ini belum menyinkronkan data antarperangkat/server. Ekspor/cadangan JSON di menu pengaturan menampilkan data yang dapat disalin; simpan cadangan di tempat aman.

## Pembaruan 2.2.0
- Pemilihan bulan pembayaran Januari–Desember.
- Tombol koreksi/batalkan pembayaran dengan alasan wajib.
- Riwayat koreksi disimpan pada perangkat dan masuk cadangan JSON.
- Rekap serta PDF memisahkan daftar sudah membayar dan belum membayar.
- PDF dilengkapi ID laporan, nama petugas, dan QR Code berisi ringkasan laporan.


## Pembaruan tampilan 2.2.0

- Teks menggunakan jarak baris yang lebih nyaman dibaca.
- Pilihan bulan pembayaran memakai checkbox di sisi kiri dengan ruang teks yang lebih lega.
- Kartu pelanggan menempatkan tombol aksi secara vertikal agar tidak mendesak nama pelanggan.
- Kartu ringkasan dan baris rekap dibuat bertumpuk agar label panjang tidak bertabrakan dengan nominal.
- Daftar lunas dan belum bayar diberi ruang vertikal lebih lega.


## Pembaruan versi 2.3.0
- Bulan yang dibayar sebelum bulan berjalan pada kalender perangkat diklasifikasikan sebagai pelunasan piutang.
- Penerimaan pembayaran dicatat berdasarkan bulan saat uang diterima di perangkat.
- Menu profil dan pengubahan wilayah di halaman Pengaturan dihapus; konfigurasi akun/wilayah hanya melalui reset dari halaman login.
- Pembatalan pembayaran langsung menghapus status pembayaran yang dipilih tanpa alasan dan tanpa membuat transaksi pembatalan.


## Format impor CSV
Gunakan baris pertama sebagai judul kolom. Kolom wajib: `ID`, `Nama`, `RT`, `RW`. Kolom opsional: `Alamat`, `Telp`. File boleh memakai pemisah koma atau titik koma. Impor hanya menerima RW yang sudah menjadi wilayah tugas petugas; ID duplikat dilewati dan data pelanggan lama tidak ditimpa.
