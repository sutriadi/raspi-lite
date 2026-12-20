# raspi-lite

Image SD ringan untuk **Raspberry Pi 1** (BCM2835, ARMv6, 512 MB atau 256 MB): Alpine Linux armhf,
kernel Raspberry Pi, desktop **IceWM**, Ethernet DHCP, dan alat sistem berbasis Rust
(uutils coreutils, sudo-rs, ripgrep, fd, bat, eza, helix).

Aplikasi: NetSurf, Dillo, PCManFM, MuPDF, Mousepad, GPicView, FreeRDP, xterm.

Alat kantor ringan (baris perintah, ARMv6, dari rilis isutriadi/gridcraft-lite, deckcraft-lite, wordcraft-lite):
`gridcraft-cli` (spreadsheet), `deckcraft-cli` (presentasi), `lite-docx` (DOCX ke/dari teks). Belum ada versi
berjendela. Ketik `craft-help` untuk contoh. Versi yang dipakai tercatat di `/etc/raspi-lite-release`.

> Status: prototipe. Diuji di emulator QEMU (boot sampai desktop). Belum diuji di Pi sungguhan.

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
- Pasang aplikasi: `sudo apk add <nama>`.
- **Internet dari ponsel (USB tethering):** sambungkan ponsel dengan kabel USB data, lalu nyalakan
  *USB tethering* di ponsel (Android: Pengaturan, Hotspot & tethering; iPhone: Hotspot Pribadi, lalu
  ketuk *Percayai* saat diminta). Interface baru (`usb0`, `eth1`, dst.) otomatis mendapat IP lewat
  DHCP, juga bila ponsel sudah tersambung saat boot. Cek dengan `ip addr`. Jika Ethernet juga
  tersambung, rute lewat `eth0` didahulukan. Hotspot WiFi butuh dongle WiFi USB karena Pi 1 tidak
  punya WiFi bawaan.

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
