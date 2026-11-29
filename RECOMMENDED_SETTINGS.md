# Recommended settings — HanniBomb / Redmi 13C Gale

Profile ini adalah rekomendasi konservatif untuk penggunaan harian, multitasking, baterai, dan kompatibilitas ROM ColorOS 15 port. Ini bukan hasil benchmark perangkat. Pada pembaruan patch ini, baseline konservatif diterapkan satu kali saat watcher pertama berjalan melalui migrasi v1; konfigurasi lama disalin terlebih dahulu ke `config.conf.pre-recommended-v1.bak`. Daftar package game kustom dan kunci konfigurasi lain dipertahankan. Perubahan pengguna setelah migrasi tidak ditimpa lagi.

## Profil harian yang disarankan

| Bagian di Manager | Rekomendasi | Alasan / catatan |
|---|---|---|
| Mode | **Hybrid** | Guard baterai/thermal dan pemilihan profil adaptif tetap tersedia. |
| Profil | **Balance+** | Satu profil terpadu untuk harian dan multitasking; Adaptive Workload dapat meminta boost Performance sementara dengan syarat tekanan CPU dan headroom terkonfirmasi. |
| Hanni Smart Auto / AI Adaptive | **ON** | Tetap berada dalam mode adaptif/shadow; tidak berarti CPU/GPU dipaksa. |
| CPU Governor Control | **ON · capability/ownership-gated** | Hanya menulis `scaling_governor` setelah governor tersedia dan lolos pemeriksaan konflik pada semua CPU policy. Tidak mengunci frekuensi minimum/maksimum. |
| GPU Adaptive | **OFF** | Tidak menulis devfreq GPU sebelum ABI/rollback Gale terverifikasi. |
| HanniMemory Controller | **OFF** | Hindari perubahan LMKD/VM/ZRAM sampai hasil perangkat dibuktikan. |
| Memory Whitelist | **OFF** | Tidak mengubah oom score proses. |
| Game Auto Detection | **ON** | Menggunakan kategori game Android; tambah paket secara manual hanya jika tidak terdeteksi. |
| Android Game Mode / HanniGO | **ON, capability-gated** | Hanya untuk game/ROM yang melaporkan dukungan PERFORMANCE dan bila tidak ada konflik. |
| Network TCP tuning | **ON · Balance** | Gunakan preset bawaan; tidak memaksakan DNS atau shaping. Pulihkan bila tidak ada manfaat terukur. |
| AI TCP saat game | **OFF awalnya** | Uji manual terlebih dahulu; aktifkan hanya jika transisi masuk/keluar game terbukti pulih benar. |
| IP diagnostics | **Dual Stack** | Mengatur diagnostik ping, bukan menonaktifkan IPv4/IPv6 sistem. |
| Private DNS | **Automatic** | Jangan memaksa DNS host tertentu tanpa alasan dan pengujian jaringan. |
| Wi-Fi scan throttle | **OFF** | Menghindari pengurangan scan aplikasi latar yang dapat memengaruhi discovery/lokasi. Kontrol sekarang tersedia di Network. |
| Auto Cache Cleaner | **OFF awalnya** | Jalankan manual bila storage benar-benar sempit. Bila diaktifkan, gunakan mulai di bawah 2 GB dan target 4 GB; pembersihan dibatasi oleh modul. |
| Touch Runtime-PM keep-awake | **OFF** | Tidak mengubah sampling rate, IRQ, register, atau sensitivitas. Aktifkan hanya setelah audit dan uji baterai. |
| Legacy Refresh Unlock | **OFF** | Belum perlu untuk profil harian. |
| HanniCoreX / Unified Core | **ON · Shadow** | Mengumpulkan/menilai kondisi, belum diberi kewenangan tuning aktif. |
| Notifikasi | **ON** | Antrean modul dapat dipantau; keberhasilan delivery saat Manager tertutup masih perlu uji perangkat. |
| Conflict Protection | **ON** | Menahan write saat pengelola lain ditemukan. |
| Boot Guard | **ON** | Pemantauan diagnostik; bukan auto-disable modul. |
| DSCP / Traffic Control | **OFF** | Hindari shaping/marking tanpa bukti bottleneck, interface, dan rollback yang teruji. |
| Display Color Scale | **1.2x manual atau OFF** | Sesuaikan berdasarkan mata; tidak meningkatkan FPS. |

Nilai konfigurasi yang menjadi referensi tersedia di `recommendations/GALE_DAILY_BALANCED.conf`. Migrasi otomatis tetap mempertahankan governor CPU, GPU Adaptive, Auto Cache, Memory Controller/Whitelist, Wi-Fi scan throttle, Touch Runtime-PM, legacy refresh unlock, DSCP, dan traffic shaping dalam keadaan OFF karena backend-nya memerlukan validasi kompatibilitas perangkat. Patch ini menerapkan nilai baseline yang aman secara otomatis sekali, dengan backup sebelum perubahan; tidak menyalin preset secara buta dan tidak mengubah daftar game kustom. Beberapa ambang AI tetap dipertahankan dari konfigurasi lama karena belum semuanya punya kontrol UI khusus.

## Profil gaming

1. Pilih Hybrid dan aktifkan Game Auto Detection.
2. Periksa game yang terdeteksi; tambahkan package secara manual bila memang terlewat.
3. Jalankan audit Android Game Mode. Biarkan HanniGO hanya bekerja bila dukungan PERFORMANCE terdeteksi dan tidak ada konflik.
4. Biarkan governor CPU, GPU Adaptive, memory controller, DSCP, dan touch tuning OFF sampai hasil audit perangkat menyatakan siap.
5. Gunakan audit Frame Pacing per game sebelum menerapkan opsi apa pun; pulihkan bila frametime/baterai memburuk.

Jangan mengejar angka FPS dengan memaksa frekuensi atau mematikan proteksi thermal.

## Profil hemat baterai

Pilih profil Battery saat diperlukan, matikan Game Auto bila tidak bermain, gunakan Private DNS Automatic dan network Balance atau pulihkan TCP bila tidak ada manfaat. Pertahankan CPU/GPU/memory/touch controls OFF. Android Battery Saver tetap menjadi kontrol sistem utama.

## Cara penerapan yang aman

- Catat nilai awal di Manager dan buat salinan `/data/adb/hannibomb/config.conf`.
- Terapkan satu pengaturan; baca status dan output setelahnya.
- Jangan aktifkan beberapa intervensi pada domain yang sama sekaligus.
- Reboot hanya setelah perubahan yang memang meminta reboot; lalu periksa status dan log.
- Jika tidak ada manfaat yang terukur, gunakan tombol Pulihkan pada fitur terkait.

## Batas validasi

Rekomendasi ini bersumber dari audit statis source dan preferensi konservatif Gale. Belum ada benchmark sebelum/sesudah, uji suhu jangka panjang, battery rundown, reboot matrix, maupun konfirmasi semua node pada perangkat fisik. Status `ON` adalah preferensi, bukan jaminan intervensi berhasil; baca status runtime dan jurnal.
