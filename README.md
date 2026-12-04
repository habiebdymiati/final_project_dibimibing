# Angkasa Biru Data Harmonization — HRIS tiga perusahaan, LMS, dan TMS

Pipeline multi-sumber: menarik data pegawai PT Angkasa Biru (API HRIS AB), PT Angkasa Biru Retail (API HRIS ABR), dan PT Angkasa Biru Destination (API HRIS ABD), ditambah dua sistem grup — Angkasa Biru LMS (learning agility) dan Angkasa Biru TMS (aspirasi karier) —, mengarsipkannya apa adanya di MinIO, memuatnya ke Postgres DWH,
mentransformasikannya ke layer silver per perusahaan, lalu menggabungkannya menjadi star schema gold
yang dibaca dashboard Metabase. Seluruhnya berjalan di Docker dan diorkestrasi Airflow.


## 1. Gambaran sistem

### Tech stack

![Tech stack: lima mock API FastAPI → konektor Python → MinIO → PostgreSQL DWH + dbt → PostgreSQL Data Hub (gold) → Metabase, diorkestrasi Airflow di Docker Compose](docs/img/architecture.svg)


![Alur data dari API ke MinIO, Postgres DWH, Postgres Data Hub, sampai Metabase](docs/img/proses-1-alur-data.png)

Label pada panah adalah nama task Airflow yang mengerjakannya. Kotak bergaris putus-putus tidak masuk git.

### Layanan

| Layanan | Alamat | Fungsi |
|---|---|---|
| Airflow | http://localhost:8080 (`AIRFLOW_ADMIN_*` di `.env`) | Menjadwalkan dan menjalankan pipeline (harian 07.00 WIB) |
| MinIO | konsol http://localhost:9001, API port 9000 | Arsip JSON mentah; satu-satunya sumber muat ke Postgres |
| Postgres DWH | `localhost:5433`, db `angkasabiru_dwh`, user `dwh` | Layer raw, raw_table, reference, seed, registry, staging, silver |
| Postgres Data Hub | `localhost:5434`, db `angkasabiru_datahub`, user `datahub` | Layer gold (star schema) |
| Metabase | http://localhost:3000 (`METABASE_PORT`), koleksi *Angkasa Biru Data Hub* | 4 dashboard; role read-only, hanya membaca schema `gold` dan `gold_monitor` |
| Mock Angkasa Biru | `http://mock-angkasabiru:8000` (host: `localhost:8101`) | Instance API tiruan HRIS Angkasa Biru: bearer login + paginasi; sumber data pipeline |
| Mock Angkasa Biru Retail | `http://mock-angkasabiruretail:8000` (host: `localhost:8102`) | Instance API tiruan HRIS Angkasa Biru Retail: header `api_key`/`x-api-key`; sumber data pipeline |
| Mock Angkasa Biru Destination | `http://mock-abdestination:8000` (host: `localhost:8103`) | Instance API tiruan HRIS Angkasa Biru Destination: bearer token statis, paginasi `page`/`per_page`; sumber data pipeline |
| Mock Angkasa Biru LMS | `http://mock-lms:8000` (host: `localhost:8104`) | Sistem LMS grup: learning agility lintas perusahaan (katalog BRD 4.4), header `x-api-key` |
| Mock Angkasa Biru TMS | `http://mock-tms:8000` (host: `localhost:8105`) | Sistem talenta grup (Talent Management System): aspirasi karier lintas perusahaan (katalog BRD 5.1), header `x-api-key` |

Port host diatur lewat variabel `*_PORT` / `*_HOST_PORT` di `.env` (lihat `.env.example`); antar
container Postgres memakai `5432` dengan host `postgres-dwh` dan `postgres-datahub`. Postgres metadata
Airflow dan Metabase tidak dibuka ke host.

### Lapisan data

| Lapisan | Tempat | Diisi oleh | Aturan kunci |
|---|---|---|---|
| Arsip JSON | MinIO, bucket `<sumber>-raw` | `extract_api` | Satu file per endpoint per batch di `raw/<sumber>/<endpoint>/dt=<tanggal>/<batch>.json`; sumber muat ke Postgres sekaligus jejak apa yang persis dikirim API |
| `raw_<sumber>` | DWH | `load_raw` | Payload JSONB **dimuat dari arsip MinIO, bukan langsung dari API** + `_ingestion_log`; menyimpan `keep_batches` (7) batch sukses terakhir |
| `raw_table_<sumber>` | DWH | `flatten_raw_tables` | Kunci payload menjadi kolom teks apa adanya; truncate + insert batch sukses terakhir; kunci baru menambah kolom, kunci hilang tetap jadi kolom `NULL` |
| `reference_<sumber>` | DWH | `transform_silver` | Isi berkas CSV referensi (TMT, nominatif, master data); truncate + insert |
| `seed_<sumber>` | DWH | `transform_silver` | Rujukan buatan DWH dari `dbt/seeds/`: band, perusahaan, rating, pemetaan nilai baku |
| `registry_<sumber>` | DWH | `transform_silver` | `id_employee` buatan DWH; hanya menambah NIP baru, **tidak pernah dinomori ulang** |
| `staging_<sumber>` | DWH | `transform_silver` | View dbt berisi aturan pemetaan (`stg_*`, `int_*`); tidak menyimpan data |
| `silver_<sumber>` | DWH | `transform_silver` | 18 tabel per perusahaan (17 entitas katalog BRD + top_talent), **hanya field yang dibaca gold**, sudah diharmonisasi; nama schema dan tabel berakhiran pemilik datanya |
| `fdw_silver_<sumber>` | Data Hub | `build_gold` | Foreign table cermin silver (tanpa salinan); dibuat ulang tiap run oleh `ingestion/fdw_silver.py` |
| `gold` | Data Hub | `build_gold` | Star schema gabungan semua perusahaan: 3 fact + 10 dimensi (katalog BRD 6.2); kunci diawali kode sumber (`AB-`, `ABR-`, `ABD-`); baris `UNKNOWN` menjamin relasi fact selalu berpasangan |
| `gold_monitor` | Data Hub | `build_gold` | Hasil ukur lima metrik keberhasilan proyek (`monitor_*`), dihitung ulang tiap run dari silver dan gold; di luar star schema |

## 2. Menjalankan

Prasyarat: Docker + Docker Compose. Nilai bawaan `.env.example` sudah berfungsi (semua sumber adalah
API mock sintetis), dan berkas referensi `data/` (lihat bagian 6) dibangkitkan otomatis oleh `make up`
bila belum ada — clone baru bisa langsung jalan tanpa menyiapkan apa pun.

```bash
cp .env.example .env            # nilai bawaan langsung jalan; ganti bila perlu
make up                         # db, MinIO, Airflow, mock API (+ bangkitkan data referensi sintetis)
make pipeline SOURCE=angkasabiru          # extract + load + flatten satu sumber
make pipeline SOURCE=angkasabiruretail    # (sumber: angkasabiru | angkasabiruretail | abdestination | lms | tms)
make pipeline SOURCE=abdestination
make pipeline SOURCE=lms
make pipeline SOURCE=tms
make silver && make gold        # transformasi silver, lalu star schema gold
make test                       # pytest (butuh stack hidup dan data raw)
```

Setelah mengubah `.env` atau `docker-compose.yml`, jalankan `make up` agar container dibuat ulang.
Masuk ke database:

```bash
docker exec -it angkasabiru-postgres-dwh psql -U dwh -d angkasabiru_dwh
```

```sql
-- apakah semua endpoint selesai pada run terakhir?
select endpoint, status, row_count, error from raw_angkasabiruretail._ingestion_log order by extracted_at desc limit 40;
-- data mentah sebagai tabel kolom-baris
select * from raw_table_angkasabiruretail.employees limit 20;
```

## 3. Tahapan pipeline

Satu DAG per file di `sources/*.yaml` — lima DAG: `pipeline_angkasabiru`, `pipeline_angkasabiruretail`,
`pipeline_abdestination`, `pipeline_lms`, `pipeline_tms` —, masing-masing enam task berurutan;
task hanya berjalan bila task sebelumnya sukses. Gagal diulang otomatis 3 kali dengan jeda 5 menit.

![Enam tahap pipeline beserta hasil dan yang dicek bila gagal](docs/img/proses-2-tahapan.png)

| Task | Yang dikerjakan | Durasi normal (Angkasa Biru / Angkasa Biru Retail) |
|---|---|---|
| `check_connections` | MinIO, Postgres DWH, dan Data Hub terjangkau; bucket arsip siap | < 1 menit |
| `extract_api` | Endpoint API → arsip JSON di MinIO; status `extracted` di `_ingestion_log`. Belum menyentuh Postgres | ±2–3 menit / < 1 menit |
| `load_raw` | Arsip batch run ini → `raw_<sumber>` (JSONB); status `success`. Tidak menyentuh API: isi Postgres persis isi arsip | ±1 menit / < 1 menit |
| `flatten_raw_tables` | JSONB batch sukses terakhir → `raw_table_<sumber>` (truncate + insert) | < 1 menit |
| `transform_silver` | Muat CSV referensi, lalu `dbt build --target dwh`: seed, registry, staging, silver + uji | ±1 menit |
| `build_gold` | `fdw_silver.py` lalu `dbt build --target datahub`; membangun gold **semua** perusahaan, dua pipeline antre lewat `flock` | < 1 menit |

Isi `extract_api` dan `load_raw` per endpoint (termasuk status `extracted`/`failed`/`load_failed` dan
perilaku percobaan ulangnya):

![Keputusan per endpoint pada extract_api dan load_raw](docs/img/proses-3-ingest.png)

Tiga lapis percobaan ulang:

- **Per panggilan API** — sampai 4 percobaan berjeda 5/10/15 detik untuk error sementara
  (koneksi, timeout, 429/5xx termasuk 520–524 Cloudflare).
- **Per task** — Airflow mengulang 3×; `extract_api` hanya menarik endpoint yang belum terarsip pada run
  yang sama, `load_raw` hanya membaca ulang arsip MinIO. CLI: `--resume` / `--run-key` / `--phase`.
- **Manual** — tombol *Clear* (dengan *Downstream*) dihitung percobaan pertama: `extract_api` menarik ulang
  semua endpoint; `load_raw` hanya memuat ulang arsip run itu.

**Mode sumber** (`<SUMBER>_SOURCE_MODE` di `.env`, satu per sumber: `ANGKASABIRU_`, `ANGKASABIRURETAIL_`,
`ABDESTINATION_`, `LMS_`, `TMS_`): `live` menarik lewat HTTP
dari `*_API_BASE_URL`, yang secara bawaan menunjuk instance mock; ganti nilainya di `.env` untuk memakai
API produksi. `sample` membaca fixture offline `data/sample/<sumber>/*.json` langsung tanpa HTTP
(sintetis, di luar git; dibangkitkan `make data`). Endpoint `optional: true` yang 404 diarsipkan dan dimuat kosong, bukan kegagalan.

**Variabel sumber TMS** di `.env` (pola sama dengan LMS): `TMS_SOURCE_MODE` (bawaan `live`),
`TMS_API_BASE_URL` (bawaan `http://mock-tms:8000/api`), `TMS_API_KEY` (contoh `mock-tms-key`; nilai yang sama
diteruskan ke instance mock), `TMS_MINIO_BUCKET` (bawaan `tms-raw`), dan port host `MOCK_TMS_PORT` (bawaan `8105`).

**Catatan API** — Angkasa Biru Retail: autentikasi header `api_key`/`x-api-key`, tanpa paginasi. Angkasa Biru:
bearer login (`POST /login`, token di-cache, login ulang otomatis saat 401), paginasi `page`/`limit`,
pembungkus respons bervariasi (ditangani `_unwrap`), dan `getEmployeeIdentification` ditarik **per NIK**
(±7.500 request), sehingga extract Angkasa Biru paling lama. Angkasa Biru Destination: bearer token statis,
paginasi `page`/`per_page`. **Instance mock menyediakan semua perilaku ini** (auth, paginasi, fan-out per NIK,
pembungkus ganda) dan menerima kredensial yang sama dari `.env`.

## 4. Transformasi dan model data

Aliran model dbt dari bahan baku sampai gold:

![Aliran model dbt](docs/img/proses-4-dbt.png)

### 4.1 Layer raw: apa adanya dan lengkap

> Setiap endpoint API didaftarkan di `sources/<sumber>.yaml` dan diproses sampai `raw_` dan `raw_table_`,
> sesuai jumlahnya (Angkasa Biru 29, Angkasa Biru Retail 39, Angkasa Biru Destination 29, LMS 1, TMS 1 — total 99, termasuk endpoint yang hanya ada di instance mock:
> `getCompetencyAssessment` dan `competency_assessments`), tanpa dipilih-pilih. **Learning agility datang dari
> sumber sistem terpisah `lms`** (katalog BRD 4.4: sumbernya LMS, bukan HRIS per perusahaan): satu endpoint
> lintas perusahaan dengan `company_code` AB/ABR/ABD per baris; staging tiap perusahaan menyaringnya ke
> `silver_<sumber>.learning_agility_assessment_<sumber>` sehingga struktur silver dan gold tidak berubah.
> **Aspirasi karier datang dari sumber sistem `tms`** (Angkasa Biru TMS, sistem talenta grup; katalog BRD 5.1)
> dengan pola yang sama: satu endpoint `aspirations` lintas perusahaan, disaring staging tiap perusahaan ke
> `silver_<sumber>.career_aspiration_<sumber>`. Endpoint
> kosong **tetap** didaftarkan dan tabelnya dibiarkan kosong. Memilih data adalah urusan pemetaan
> transformasi, bukan layer raw.

`raw_table_` mempertahankan nama kunci persis (termasuk huruf besar seperti `CODE_AREA`), tanpa cleansing.
Struktur tabel tidak pernah di-drop, jadi view yang bergantung padanya tetap utuh dan kegagalan pengisian
tidak menghapus isi sebelumnya. Backfill manual: `make flatten SOURCE=<sumber>`.

### 4.2 Layer silver

Silver hanya memuat **yang dibutuhkan gold** (mengikuti Data Catalogue 4.0): 18 tabel
per perusahaan — 17 entitas katalog BRD + `top_talent` — dengan 78 field yang benar-benar dibaca model gold,
ditambah empat kolom teknis. Tujuh entitas yang tidak dibaca gold tidak lagi dibangun (`employee_address`,
`employee_family_member`, `employee_assignment_history`, `employee_leave_history`, `employee_education_history`,
`employee_secondary_assignment`, `position_competency_requirement`); datanya tetap lengkap di layer raw, jadi
bisa dibangun lagi kapan pun dibutuhkan. Acuan struktur: `data_catalogue/resume/data-catalogue-4.0-silver-gold.html`
(lokal); acuan pemetaan: `data/refrence/mapping api to <perusahaan>.csv` (lokal, untuk Angkasa Biru dan
Angkasa Biru Retail). Entitas bagian 5 lainnya (eqs_score, nine_box_classification,
talent_pool, dst.) adalah keluaran Angkasa Biru TMS (inbound) dan **tidak dimuat ke silver** — EQS dan 9-Box justru
dihitung DWH di gold dari rumus lampiran 7.1–7.2.

![ERD silver: 18 tabel per perusahaan, hanya field yang dibaca gold](docs/img/erd-silver.png)

Prinsip model staging (`dbt/models/staging/<sumber>/`, makro `dbt/macros/raw_kolom.sql`):

- **Mengikuti berkas mapping, tidak menebak.** Field yang kolomnya belum dikirim API menjadi `NULL` dan
  terisi otomatis begitu kolomnya muncul di `raw_table_`. Nama kolom yang berbeda ditangani sebagai kandidat
  eksplisit (mis. `employment_status`, yang di API Angkasa Biru bernama `employee_status`).
- **Konversi tipe aman**: tanggal/angka tidak valid menjadi `NULL`; stempel waktu ISO UTC dikonversi ke
  tanggal WIB; tanggal placeholder ≤ 1900 menjadi `NULL`.
- **Kunci pegawai `id_employee`** buatan DWH, VARCHAR 8 digit: awalan perusahaan (Angkasa Biru `10`, Angkasa Biru Retail `20`, Angkasa Biru Destination `30`) +
  enam digit urut menurut tahun/tanggal masuk (TMT paling awal bernomor terkecil). Disimpan di `registry_<sumber>` dan tidak pernah berubah;
  `--full-refresh` tidak menomori ulang. `id_employee` dan `old_nip` adalah kolom berbeda dan tidak boleh
  pernah dicocokkan satu sama lain. Angkasa Biru Retail dikunci pada NIP lama (`old_nip`; `new_nip` disamakan), karena endpoint lama dan baru
  memakai dua nomor pegawai berbeda.
- **Berkas referensi** (`data/`, dimuat `ingestion/load_reference.py`): TMT karyawan (urutan `id_employee`,
  `dt_birth` Angkasa Biru), nominatif (pengayaan, tabel di bawah), master data (top talent;
  hanya baris perusahaan terkait dan kolom `NIK` + `Top Talent` yang dimuat — sisanya PII perusahaan lain).
- **Field dari posisi terkini Angkasa Biru** (`int_posisi_terkini_angkasabiru`): `job_class`, `directorate_name`,
  `org_group_name`, `area_name` diisi dari varian posisi terakhir; pegawai tanpa varian memakai aturan
  cadangan berbasis nama posisi yang terukur akurasinya; kolom `sumber_*` mencatat aturan mana yang mengisi.
- **Kolom teknis** di setiap tabel: `dwh_source_system`, `dwh_batch_id`, `dwh_extracted_at`, `dwh_loaded_at`.

**Pengayaan nominatif Angkasa Biru** (`Data Pegawai 08092026 - Nominatif.csv`, bersifat history — **hanya mengisi yang
kosong dari API**, tidak pernah menimpa):

| Kolom silver | Cara mengisi saat API kosong |
|---|---|
| `employee_profile.area_name` | `Area` (kode bandara) → `branches.NAME_ALIAS` → `NAME_AREA` |
| `employee_profile.directorate_name` | `Direktorat` → `directorates.name_directorat` |
| `employee_position_history.fk_position_variant_id` | Baris terakhir: nama jabatan + area + unit → varian posisi, bila kandidat tepat satu **dan** nama jabatan API sama (ketepatannya diuji `tests/test_silver.py`, minimal 97%) |
| `employee_profile.org_group_name` | Group dari posisi hasil pencocokan (bukan dari `Unit`, tingkatnya berbeda) |

**Harmonisasi antar perusahaan** (diuji `tests/test_harmonisasi.py`): field yang sama bertipe, berformat,
dan bernilai baku sama. Pemetaan nilai di seed `map_nilai_<sumber>.csv` (makro `baku()`); nilai baru dari API
lolos apa adanya dan muncul sebagai WARN `accepted_values` — tinggal tambah barisnya. Format: penanda kosong
(`-`, `null`, `n/a`, …) → NULL; nama huruf besar.

**Band selaras lintas perusahaan** dari rentang `job_class` (seed `ref_band_<sumber>`):

| Band | Angkasa Biru | Angkasa Biru Retail | Angkasa Biru Destination | Kategori |
|---|---|---|---|---|
| Band 1 (BOD-1) | 18–23 | 17–23 | 17–23 | Executive |
| Band 2 (BOD-2) | 16–17 | 14–16 | 14–16 | Senior Managerial |
| Band 3 (BOD-3) | 14–15 | 12–13 | 12–13 | Managerial |
| Band 4 (BOD-4) | 7–13 | 7–11 | 7–11 | Operational |

Nama band sama antar perusahaan, jadi rujukan ke band selalu memakai pasangan (sumber, nama band).
`job_class` di luar rentang 7–23 (atau bukan angka) tidak memperoleh band; uji dbt `dalam_tangga_band` memberi WARN
saat run dan `tests/test_harmonisasi.py` menggagalkan `make test` bila ada.

**Top talent**: `silver_<sumber>.top_talent_<sumber>` (bukan entitas katalog) dari kolom `Top Talent`
master data — `Ya` = true; `Tidak`, kosong, atau tidak terdaftar = false. Bukan dihitung DWH.

### 4.3 Layer gold

Star schema gabungan di Data Hub, sesuai katalog BRD 6.2: **3 fact + 10 dimensi** (`fact_employee_snapshot`,
`fact_talent_analytics`, `fact_talent_mobility` — pegawai diperbantukan antar perusahaan grup;
`dim_employee`, `dim_position_master`, `dim_position_variant`, `dim_band`,
`dim_org_unit`, `dim_company`, `dim_contract_type`, `dim_date`, `dim_period`, `dim_nine_box`).

![ERD gold: 3 fact dan 10 dimensi](docs/img/erd-gold.png)

- **Gold tidak dipisah per perusahaan**: fact membawa `company_key`; kunci unit/posisi diawali `AB-`/`ABR-`/`ABD-`.
- **Varian bawaan** (`is_default_variant`): master posisi yang tidak punya varian di sumber dibuatkan satu varian
  berkode sama, supaya pegawainya tetap tersambung ke posisi. Dengan data mock saat ini setiap master sudah punya
  varian, jadi jumlah varian bawaan 0 di ketiga perusahaan.
- **Riwayat fact dipertahankan**: `fact_employee_snapshot` per tanggal (run di tanggal yang sama menimpa
  baris tanggal itu saja), `fact_talent_analytics` per periode semester (`period_key`, mis. `2026-S2`).
- **EQS dan 9-Box dihitung DWH** (lampiran katalog 7.1–7.2); masukannya (job fit, learning agility, aspirasi)
  disediakan instance mock. Komponen EQS: kinerja 25% (rata-rata 3 tahun, dinormalkan per
  sumber: Angkasa Biru skala 0–120, Angkasa Biru Retail 0–5, Angkasa Biru Destination 0–100), kompetensi/job fit 20%, pengalaman 15% (masa kerja di job family
  yang sama, 10 tahun = 100), aspirasi 30% (dari `career_aspiration` Angkasa Biru
  TMS: komposit empat sumber aspirasi berbobot individual 20, supervisor 20, job holder 30, unit 30 —
  dijumlahkan per posisi target, lalu diambil target bernilai tertinggi; pegawai tanpa aspirasi = 0),
  pelatihan 10% (completion rate pelatihan wajib), rekam jejak 5% (0 bila ada disiplin aktif).
  Keenam komponen terisi; `eqs_score` = rata-rata tertimbang komponen yang tersedia (bobot dinormalkan
  ulang bila ada yang kosong). Sumbu 9-Box:
  performance = 95% kinerja + 5% rekam jejak; capacity = 80% job fit + 20% learning agility; tingkat
  < 60 Low, 60–79 Medium, ≥ 80 High; tanpa data masuk `nine_box_key` 0 (Unclassified).
- `fact_employee_snapshot` juga membawa `job_fit_score`, `learning_agility_score`, dan
  `is_mandatory_training_complete` (katalog BRD 6.2).
- **Talent Mobility: satu orang, satu `id_employee`.** Pegawai yang diperbantukan ke perusahaan lain mendapat
  `new_nip` baru di perusahaan tujuan, `old_nip`-nya berisi `new_nip` di perusahaan asal, dan `id_employee`-nya
  tidak berubah. Registri DWH (`registry_grup.int_mobilitas_id_employee`) mengenalinya bila `old_nip` cocok
  dengan nomor pegawai di perusahaan lain dan nomor KTP-nya sama; pada HRIS ABR nomor asal dikirim lewat
  `previous_nip`. Catatan di perusahaan asal tetap ada sebagai riwayat berstatus tidak aktif, `dim_employee`
  memuat orang itu sekali, dan `fact_talent_mobility` mencatat `new_nip`, `old_nip`, perusahaan asal, dan
  perusahaan tujuan — satu baris per perpindahan dengan kunci `talent_mobility_key`
  (`id_employee|kode perusahaan tujuan|new_nip`), sehingga orang yang berpindah lebih dari sekali tetap tercatat
  setiap perpindahannya (`mobility_sequence` = urutan, `is_current` = perpindahan ke perusahaan sekarang). API Angkasa Biru hanya mengirim `employment_type` `PKWTT` dan `PKWT` (pegawai Talent
  Mobility berstatus `PKWTT`).

Sumber baru ikut masuk gold dengan menambahkannya di `vars.gold_sources` (`dbt/dbt_project.yml`).

## 5. Dashboard Metabase

`make dashboard` (idempoten; memakai `bi/` yang **hanya lokal**) membuat role read-only, koneksi database,
dan empat dashboard di koleksi *Angkasa Biru Data Hub*. Kartu yang dihapus dari `bi/dashboards.py` ikut diarsipkan.

| Dashboard | Isi |
|---|---|
| Gold · Tenaga Kerja | Profil pegawai aktif: jenjang, top talent, umur, masa kerja, kontrak, sebaran organisasi, kelengkapan data per perusahaan |
| Gold · Organisasi & Posisi | Unit organisasi per level, posisi master/varian, unit dengan pegawai terbanyak |
| Gold · Talenta | Analitik `fact_talent_analytics` periode berjalan: EQS (rata-rata, distribusi, per band, top talent vs lainnya), rata-rata komponen EQS, kisi 9-Box beserta komposisi klaster per perusahaan; Talent Mobility (`fact_talent_mobility`): total orang dan perpindahan, matriks 3×3 asal → tujuan, rute, rekap masuk/keluar per perusahaan |
| Gold · Metrik Keberhasilan | Lima metrik keberhasilan proyek dari `gold_monitor`: target dan hasil terukur (cakupan pemetaan label ≥ 99%, konsistensi lintas perusahaan 100%, cakupan sumber 3 dari 3, rekonsiliasi silver–gold 0, efisiensi pelaporan 1 query), beserta rincian per atribut dan per perusahaan |

Keempatnya punya filter Perusahaan dan membaca snapshot terakhir. Perbandingan antarperusahaan memakai persen
(ukurannya berbeda jauh). Seluruh nama pegawai di `gold.dim_employee` adalah data sintetis, bukan orang
sungguhan.

## 6. Struktur repositori

Yang masuk git hanya yang langsung terlibat dalam ingestion, transformasi, dan modeling, ditambah yang
diperlukan untuk menjalankan, menguji, dan menjelaskannya:

| Folder / file | Fungsi |
|---|---|
| `sources/` | Definisi sumber: endpoint, autentikasi, jadwal, mode, berkas referensi |
| `ingestion/` | `run_ingest` (dua fase: extract API → MinIO, load MinIO → raw), `flatten`, `load_reference`, `fdw_silver`, konektor, loader |
| `airflow/dags/` | Generator DAG: enam task, jadwal, percobaan ulang. Menambah sumber = menambah YAML; salah tulis satu YAML menggagalkan semua DAG |
| `dbt/` | Seed, macro, model `staging/<sumber>/`, `registry/`, `silver/<sumber>/`, `gold/` (termasuk `gold/monitor/` untuk metrik keberhasilan), beserta uji datanya |
| `db/` | Init schema DWH dan Data Hub (hanya berlaku saat volume database pertama dibuat) |
| `scripts/dbt*` | Pembungkus dbt di dalam image (`dbt-dwh`, `dbt-datahub`) |
| `tests/` | pytest: ingestion, raw_table, silver, harmonisasi, gold, struktur DAG |
| `mock_api/` | Instance API tiruan (FastAPI): `app.py` melayani kelima sumber (auth, paginasi, pembungkus respons), `bangun_data.py` membangkitkan seluruh data sintetis secara deterministik (juga CSV referensi dan fixture sample lewat `make data`) |
| `docs/` | Diagram proses (Mermaid + PNG) yang dipakai README ini; cara render ulang di `docs/diagrams/README.md` |
| Akar | `Dockerfile` (image tunggal Airflow+dbt+pytest), `docker-compose.yml`, `Makefile`, `requirements*.txt`, `pytest.ini`, `.env.example` |

**Hanya lokal** (di `.gitignore`) — di komputer baru dibuat ulang otomatis atau disalin sendiri:

| Item | Isi | Bila tidak ada |
|---|---|---|
| `.env` | Kredensial API, database, MinIO, port — `cp .env.example .env` sudah cukup (nilai bawaan berfungsi untuk stack mock) | Koneksi dan penarikan API gagal |
| `data/refrence/*.csv` | CSV referensi **sintetis** (TMT, nominatif, master data) — dibangkitkan otomatis oleh `make up` bila belum ada, atau manual: `make data` | `transform_silver` gagal `FileNotFoundError` (lalu dibangkitkan otomatis saat `make silver`) |
| `data/sample/` | Fixture mode offline, **sintetis** — ikut dibangkitkan `make data` | Mode `live` (mock) tidak terpengaruh |
| `bi/`, `tests/test_metabase.py` | Definisi dan penyediaan dashboard | Dashboard yang ada tetap jalan, tak bisa dibuat ulang |
| `scripts/catalogue/`, `scripts/*.py` lain | Pembangkit dokumen katalog dan data contoh | Pipeline tetap jalan |
| `data_catalogue/` (serta `brd/`, `deliverable/`, `arsip/` bila ada) | Katalog data, ERD, dan dokumen pendukung | Pipeline tetap jalan |

**Menambah sumber baru**: (1) tambah `sources/<nama>.yaml` — DAG `pipeline_<nama>` terbentuk otomatis dan
layer raw langsung jalan; (2) tambah schema `raw_<nama>`/`raw_table_<nama>` di `db/dwh/init/01_schemas.sql`
dan teruskan env-nya di `docker-compose.yml`, lalu `make up`; (3) untuk silver: sediakan berkas mapping,
tulis model `staging/`, `silver/`, `registry/`, seed `ref_*` (cukup entitas dan field yang dibaca gold), daftarkan schema-nya di `dbt_project.yml`,
dan tambahkan blok `dbt:` di YAML sumber; (4) untuk gold: daftarkan di `vars.gold_sources`.

## 7. Pengujian dan saat ada masalah

`make test` menjalankan ±160 pemeriksaan pytest terhadap data terpasang (butuh stack hidup); bila
`tests/test_metabase.py` yang hanya lokal ikut ada, jumlahnya ±400. dbt juga menguji dirinya saat
`transform_silver`/`build_gold` (±150 uji di DWH, ±65 di gold): uji kunci (`unique`, `not_null`) menggagalkan run.
Uji relasi dan daftar nilai berstatus WARN di silver, sedangkan di gold uji relasi fact ke dimensi ikut menggagalkan run. Dengan data sintetis yang konsisten penuh, kondisi normalnya 0 WARN.

### Daftar uji

Pengujian dua lapis: **uji dbt** menempel pada model dan berjalan otomatis di setiap run pipeline, **uji pytest**
memeriksa hasil akhir di database dan perilaku kode ingestion.

**Lapis 1 — uji dbt** (`dbt/models/**/_*.yml`, `dbt/macros/uji_band.sql`):

| Jenis uji | Silver (DWH) | Gold | Yang dijaga | Bila gagal |
|---|---|---|---|---|
| `unique` | 43 | 15 | Kunci tidak kembar: `id_employee`, `id_position_master`, `snapshot_key`, `talent_key`, `talent_mobility_key`, kunci setiap dimensi | Run gagal |
| `not_null` | 71 | 34 | Kolom wajib terisi: kunci, `is_top_talent`, `nine_box_key`, skor asesmen | Run gagal |
| `relationships` | 25 | 13 | Kunci asing punya pasangan: tabel anak ke `employee_profile`, varian ke master posisi dan band, fact ke dimensi | Silver: WARN · Gold: run gagal |
| `accepted_values` | 13 | 2 | Nilai sesuai daftar baku: `gender`, `employment_type`, `employment_status`, `contract_type`, `contract_status`, `aspiration_source`, kode perusahaan | Silver: WARN · Gold: run gagal |
| `dalam_tangga_band` | 6 | – | `job_class` pegawai dan varian posisi jatuh di rentang band perusahaannya | WARN |
| **Jumlah** | **158** | **64** | | |

**Lapis 2 — uji pytest** (`tests/`, dijalankan `make test`; angka dalam kurung = jumlah pemeriksaan):

`test_ingestion.py` (48) — konektor dan alur ingestion:
- Konfigurasi: variabel `${VAR:-bawaan}` di YAML terurai; definisi kelima sumber lengkap (29/39/29/1/1 endpoint, nama tidak kembar).
- Bentuk respons: `_unwrap` menangani list, pembungkus `data`, pembungkus ganda, pembungkus `result`, objek tunggal, dan `{}` kosong.
- Galat dan percobaan ulang: 5xx/522 dan koneksi putus diulang lalu menyerah setelah batasnya; 400/401/403/404 dan JSON rusak tidak diulang; 404 dilaporkan sebagai endpoint tidak ada.
- Autentikasi: mode `live` menolak kredensial kosong dan tidak pernah jatuh ke `sample`; bearer login sekali per run, login ulang saat 401; `api_key` per endpoint mengalahkan kunci tingkat sumber.
- Paginasi: berhenti di halaman pendek; nomor halaman bisa dikirim lewat query atau header; lokasi tidak dikenal ditolak.
- Alur dua fase: fase extract hanya menulis arsip MinIO, fase load tidak pernah memanggil API; 404 opsional dimuat kosong; satu endpoint gagal tidak menghentikan yang lain; `--resume` terikat pada run (bukan tanggal) dan menarik ulang endpoint yang status terakhirnya gagal.
- Hasil di database: log ingestion tanpa batch terakhir yang gagal; arsip ada di MinIO.
- Berkas referensi: hanya baris dan kolom yang diminta yang masuk DWH; konektor CSV membaca baris dan gagal jelas bila berkas hilang.

`test_raw_table.py` (23) — layer raw:
- Setiap endpoint yang didaftarkan punya tabel di `raw_` dan `raw_table_`, termasuk yang kosong; tidak ada tabel liar.
- Jumlah baris `raw_table_` sama dengan batch sukses terakhir, dan hanya batch itu yang tersimpan.
- Semua kunci payload menjadi kolom; kolom yang tidak lagi dikirim sumber tetap ada dan berisi NULL.
- Truncate + insert tidak men-drop tabel (view yang bergantung tetap utuh), idempoten, dan bila gagal isi lama tidak hilang.

`test_dag.py` (7) — orkestrasi:
- DAG terimpor tanpa galat; tepat satu DAG per `sources/*.yaml` dengan enam task berurutan, `catchup` mati, satu run aktif.
- Kegagalan sebagian extract bisa diulang Airflow (bukan gagal permanen); percobaan ulang memakai `resume` dan `run_id` yang sama; `load_raw` hanya memakai fase load.

`test_silver.py` (27), `test_silver_angkasabiruretail.py` (12), `test_silver_abdestination.py` (9) — aturan silver per perusahaan:
- Struktur: tepat 18 tabel per perusahaan, nama schema dan tabel berakhiran pemilik datanya, empat kolom teknis di setiap tabel.
- Kunci pegawai: `id_employee` 8 digit berawalan 10/20/30, urut menurut TMT, tidak bentrok antar perusahaan, sama di semua tabel; Angkasa Biru Retail terhubung lewat `old_nip`.
- Rujukan DWH: perusahaan memakai kode `AB-COMP-*`; tangga band sesuai seed; `fk_band_id` dan `band_name` mengikuti `job_class`.
- Posisi terkini Angkasa Biru: `job_class`, direktorat, group, dan area dihitung ulang langsung dari raw sebagai pembanding; tebakan area dari nama posisi tidak dipakai bila atasan membantahnya.
- Nominatif: nilai API tidak pernah ditimpa; hanya baris riwayat terakhir yang diisi dan hanya bila nama jabatan sama; ketepatan pencocokan minimal 97%; cakupan area, direktorat, dan group setelah pengayaan.
- Konversi: tanggal ISO UTC menjadi tanggal WIB, tanggal tidak sah menjadi NULL; rating kinerja Angkasa Biru menjadi skor 75/100/110/120.
- Lain-lain: entitas tanpa sumber terbentuk kosong; hirarki unit organisasi konsisten; varian posisi merujuk master tanpa awalan `PM_`; pegawai aktif belum melewati usia pensiun; tanggal akhir kontrak setelah tanggal mulai.
- Aspirasi karier (TMS): semua baris masuk, pegawai/posisi/job family targetnya dikenal, satu baris per pegawai per sumber aspirasi, tanggal tidak di masa depan.

`test_harmonisasi.py` (14) — keseragaman antar perusahaan:
- Kolom dan tipe data setiap entitas sama di ketiga perusahaan.
- Nilai mengikuti daftar baku; nama dan teks rujukan huruf besar; penanda kosong (`-`, `N/A`) menjadi NULL.
- `job_class` pegawai dan varian posisi di dalam tangga band, dan pegawai yang masuk tangga benar-benar mendapat band.
- `id_employee` 8 digit dengan awalan berbeda per perusahaan; satu-satunya yang berbagi adalah pegawai Talent Mobility.

`test_gold.py` (21) — star schema dan analitik:
- Struktur: tepat 3 fact + 10 dimensi; kunci unit dan posisi berawalan kode perusahaan; varian bawaan hanya untuk master tanpa varian; tipe posisi terisi untuk semua master.
- Rekonsiliasi: `dim_employee` memuat semua orang sekali; fact hanya memuat pegawai aktif dan jumlahnya sama dengan silver per perusahaan.
- Top talent sama dengan master data; kolom master data yang tidak dipakai tidak ikut masuk DWH; umur wajar.
- EQS dan 9-Box: komponen dan sumbu di rentang 0–100; `eqs_score` adalah rata-rata tertimbang enam komponen; nilai aspirasi dihitung ulang dari silver dan harus sama dengan gold; `nine_box_key` sah dan mayoritas pegawai terklasifikasi.
- Talent Mobility: satu `id_employee` di perusahaan asal dan tujuan, satu baris per perpindahan, kunci unik, urutan benar, tepat satu perpindahan `is_current` per orang.
- Metrik keberhasilan: kelima metrik di `gold_monitor` terukur dan mencapai target.

`test_metabase.py` (hanya lokal, ±250) — dashboard: setiap kartu jalan untuk semua pilihan filter Perusahaan, hanya
membaca `gold` dan `gold_monitor`, tidak menampilkan nama atau nomor pegawai; grafik persen berjumlah 100 per
perusahaan; role Metabase tidak bisa membaca schema lain maupun mengubah data.

### Penanganan error

Prinsipnya: data di warehouse tidak pernah setengah jadi. Bila sebuah run gagal, Postgres tetap berisi
hasil run sukses sebelumnya, dan data baru yang sempat terambil hanya tertahan di arsip MinIO sampai
run-nya berhasil.

- **Satu endpoint = semua atau tidak sama sekali.** Konektor menarik satu endpoint sampai tuntas di
  memori (semua halaman, atau semua NIK untuk endpoint fan-out) baru menulisnya sebagai satu file ke
  MinIO. Galat di tengah (mis. halaman 5 dari 10) berarti tidak ada file yang ditulis, dan statusnya
  tercatat `failed` beserta pesannya di `raw_<sumber>._ingestion_log`.
- **Antar endpoint tidak saling menghentikan.** Endpoint lain tetap ditarik dan diarsipkan; task
  `extract_api` baru dinyatakan gagal setelah semuanya dicoba, bila ada satu saja yang gagal.
- **Percobaan ulang berlapis.** Konektor mengulang galat sementara (koneksi putus, timeout, galat
  server) beberapa kali dengan jeda bertambah (`retries`, `retry_backoff_seconds` di YAML sumber).
  Airflow mengulang task sampai 3 kali dengan jeda 5 menit, dan percobaan ulang hanya menarik endpoint
  yang belum terarsip pada run itu, bukan mengulang semuanya.
- **Status tiap endpoint** di `_ingestion_log`: `failed` (ekstraksi gagal, tidak ada arsip),
  `extracted` (sudah di MinIO, belum dimuat), `load_failed` (arsip ada, muat ke Postgres gagal),
  `success`.

Bila task tetap gagal setelah semua percobaan:

| Gagal di task | Yang terjadi pada data |
|---|---|
| `extract_api` | Task berikutnya tidak dijalankan. Postgres (raw, raw_table, silver, gold) tidak tersentuh; endpoint yang sempat berhasil hanya ada di MinIO |
| `load_raw` | Tiap endpoint dimuat dalam satu transaksi, jadi yang gagal di-rollback penuh. Percobaan ulang membaca dari MinIO, tidak memanggil API lagi |
| `flatten_raw_tables` | Tiap tabel diisi ulang (truncate + insert) dalam satu transaksi; silver dan gold tidak dijalankan |
| `transform_silver` / `build_gold` | Model yang gagal dan turunannya dilewati; tabel yang sudah ada tetap berisi data sebelumnya |

Dua hal yang perlu diwaspadai:

- Bila `flatten_raw_tables` gagal di tengah, tabel `raw_table` yang sudah diproses berisi batch baru
  sedangkan sisanya masih batch lama. Silver dan gold tetap data lama, dan task aman diulang.
- Lewat perintah manual (`make pipeline`), endpoint yang berhasil langsung dimuat ke raw walaupun
  endpoint lain gagal; menjalankan `make flatten` sesudahnya membuat `raw_table` berisi campuran batch.
  Lewat DAG hal ini tidak terjadi karena kegagalan extract menahan seluruh tahap load.

Urutan pengecekan saat ada masalah:

![Urutan pengecekan masalah](docs/img/proses-5-pengecekan.png)

Perintah yang paling sering dipakai:

```bash
# endpoint yang status terakhirnya bukan success, beserta pesannya
docker exec -i angkasabiru-postgres-dwh psql -U dwh -d angkasabiru_dwh -c "select endpoint, status, left(error,120) \
  from (select distinct on (endpoint) * from raw_angkasabiruretail._ingestion_log order by endpoint, extracted_at desc, (status='success')) x \
  where status <> 'success'"
# tarik ulang hanya yang belum selesai pada satu run (yang sudah terarsip dimuat dari MinIO, tanpa API)
docker exec angkasabiru-airflow-scheduler sh -c 'cd /opt/airflow/project && \
  python -m ingestion.run_ingest --source angkasabiruretail --resume --run-key "<run_id>"'
# muat ulang dari arsip MinIO saja, tanpa menyentuh API
docker exec angkasabiru-airflow-scheduler sh -c 'cd /opt/airflow/project && \
  python -m ingestion.run_ingest --source angkasabiruretail --phase load --run-key "<run_id>"'
```

Bila mock bermasalah: `curl localhost:8101/health` (port 8101–8105, satu per instance mock), lalu
`docker logs angkasabiru-mock-<sumber>`; setelah mengubah `mock_api/`, bangun ulang dengan
`docker compose up -d --build mock-angkasabiru mock-angkasabiruretail mock-abdestination mock-lms mock-tms`. Data mock deterministik — dua kali start
menghasilkan data yang sama, jadi run ulang pipeline aman.

Yang sebaiknya tidak dilakukan: `make reset` / `docker compose down -v` (menghapus registry `id_employee`,
riwayat gold, arsip MinIO); mengubah tabel `registry_<sumber>`; menjalankan `make gold` saat pipeline
berjalan (antrean `flock` tidak lintas container); mencocokkan `id_employee` dengan `old_nip`.

## 8. Operasional

- **Idempotensi**: batch di atas `keep_batches` terpangkas otomatis; `raw_table_*` truncate-insert; run
  ulang di tanggal yang sama menimpa snapshot tanggal itu saja.
- **Zona waktu**: seluruh container memakai `TZ` dari `.env` (default `Asia/Jakarta`); jadwal `@daily`
  berjalan 00.00 UTC = 07.00 WIB.
- **Reset total** (menghapus semua volume data): `make reset` — pakai `make down` bila hanya ingin
  mematikan layanan.
