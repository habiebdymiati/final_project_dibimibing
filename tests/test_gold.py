"""Layer gold (Data Hub): star schema gabungan semua perusahaan, sesuai katalog BRD bagian 6.2
(3 fact + 10 dimensi; EQS dan 9-Box dihidupkan lagi 15 November 2026 setelah sumber datanya
dilengkapi instance API tiruan; fact_talent_mobility ditambah 20 November 2026; komponen Aspirasi
EQS terisi dari Angkasa Biru TMS sejak 21 November 2026)."""
import pytest

from .conftest import query, scalar

DIM = {"dim_employee", "dim_position_master", "dim_position_variant", "dim_band", "dim_org_unit", "dim_company",
       "dim_date", "dim_contract_type", "dim_period", "dim_nine_box"}
FACT = {"fact_employee_snapshot", "fact_talent_analytics", "fact_talent_mobility"}
SUMBER = {"angkasabiru": "AB-COMP-AB", "angkasabiruretail": "AB-COMP-ABR", "abdestination": "AB-COMP-ABD"}
KODE = {"angkasabiru": "AB", "angkasabiruretail": "ABR", "abdestination": "ABD"}
# Bobot komponen EQS (lampiran katalog 7.1). Jumlahnya 105, bukan 100: eqs_score adalah RATA-RATA tertimbang.
BOBOT_EQS = {"kinerja": 25, "kompetensi": 20, "pengalaman": 15, "aspirasi": 30, "pelatihan": 10, "rekam_jejak": 5}
# Bobot empat sumber aspirasi (katalog 5.1) dan semua jumlah bobot yang mungkin dari gabungan sumbernya.
BOBOT_ASPIRASI = {"individual": 20, "supervisor": 20, "job_holder": 30, "unit": 30}
NILAI_ASPIRASI = {0, 20, 30, 40, 50, 60, 70, 80, 100}


@pytest.fixture(scope="module", autouse=True)
def _gold_sudah_dibangun(datahub):
    if not scalar(datahub, "select count(*) from information_schema.tables where table_schema = 'gold'"):
        pytest.skip("schema gold belum dibangun (jalankan `make gold`)")


def _baris_silver(dwh, sumber, entitas, syarat="true"):
    return scalar(dwh, f"select count(*) from silver_{sumber}.{entitas}_{sumber} where {syarat}")


def test_star_schema_lengkap_sesuai_katalog(datahub):
    tabel = {r[0] for r in query(datahub, "select table_name from information_schema.tables where table_schema = 'gold'")}
    assert tabel == DIM | FACT


def test_dim_employee_memuat_semua_pegawai_semua_perusahaan(dwh, datahub):
    # pegawai Talent Mobility tercatat di dua perusahaan dengan id_employee yang sama -> dihitung sekali
    harap = len({r[0] for s in SUMBER for r in query(dwh, f"select id_employee from silver_{s}.employee_profile_{s}")})
    assert scalar(datahub, "select count(*) from gold.dim_employee") == harap


@pytest.mark.parametrize("sumber,company", SUMBER.items())
def test_fact_hanya_memuat_pegawai_aktif_per_perusahaan(dwh, datahub, sumber, company):
    aktif = _baris_silver(dwh, sumber, "employee_profile", "employment_status = 'aktif'")
    tanggal = scalar(datahub, "select max(date_key) from gold.fact_employee_snapshot")
    assert scalar(datahub, "select count(*) from gold.fact_employee_snapshot where company_key = %s and date_key = %s", (company, tanggal)) == aktif


def test_top_talent_mengikuti_master_data(dwh, datahub):
    """is_top_talent di snapshot sama dengan kolom Top Talent master data untuk pegawai aktif, dan tidak pernah kosong."""
    ya = set()
    for s in SUMBER:
        ya |= {r[0] for r in query(dwh, f"select id_employee from silver_{s}.top_talent_{s} where is_top_talent")}
    tanggal = "date_key = (select max(date_key) from gold.fact_employee_snapshot)"
    aktif = {r[0] for r in query(datahub, f"select employee_key from gold.fact_employee_snapshot where {tanggal}")}
    ditandai = {r[0] for r in query(datahub, f"select employee_key from gold.fact_employee_snapshot where {tanggal} and is_top_talent")}
    assert ditandai and ditandai == ya & aktif
    assert scalar(datahub, "select count(*) from gold.fact_employee_snapshot where is_top_talent is null") == 0


def test_master_data_di_dwh_hanya_berisi_kolom_yang_dipakai(dwh):
    """Nama, tanggal lahir, dan kolom lain di master data tidak boleh ikut masuk DWH."""
    for s in SUMBER:
        kolom = {r[0] for r in query(dwh, """select column_name from information_schema.columns
                                             where table_schema = %s and table_name = %s""", (f"reference_{s}", f"master_data_{s}"))}
        assert kolom == {"_file", "_loaded_at", "nik", "top_talent"}, s


def test_kunci_gold_tidak_bentrok_antar_perusahaan(datahub):
    for tabel, kolom in (("dim_org_unit", "org_unit_key"), ("dim_position_master", "position_master_key"), ("dim_position_variant", "position_variant_key")):
        awalan = {r[0] for r in query(datahub, f"select distinct split_part({kolom}, '-', 1) from gold.{tabel}")}
        assert awalan == {"AB", "ABR", "ABD", "UNKNOWN"}, tabel


def test_varian_bawaan_hanya_untuk_master_tanpa_varian(dwh, datahub):
    for sumber, kode in (("angkasabiru", "AB"), ("angkasabiruretail", "ABR"), ("abdestination", "ABD")):
        harap = scalar(dwh, f"""select count(*) from silver_{sumber}.position_master_{sumber} m
            where not exists (select 1 from silver_{sumber}.position_variant_{sumber} v
                              where v.fk_position_master_id = m.id_position_master or v.id_position_variant = m.id_position_master)""")
        assert scalar(datahub, "select count(*) from gold.dim_position_variant where is_default_variant and position_variant_key like %s", (f"{kode}-%",)) == harap, sumber


def test_tipe_posisi_terisi_untuk_semua_master(datahub):
    """position_type diisi dari seed ref_position_type_gold lewat kode tipe posisi milik sumber. Kode yang tidak ada
    di seed membuat kolomnya kosong diam-diam (pernah kosong di semua baris), jadi setiap master harus terpetakan."""
    kosong = query(datahub, """select split_part(position_master_key, '-', 1), count(*) from gold.dim_position_master
                               where position_master_key <> 'UNKNOWN' and position_type is null group by 1""")
    assert kosong == [], f"master posisi tanpa position_type per perusahaan: {kosong}"
    assert {r[0] for r in query(datahub, "select distinct position_type from gold.dim_position_master where position_type is not null")} \
        <= {"Struktural", "Fungsional", "Pelaksana", "Kontrak", "Penugasan"}


def test_metrik_keberhasilan_terukur_dan_tercapai(datahub):
    """Lima metrik keberhasilan proyek dihitung dbt di gold_monitor (bukan diketik): semuanya ada dan mencapai target."""
    if not scalar(datahub, "select count(*) from information_schema.tables where table_schema = 'gold_monitor'"):
        pytest.skip("schema gold_monitor belum dibangun (jalankan `make gold`)")
    baris = query(datahub, "select urutan, metrik, hasil, tercapai from gold_monitor.monitor_metrik_keberhasilan order by 1")
    assert [b[0] for b in baris] == [1, 2, 3, 4, 5]
    assert [b for b in baris if not b[3]] == [], "metrik yang belum mencapai target"
    assert scalar(datahub, "select coalesce(sum(abs(selisih)), -1) from gold_monitor.monitor_rekonsiliasi") == 0
    assert scalar(datahub, "select count(*) from gold_monitor.monitor_cakupan_label where baris_sesuai > baris_terisi") == 0


def test_umur_wajar(datahub):
    """Tanggal lahir placeholder (1900 ke bawah) tidak boleh menghasilkan umur tidak masuk akal."""
    assert scalar(datahub, "select coalesce(max(age), 0) from gold.dim_employee") < 100


def test_talent_analytics_periode_berjalan_mencakup_pegawai_aktif(dwh, datahub):
    """fact_talent_analytics (katalog BRD 6.2): satu baris per pegawai aktif pada periode berjalan."""
    periode = scalar(datahub, "select max(period_key) from gold.fact_talent_analytics")
    aktif = sum(_baris_silver(dwh, s, "employee_profile", "employment_status = 'aktif'") for s in SUMBER)
    assert scalar(datahub, "select count(*) from gold.fact_talent_analytics where period_key = %s", (periode,)) == aktif
    assert scalar(datahub, "select count(*) from gold.fact_talent_analytics where period_key = %s and is_top_talent",
                  (periode,)) > 0


def test_eqs_komponen_dan_sumbu_dalam_rentang_0_100(datahub):
    for kolom in ("eqs_score", "performance_axis_score", "capacity_axis_score", *(f"{k}_component" for k in BOBOT_EQS)):
        assert scalar(datahub, f"select count(*) from gold.fact_talent_analytics where {kolom} < 0 or {kolom} > 100") == 0, kolom


def test_aspirasi_terisi_untuk_semua_pegawai_periode_berjalan(datahub):
    """Komponen Aspirasi (career_aspiration dari Angkasa Biru TMS, katalog 5.1) terisi untuk setiap pegawai aktif:
    0 bila pegawai tidak punya aspirasi, selain itu jumlah bobot sumber aspirasi pada target terbaiknya."""
    periode = scalar(datahub, "select max(period_key) from gold.fact_talent_analytics")
    assert scalar(datahub, "select count(*) from gold.fact_talent_analytics where period_key = %s and aspirasi_component is null",
                  (periode,)) == 0
    nilai = {float(r[0]) for r in query(datahub, """select distinct aspirasi_component from gold.fact_talent_analytics
                                                    where period_key = %s""", (periode,))}
    assert nilai <= NILAI_ASPIRASI, sorted(nilai - NILAI_ASPIRASI)
    assert nilai - {0}, "tidak ada satu pun pegawai yang punya nilai aspirasi"


@pytest.mark.parametrize("sumber", SUMBER)
def test_aspirasi_sama_dengan_komposit_career_aspiration_silver(dwh, datahub, sumber):
    """Nilai aspirasi dihitung ulang di sini langsung dari silver, terpisah dari model dbt: per (pegawai, target) bobot
    sumber aspirasi yang berbeda dijumlahkan, lalu diambil target bernilai tertinggi. Aspirasi yang hanya menyebut
    job family dihitung sebagai target tersendiri; aspirasi bertanggal sesudah tanggal acuan belum dihitung."""
    tanggal = scalar(datahub, "select max(date_key) from gold.fact_employee_snapshot")
    periode = scalar(datahub, "select max(period_key) from gold.fact_talent_analytics")
    per_target = {}
    for pegawai, asal, target in query(dwh, f"""
            select id_employee, aspiration_source, coalesce(id_target_position, 'JF:' || coalesce(id_target_job_family, '-'))
            from silver_{sumber}.career_aspiration_{sumber}
            where dt_aspiration is null or dt_aspiration <= %s""", (tanggal,)):
        per_target.setdefault((pegawai, target), set()).add(asal)
    nilai = {}
    for (pegawai, _), asal in per_target.items():
        nilai[pegawai] = max(nilai.get(pegawai, 0), sum(BOBOT_ASPIRASI.get(a, 0) for a in asal))
    aktif = [r[0] for r in query(dwh, f"""select id_employee from silver_{sumber}.employee_profile_{sumber}
                                         where employment_status = 'aktif'""")]
    # pegawai tanpa aspirasi = 0; perusahaan tanpa data aspirasi sama sekali = NULL (bobot EQS-nya dinormalkan ulang)
    harap = {p: (nilai.get(p, 0) if per_target else None) for p in aktif}
    gold = dict(query(datahub, "select employee_key, aspirasi_component from gold.fact_talent_analytics where period_key = %s",
                      (periode,)))
    beda = {p: (gold.get(p), v) for p, v in harap.items() if gold.get(p) != v}
    assert harap and not beda, f"{sumber}: {len(beda)} pegawai berbeda (gold, silver), contoh {sorted(beda.items())[:5]}"


def test_eqs_rata_rata_tertimbang_enam_komponen(datahub):
    """eqs_score = rata-rata tertimbang komponen dengan bobot lampiran 7.1 (25/20/15/30/10/5). Jumlah bobot itu 105,
    jadi pembaginya jumlah bobot komponen yang terisi: 105 bila keenamnya terisi, lebih kecil bila ada yang kosong.
    Toleransi 0,1: komponen di gold sudah dibulatkan satu desimal (rata-rata tertimbangnya bergeser paling banyak
    0,05) dan eqs_score sendiri dibulatkan satu desimal (0,05 lagi)."""
    terbobot = " + ".join(f"coalesce({k}_component, 0) * {b}" for k, b in BOBOT_EQS.items())
    pembagi = " + ".join(f"case when {k}_component is not null then {b} else 0 end" for k, b in BOBOT_EQS.items())
    lengkap = " and ".join(f"{k}_component is not null" for k in BOBOT_EQS)
    periode = scalar(datahub, "select max(period_key) from gold.fact_talent_analytics")
    total, enam = query(datahub, f"""select count(*), count(*) filter (where {lengkap})
                                     from gold.fact_talent_analytics where period_key = %s""", (periode,))[0]
    assert enam >= total * 0.9, f"keenam komponen hanya terisi pada {enam} dari {total} pegawai"
    assert scalar(datahub, f"""select count(*) from gold.fact_talent_analytics
                               where (eqs_score is null and ({pembagi}) > 0)
                                  or abs(eqs_score - ({terbobot}) / nullif({pembagi}, 0)::numeric) > 0.1""") == 0


def test_nine_box_terisi_dan_valid(datahub):
    """nine_box_key selalu merujuk dim_nine_box; mayoritas pegawai terklasifikasi (bukan Unclassified)."""
    assert scalar(datahub, "select count(*) from gold.fact_talent_analytics t "
                           "where not exists (select 1 from gold.dim_nine_box n where n.nine_box_key = t.nine_box_key)") == 0
    periode = scalar(datahub, "select max(period_key) from gold.fact_talent_analytics")
    total = scalar(datahub, "select count(*) from gold.fact_talent_analytics where period_key = %s", (periode,))
    terkelas = scalar(datahub, "select count(*) from gold.fact_talent_analytics where period_key = %s and nine_box_key > 0", (periode,))
    assert terkelas >= total * 0.9


def test_talent_mobility_satu_id_employee_di_dua_perusahaan(dwh, datahub):
    """Pegawai Talent Mobility tetap satu orang: id_employee sama di perusahaan asal dan tujuan. Di perusahaan tujuan
    ia aktif dengan new_nip baru dan old_nip = new_nip-nya di perusahaan asal; di perusahaan asal ia tidak aktif.
    Kesamaan nomor KTP diperiksa registri DWH di layer raw (id_nik tidak dimuat silver); di Angkasa Biru ia berstatus
    PKWTT (employment_type bukan penanda mobilitas)."""
    profil = {}      # (kode, new_nip) -> (id_employee, old_nip, status, employment_type)
    for s, kode in KODE.items():
        for nip, *rinci in query(dwh, f"""select p.new_nip, p.id_employee, p.old_nip, p.employment_status, i.employment_type
                                          from silver_{s}.employee_profile_{s} p
                                          left join silver_{s}.employee_identification_{s} i using (id_employee)"""):
            profil[(kode, nip)] = tuple(rinci)
    mart = query(datahub, """select id_employee, new_nip, old_nip, company_origin_code, company_current_code, is_current
                             from gold.fact_talent_mobility""")
    for pegawai, nip_baru, nip_lama, kode_asal, kode_kini, kini in mart:
        k_id, k_lama, k_status, k_jenis = profil[(kode_kini, nip_baru)]
        a_id, _, a_status, a_jenis = profil[(kode_asal, nip_lama)]
        assert k_id == a_id == pegawai, (pegawai, k_id, a_id)             # id_employee ikut orangnya
        assert kode_asal != kode_kini and nip_baru != nip_lama and k_lama == nip_lama
        # perusahaan asal selalu tidak aktif; perusahaan tujuan aktif hanya pada perpindahan terakhir (is_current)
        assert (k_status == "aktif") == kini and a_status not in (None, "aktif"), pegawai
        for kode, jenis in ((kode_kini, k_jenis), (kode_asal, a_jenis)):
            assert kode != "AB" or jenis == "PKWTT", (pegawai, jenis)
    # semua id_employee yang muncul di lebih dari satu perusahaan adalah pegawai mobilitas. Grain fact = satu baris per
    # PERPINDAHAN: orang yang berpindah n kali (tercatat di n + 1 perusahaan) punya n baris, tepat satu yang is_current
    per_id = {}
    for (kode, nip), rinci in profil.items():
        per_id.setdefault(rinci[0], set()).add((kode, nip))
    harap = {p: len(catatan) - 1 for p, catatan in per_id.items() if len(catatan) > 1}
    baris = {}
    for b in mart:
        baris[b[0]] = baris.get(b[0], 0) + 1
    assert baris == harap
    assert all(sum(1 for b in mart if b[0] == p and b[5]) == 1 for p in harap)
    assert len(mart) == 12 and len({(b[3], b[4]) for b in mart}) == 6   # data mock: 12 perpindahan (12 orang) pada 6 rute
    # talent_mobility_key = id_employee | perusahaan tujuan | new_nip: unik per perpindahan; mobility_sequence urut 1..n per orang
    assert scalar(datahub, "select count(*) = count(distinct talent_mobility_key) from gold.fact_talent_mobility")
    assert scalar(datahub, """select count(*) from gold.fact_talent_mobility
                              where talent_mobility_key <> id_employee || '|' || company_current_code || '|' || new_nip""") == 0
    assert scalar(datahub, """select count(*) from (select mobility_sequence, row_number() over (partition by id_employee
                              order by mobility_sequence) as urut from gold.fact_talent_mobility) t where mobility_sequence <> urut""") == 0
    # di gold tiap orang hanya sekali: employee_key unik dan menunjuk catatan di perusahaan sekarang
    assert scalar(datahub, "select count(*) = count(distinct employee_key) from gold.dim_employee")
    assert scalar(datahub, """select count(*) from gold.fact_talent_mobility m join gold.dim_employee e
                              on e.employee_key = m.id_employee where m.is_current and e.employee_id <> m.new_nip""") == 0
