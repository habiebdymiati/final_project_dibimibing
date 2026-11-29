# Diagram proses

Sumber diagram proses (Mermaid) untuk `README.md` dan dokumen resume. Render ulang setelah mengubah `.mmd`:

```bash
docker run --rm -u "$(id -u)" -v "$PWD/docs":/data minlag/mermaid-cli \
  -i /data/diagrams/<nama>.mmd -o /data/img/<nama>.png \
  -p /data/diagrams/puppeteer.json -c /data/diagrams/proses-config.json -s 2 -b white
```

`erd-silver.png` dan `erd-gold.png` berbentuk horizontal 16:9 (3840×2160, siap dipakai di slide); versi vektornya
`docs/img/erd-silver.svg` dan `docs/img/erd-gold.svg`. Tata letak otomatis Mermaid hanya menghasilkan gambar tegak, jadi
posisi tabelnya ditetapkan tangan oleh `scripts/catalogue/gen_erd_horizontal.py` (lokal), yang membaca kolom, tipe, dan
tanda PK/FK dari `erd-silver.mmd` / `erd-gold.mmd` yang setara. PNG dibuat dari SVG lewat tangkapan layar browser
1920×1080 berskala 2. Versi tegak masih bisa dirender langsung dari `.mmd` dengan tema bawaan Mermaid:

```bash
docker run --rm -u "$(id -u)" -v "$PWD/docs":/data minlag/mermaid-cli \
  -i /data/diagrams/erd-silver.mmd -o /data/img/erd-silver-tegak.png \
  -p /data/diagrams/puppeteer.json -s 2 -b white
```

Kolom pada kedua berkas diambil dari database yang berjalan (29 November 2026): `erd-silver.mmd` memuat 18 tabel
`silver_angkasabiru` (hanya field yang dibaca gold) tanpa empat kolom teknis `dwh_*` (struktur sama di ketiga perusahaan), `erd-gold.mmd` memuat
13 tabel schema `gold` dengan relasi sesuai uji relasi di `dbt/models/gold/_gold.yml`. Bila kolom model berubah,
sunting `.mmd`-nya lalu render ulang. `silver-sederhana.mmd` adalah versi tanpa atribut (hanya relasi).
