# raspi-lite

Image SD ringan untuk **Raspberry Pi 1** (BCM2835, ARMv6, 512 MB atau 256 MB): Alpine Linux armhf,
kernel Raspberry Pi, desktop **IceWM**, Ethernet DHCP, dan alat sistem berbasis Rust
(uutils coreutils, sudo-rs, ripgrep, fd, bat, eza, helix).

Aplikasi bawaan: PCManFM (berkas), MuPDF (PDF), Mousepad (editor teks), FreeRDP (remote desktop), xterm, htop,
nano dan Midnight Commander (`mc`) di terminal.
Browser, penampil gambar, dan alat kantor sengaja tidak disertakan agar image tetap kecil; pasang sendiri
sesuai kebutuhan, misalnya `sudo apk add netsurf` (butuh internet, lihat USB tethering di bawah).

> Status: prototipe. Diuji di emulator QEMU (boot sampai desktop, SSH, DHCP tethering). Pengguna sudah mencoba
> v0.2.0 di Pi sungguhan (keyboard/mouse wireless dan deteksi ponsel Android sebagai `usb0` berfungsi); rilis
> berikutnya masih perlu diuji di Pi.

## Pilih rilis

| Rilis | Catatan |
|---|---|
| `v0.2.2-rc2` (pra-rilis) | Seperti rc1, ditambah Shutdown dan Reboot dari menu IceWM yang berfungsi, dan repo paket `apkrepo.sutriadi.com`. **Rilis yang disarankan untuk dicoba.** |
| `v0.2.2-rc1` (pra-rilis) | SSH, DHCP otomatis untuk USB tethering Android, tanpa browser/penampil gambar/alat Craft. Shutdown dan Reboot dari menu IceWM tidak berfungsi. |
| `v0.2.1` | Menambah tethering otomatis dan paket iPhone (`usbmuxd`). **Ada laporan keyboard/mouse wireless USB tidak berfungsi dan Pi restart saat dongle kedua dicolok** (Pi 1 dengan dongle Android + keyboard); penyebabnya diduga paket iPhone. Hindari. |
| `v0.2.0` | Aplikasi office dan Python dihapus, alat Craft ditambahkan. Keyboard/mouse berfungsi; tethering belum otomatis (butuh `sudo ip link set usb0 up; sudo udhcpc -i usb0`). |
| `v0.1.x` | Rilis awal dengan AbiWord dan Gnumeric. |

## Memakai image

Unduh dari halaman [Releases](../../releases): `raspi-lite-pi1-vX.Y.Z.img.gz` dan `SHA256SUMS`.
Kartu SD minimal 2 GB (sebaiknya kelas 10). Ganti `/dev/sdX` dengan perangkat kartu SD Anda;
perintah ini menimpa seluruh isinya.

```sh
sha256sum -c SHA256SUMS
gunzip -c raspi-lite-pi1-vX.Y.Z.img.gz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
```

- Login otomatis sebagai `pi`, password awal `raspberry`. Segera ganti dengan `passwd`.
- Akun `root` **terkunci**. Untuk administrator: `sudo -i` atau `sudo <perintah>` (sudo-rs, grup `wheel`).
- Partisi root membesar sendiri sampai penuh kartu pada boot pertama.
- `/boot/usercfg.txt` berisi pengaturan GPU/overclock (`gpu_mem=48` sudah diset).
- **SSH** (dropbear) aktif sejak boot: `ssh pi@<alamat-ip>` (login root dimatikan; pakai `sudo`). Kunci host dibuat
  di Pi pada boot pertama, jadi boot pertama bisa memakan beberapa menit sebelum SSH siap, dan tiap kartu SD
  punya kunci sendiri. Password awal `raspberry` berlaku juga untuk SSH: **segera ganti dengan `passwd`**
  bila Pi tersambung ke jaringan yang tidak sepenuhnya Anda percaya.
- **Mematikan atau memulai ulang:** menu IceWM, *Logout...*, lalu *Shutdown* atau *Reboot*, dan klik *OK*. Perintah
  itu (`sudo poweroff`, `sudo reboot`) dan eject flashdisk tidak meminta password.
- **Flashdisk dan hard disk USB** (FAT32/vfat, exFAT, NTFS, ext2/3/4) terpasang otomatis di `/media/<label>` saat
  dicolok atau saat boot, tanpa membuka jendela apa pun. Buka lewat bookmark *Flashdisk* di PCManFM, atau `mc /media`.
- **Eject flashdisk:** sebelum mencabut, pilih *Lepas flashdisk (eject)* di menu IceWM (atau ketik `lepas-flashdisk`)
  dan tunggu tulisan *AMAN DICABUT*. Semua disk USB dilepas sekaligus; colok ulang untuk memasangnya lagi.
  Bila tertulis *MASIH DIPAKAI*, tutup program yang disebut lalu ulangi.
- Flashdisk ext2/3/4 memakai izin berkas di dalamnya, jadi untuk menulis mungkin perlu `sudo`.
- Partisi NTFS yang tidak ditutup bersih oleh Windows (misalnya karena *Fast Startup*) terpasang hanya-baca. Matikan
  Windows sepenuhnya, atau eject lalu jalankan `sudo ntfsfix -d /dev/sda1` bila datanya sudah dicadangkan.
- **Menjalankan program lewat nama:** menu IceWM, *Run...* (atau Alt+F2), ketik nama programnya lalu Enter; Esc untuk batal.
- Salin dari xterm: blok teks dengan mouse (otomatis tersalin), lalu tempel di Mousepad dengan Ctrl+V; di xterm
  tempel dengan klik tombol tengah atau Shift+Insert.
- Pasang aplikasi: `sudo apk add <nama>`. Repo paket sendiri [apkrepo.sutriadi.com](https://apkrepo.sutriadi.com)
  (`rfm`, `rpad`, `rsol`; Alpine 3.25 armhf) sudah terdaftar di `/etc/apk/repositories` beserta kuncinya;
  jalankan `sudo apk update` lalu `sudo apk add rfm`.
- **Internet dari ponsel (USB tethering):** sambungkan ponsel dengan kabel USB data, lalu nyalakan
  *USB tethering* di ponsel (Android: Pengaturan, Hotspot & tethering). Interface baru (`usb0`, `eth1`, dst.) otomatis mendapat IP lewat
  DHCP, juga bila ponsel sudah tersambung saat boot. Cek dengan `ip addr`. Jika Ethernet juga
  tersambung, rute lewat `eth0` didahulukan. Hotspot WiFi butuh dongle WiFi USB karena Pi 1 tidak
  punya WiFi bawaan. iPhone belum didukung (pairing butuh `usbmuxd`, yang dihapus di v0.2.2).
  Jika `ip addr` tidak menampilkan IP, jalankan `dmesg | tail -30` dan `ip link`: ponsel harus muncul sebagai
  `usb0` dengan driver `rndis_host`; coba `sudo udhcpc -i usb0` untuk meminta IP manual. Pi 1 hanya menyediakan arus
  USB yang kecil; bila keyboard/mouse atau Pi restart saat banyak perangkat tersambung, pakai hub USB berdaya sendiri.

## Membuat rilis

Semua build dan rilis lewat GitHub Actions, tidak perlu mesin lokal.

- **Build** ([build-image.yml](.github/workflows/build-image.yml)): jalan otomatis pada perubahan
  `build.sh`, `boot/`, `overlay/` atau `ci/`, dan bisa dijalankan manual. Membangun image di runner,
  memeriksa isinya (`ci/verify-rootfs.sh`), mem-boot-nya sekali di QEMU (`ci/smoke-boot.sh`), lalu
  mengunggah image sebagai artefak.
- **Rilis** ([release.yml](.github/workflows/release.yml)): tab Actions, pilih *Release*, *Run workflow*,
  isi versi seperti `v0.1.0`. Workflow membangun dan memeriksa image, membuat tag, lalu
  membuat GitHub Release berisi `raspi-lite-pi1-vX.Y.Z.img.gz`, `SHA256SUMS` dan `packages-vX.Y.Z.txt` (versi
  tepat semua paket). Mendorong tag berawalan `v` juga memicunya.

## Membangun sendiri

Butuh root, `qemu-user-static` dengan binfmt ARM, `dosfstools`, `mtools`, `e2fsprogs`, `fdisk`:

```sh
sudo ./build.sh raspi-lite.img
```

Isi image diatur oleh `build.sh` (daftar paket), `boot/` (konfigurasi firmware Pi dan cmdline) dan
`overlay/` (berkas yang disalin ke root filesystem). Versi Alpine: `ALPINE_VER` (bawaan 3.25).
Image tidak persis bisa diproduksi ulang bit demi bit karena indeks paket Alpine terus bergerak;
`packages-vX.Y.Z.txt` di tiap rilis mencatat versi yang dipakai.
