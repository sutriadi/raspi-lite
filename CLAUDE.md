# Ruztpi OS

## Isi image

Semua aplikasi Ruztpi di apkrepo ikut terpasang di image, **kecuali seri ArtCraft**
(`ruztpi-wordcraft`, `ruztpi-gridcraft`, `ruztpi-deckcraft`) yang dipasang terpisah lewat APK Manager.
Berlaku untuk setiap rilis dan pembaruan.

Sebelum merilis, cocokkan daftar paket apkrepo dengan `PKGS_RUZTPI` di `build.sh`. Aplikasi baru
ditambahkan ke sana, ke `ci/verify-rootfs.sh`, ke README, dan ke daftar aplikasi di `site/index.html`
(beserta jumlahnya). Situs diterbitkan setelah image yang memuat aplikasi itu dirilis.
