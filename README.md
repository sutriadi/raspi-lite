# Ruztpi OS

Sistem operasi desktop ringan untuk **Raspberry Pi 1**: Alpine Linux armhf dengan Ruztpi Desktop dan
aplikasinya, yang ditulis dengan Rust dan dibuat untuk komputer 700 MHz dengan RAM 512 MB.

> Status: beta. Setiap image diuji di emulator QEMU sampai desktop muncul. v0.3.0-beta3 sudah dipakai di Raspberry Pi 1
> sungguhan tanpa masalah berarti.

Ruztpi OS bukan proyek resmi Raspberry Pi dan tidak berafiliasi dengannya. Raspberry Pi adalah merek dagang
Raspberry Pi Ltd.

## Model yang didukung

| Model | Status |
|---|---|
| Raspberry Pi 1 B dan B+ (512 MB) | Sasaran utama |
| Raspberry Pi 1 A dan A+, Zero, Zero W | Prosesornya sama (BCM2835), belum diuji. WiFi bawaan Zero W belum didukung. |
| Raspberry Pi 2 dan yang lebih baru | Tidak didukung |

## Isi

- **Desktop:** Ruztpi Desktop (`rdesk`), taskbar sekaligus pengatur jendela. IceWM hanya cadangan bila rdesk gagal.
- **Aplikasi Ruztpi:** File Manager, Browser, Text Editor, Terminal, Control Panel, APK Manager, Task Manager, Disk,
  Picture Viewer, Paint, PDF, Player, Calculator, Clock, Solitaire, Blocks, Marberry, Mail, Typing, Berbagi, Arena, dan Scanner. Seri ArtCraft (WordCraft, GridCraft, DeckCraft) dipasang terpisah.
- **Terminal:** nano, Midnight Commander (`mc`), helix, htop, bottom, ripgrep, fd, bat, eza, uutils coreutils, sudo-rs.
- **Lainnya:** FreeRDP (remote desktop), dan fastfetch berlogo Ruztpi untuk ringkasan sistem: ketik `neofetch` atau `rfetch`.

## Memakai image

Unduh dari halaman [Releases](../../releases): `ruztpi-os-pi1-vX.Y.Z.img.gz` dan `SHA256SUMS`.
Kartu SD minimal 2 GB, disarankan 8 GB atau lebih dan kelas 10. Ganti `/dev/sdX` dengan perangkat kartu SD Anda;
perintah ini menimpa seluruh isinya.

```sh
sha256sum -c SHA256SUMS
gunzip -c ruztpi-os-pi1-vX.Y.Z.img.gz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
```

- **Boot pertama** menampilkan layar sambutan untuk nama, kata sandi baru pengguna `pi`, zona waktu, dan tata letak
  papan ketik. Kata sandi bawaannya `ruztpi`; kosongkan kata sandi baru untuk tetap memakainya. Sesudahnya
  `pi` masuk otomatis ke desktop, dan ruang kartu dibagi sendiri: 4 GB untuk sistem, sisanya untuk partisi Data.
- Akun `root` **terkunci**. Untuk administrator: `sudo -i` atau `sudo <perintah>`.
- **SSH mati** secara bawaan. Menyalakan: `sudo rc-update add dropbear && sudo rc-service dropbear start`, lalu
  `ssh pi@<alamat-ip>`. Menyalin berkas: `scp berkas.txt pi@<alamat-ip>:/home/pi/`.
- **Memperbarui:** `sudo apk update && sudo apk upgrade`. Aplikasi Ruztpi datang dari
  [apkrepo.sutriadi.com](https://apkrepo.sutriadi.com), yang sudah terdaftar beserta kuncinya.
- **Mematikan:** menu Start, *Keluar*. Mematikan dan memulai ulang tidak meminta kata sandi.
- **Flashdisk dan hard disk USB** (FAT32/vfat, exFAT, NTFS, ext2/3/4) terpasang otomatis di `/media/<label>` saat
  dicolok atau saat boot, tanpa membuka jendela apa pun. Buka lewat Ruztpi File Manager di folder `/media`.
- **Sebelum mencabut flashdisk**, lepaskan lewat Ruztpi Disk, atau ketik `lepas-flashdisk` di terminal untuk melepas
  semuanya sekaligus dan tunggu tulisan *AMAN DICABUT*.
- Flashdisk ext2/3/4 memakai izin berkas di dalamnya, jadi untuk menulis mungkin perlu `sudo`.
- Partisi NTFS yang tidak ditutup bersih oleh Windows (misalnya karena *Fast Startup*) terpasang hanya-baca. Matikan
  Windows sepenuhnya, atau eject lalu jalankan `sudo ntfsfix -d /dev/sda1` bila datanya sudah dicadangkan.
- **Internet dari ponsel (USB tethering):** sambungkan ponsel dengan kabel USB data, lalu nyalakan
  *USB tethering* di ponsel (Android: Pengaturan, Hotspot & tethering). Interface baru (`usb0`, `eth1`, dst.) otomatis mendapat IP lewat
  DHCP, juga bila ponsel sudah tersambung saat boot. Cek dengan `ip addr`. Jika Ethernet juga
  tersambung, rute lewat `eth0` didahulukan. Hotspot WiFi butuh dongle WiFi USB karena Pi 1 tidak
  punya WiFi bawaan. iPhone belum didukung (pairing butuh `usbmuxd`).
  Jika `ip addr` tidak menampilkan IP, jalankan `dmesg | tail -30` dan `ip link`: ponsel harus muncul sebagai
  `usb0` dengan driver `rndis_host`; coba `sudo udhcpc -i usb0` untuk meminta IP manual. Pi 1 hanya menyediakan arus
  USB yang kecil; bila keyboard/mouse atau Pi restart saat banyak perangkat tersambung, pakai hub USB berdaya sendiri.
- **Log sistem** disimpan di memori supaya kartu SD awet; baca dengan `logread`. Isinya hilang setelah boot ulang.
  Pengaturannya di `/etc/conf.d/syslog`.
- `/boot/usercfg.txt` berisi pengaturan GPU dan overclock.
- Pesan boot ada di layar ketiga: Ctrl+Alt+F3.

## Partisi Data

Pada kartu yang menyisakan sedikitnya 512 MB setelah partisi sistem (praktis 8 GB ke atas), boot pertama membuat
partisi ketiga, **RUZTPI-DATA** (exFAT), yang terpasang di `/home/pi/Data`. Folder Dokumen, Gambar, Media, Video, dan
Unduhan di `/home/pi` mengarah ke sana. Boot pertama menaruh beberapa berkas contoh di dalamnya, tanpa menimpa berkas yang
sudah ada. Folder `Musik` dari beta3 dan beta4 diganti namanya menjadi `Media`, beserta isinya. Kartu yang lebih kecil dipakai seluruhnya untuk sistem.

- **Di Windows**, colokkan kartu SD ke card reader: partisi Data muncul sebagai drive biasa. Windows mungkin menawarkan
  memformat partisi sistem (ext4) yang tidak dikenalnya; pilih *Cancel*.
- **Matikan Pi lewat menu** sebelum mencabut kartu. Bila listrik putus, Data diperiksa otomatis saat boot berikutnya.
- **`apk upgrade`** tidak menyentuh Data.
- **Menulis ulang image** ke kartu yang sama juga mempertahankan Data: boot pertama mengenali partisi lama di tempatnya
  dan memakainya lagi tanpa memformat. Aplikasi dan pengaturan di partisi sistem tetap hilang. Tetap cadangkan dulu,
  karena memformat kartu atau menulis OS lain bisa menghapus Data. Image sebelum v0.3.0-beta3 belum punya partisi Data.
- Bila di tempat Data ada data lain yang tidak dikenali, tidak ada yang diformat, dan penjelasannya ditulis di
  `/home/pi/BACA-Partisi-Data.txt`.

Pengaturannya ada di `/usr/local/sbin/ruztpi-data`. `DATA_START` di berkas itu tidak boleh berubah antarversi.

## Menjalankan sistem dari card reader USB atau flashdisk

Pi 1 tidak bisa boot langsung dari USB: firmware-nya hanya membaca slot SD. Tetapi kartu di slot cukup dipakai
untuk memulai, lalu sistem dan Data berjalan dari drive USB. Berguna bila slot SD sering bermasalah.
Membutuhkan image yang lebih baru dari v0.3.0-beta7.

1. Tulis image yang sama ke dua media: kartu SD, dan kartu (di card reader USB) atau flashdisk.
2. Di komputer, buka partisi `PI1BOOT` pada **kartu SD**, lalu di `cmdline.txt` ganti
   `root=LABEL=pi1root` menjadi `root=/dev/sda2`.
3. Pasang kartu SD di slot, pasang drive USB, lalu nyalakan. Layar sambutan muncul seperti biasa.

Kartu SD tetap harus terpasang, karena kernel dibaca dari sana dan pembaruan kernel ditulis ke sana. Selama
boot, pasang hanya satu drive penyimpanan USB; drive lain bisa dipasang sesudah desktop muncul.

## Melaporkan bug

Buka [Issues](../../issues/new) dan sertakan model Pi, isi `/etc/ruztpi-os-release`, langkah sampai masalahnya
terjadi, dan bila ada, keluaran `logread | tail -50` serta `/tmp/xorg-pi.log`.

## Membuat rilis

Semua build dan rilis lewat GitHub Actions, tidak perlu mesin lokal.

- **Build** ([build-image.yml](.github/workflows/build-image.yml)): jalan otomatis pada perubahan
  `build.sh`, `os.conf`, `splash/`, `boot/`, `overlay/` atau `ci/`, dan bisa dijalankan manual. Membangun image di runner,
  memeriksa isinya (`ci/verify-rootfs.sh`), mem-boot-nya di QEMU sampai splash, layar kata sandi, dan desktop muncul (`ci/smoke-boot.sh`).
- **Rilis** ([release.yml](.github/workflows/release.yml)): tab Actions, pilih *Release*, *Run workflow*,
  isi versi seperti `v0.3.0`. Workflow membangun dan memeriksa image, membuat tag, lalu
  membuat GitHub Release berisi `ruztpi-os-pi1-vX.Y.Z.img.gz`, `SHA256SUMS` dan `packages-vX.Y.Z.txt` (versi
  tepat semua paket). Mendorong tag berawalan `v` juga memicunya.

- **Situs** ([pages.yml](.github/workflows/pages.yml)): menerbitkan `site/` ke https://ruztpios.sutriadi.com. Hanya
  jalan bila dimulai dari tab Actions; versi, ukuran, dan checksum di halaman diambil dari rilis yang dipilih.
  `site/browser/rbrowse-proxy.txt` adalah salinan utuh `worker/src/index.js` dari repo Ruztpi Browser; salin ulang bila
  berkas itu berubah.

## Membangun sendiri

Butuh root, Rust, `qemu-user-static` dengan binfmt ARM, `dosfstools`, `mtools`, `e2fsprogs`, `fdisk`:

```sh
rustup target add arm-unknown-linux-musleabihf
CARGO_TARGET_ARM_UNKNOWN_LINUX_MUSLEABIHF_LINKER=rust-lld RUSTFLAGS="-C target-cpu=arm1176jzf-s" \
  cargo build --locked --release --target arm-unknown-linux-musleabihf --manifest-path splash/Cargo.toml
sudo ./build.sh ruztpi-os.img
```

Nama OS hanya ditulis di `os.conf`; setelah mengubahnya, jalankan `python3 splash/buat-splash.py` untuk
menggambar ulang splash. Isi image diatur oleh `build.sh` (daftar paket), `boot/` (konfigurasi firmware Pi dan cmdline) dan
`overlay/` (berkas yang disalin ke root filesystem). Versi Alpine: `ALPINE_VER` (bawaan 3.25).
Image tidak persis bisa diproduksi ulang bit demi bit karena indeks paket Alpine terus bergerak;
`packages-vX.Y.Z.txt` di tiap rilis mencatat versi yang dipakai.
