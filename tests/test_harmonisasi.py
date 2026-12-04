"""Harmonisasi silver antar perusahaan: field yang sama punya tipe, format, dan daftar nilai yang sama.
Sumber baru otomatis ikut diperiksa begitu punya schema silver_<sumber>."""
import pytest

from .conftest import query, scalar

DOMAIN = {'employee_profile': {'employment_status': ['aktif', 'tidak aktif']},
          'employee_identification': {'gender': ['L', 'P'], 'employment_type': ['PKWTT', 'PKWT', 'Non Pegawai', 'Talent Mobility']},
          'employee_contract': {'contract_type': ['PKWTT', 'PKWT'], 'contract_status': ['aktif', 'berakhir']},
          'career_aspiration': {'aspiration_source': ['individual', 'supervisor', 'job_holder', 'unit']}}


def _sumber(dwh):
    return [r[0].replace("silver_", "", 1) for r in query(dwh, "select nspname from pg_namespace where nspname like 'silver\\_%' order by 1")]


@pytest.fixture(scope="module")
def sumber(dwh):
    s = _sumber(dwh)
    if len(s) < 2:
        pytest.skip("butuh minimal dua sumber di silver")
    return s


def test_struktur_kolom_dan_tipe_sama_antar_sumber(dwh, sumber):
    """Setiap entitas punya kolom dan tipe data yang sama di semua perusahaan."""
    per = {}
    for s in sumber:
        per[s] = {(t[:-len(s) - 1], c, d) for t, c, d in query(dwh, """select table_name, column_name, data_type from information_schema.columns
                                                                         where table_schema = %s""", (f"silver_{s}",))}
    acuan = per[sumber[0]]
    for s in sumber[1:]:
        assert per[s] == acuan, f"{s}: {sorted(per[s] ^ acuan)[:10]}"


def test_career_aspiration_berkolom_katalog_di_semua_sumber(dwh, sumber):
    """career_aspiration (katalog 5.1, dari Angkasa Biru TMS) ada di setiap perusahaan: field katalog berurutan,
    disusul kolom teknis DWH; tanggal aspirasi bertipe date."""
    for s in sumber:
        kolom = query(dwh, """select column_name, data_type from information_schema.columns
                              where table_schema = %s and table_name = %s order by ordinal_position""",
                      (f"silver_{s}", f"career_aspiration_{s}"))
        assert [k for k, _ in kolom] == ["id_employee", "aspiration_source", "id_target_position", "id_target_job_family",
                                         "dt_aspiration", "dwh_source_system", "dwh_batch_id",
                                         "dwh_extracted_at", "dwh_loaded_at"], s
        assert dict(kolom)["dt_aspiration"] == "date", s


@pytest.mark.parametrize("entitas,kolom,nilai", [(e, k, v) for e, ks in DOMAIN.items() for k, v in ks.items()])
def test_nilai_mengikuti_daftar_baku(dwh, sumber, entitas, kolom, nilai):
    for s in sumber:
        ada = {r[0] for r in query(dwh, f'select distinct "{kolom}" from silver_{s}."{entitas}_{s}" where "{kolom}" is not null')}
        assert ada <= set(nilai), f"{s}.{entitas}.{kolom} di luar daftar baku: {sorted(ada - set(nilai))}"


@pytest.mark.parametrize("entitas,kolom", [("employee_profile", "full_name"), ("job_family", "job_family_name"),
                                           ("job_function", "job_function_name")])
def test_teks_bebas_huruf_besar(dwh, sumber, entitas, kolom):
    for s in sumber:
        assert scalar(dwh, f'select count(*) from silver_{s}."{entitas}_{s}" where "{kolom}" <> upper("{kolom}")') == 0, s


def test_penanda_kosong_menjadi_null(dwh, sumber):
    assert scalar(dwh, "select public.bersih_teks(' -  ')") is None
    assert scalar(dwh, "select public.bersih_teks('N/A')") is None
    assert scalar(dwh, "select public.bersih_teks('  a   b ')") == "a b"


def test_job_class_dalam_rentang_band(dwh, sumber):
    """Setiap job_class yang terisi, pada pegawai maupun varian posisi, jatuh di salah satu rentang tangga band
    perusahaannya (seed ref_band_<sumber>). Nilai di luar tangga atau bukan angka tidak memperoleh band, jadi harus
    diketahui: uji dbt dalam_tangga_band memberi WARN saat run, uji ini menggagalkan `make test`."""
    for s in sumber:
        for tabel in ("employee_identification", "position_variant"):
            luar = query(dwh, f"""select m.job_class::text, count(*) from silver_{s}.{tabel}_{s} m
                                  where m.job_class is not null and not exists (
                                        select 1 from silver_{s}.band_{s} b
                                        where case when m.job_class::text ~ '^[0-9]+$' then m.job_class::text::int end
                                              between b.job_class_min and b.job_class_max)
                                  group by 1 order by 1""")
            assert luar == [], f"{s}.{tabel}: job_class di luar tangga band (nilai, baris): {luar}"
        # pegawai yang job_class-nya di dalam tangga harus benar-benar mendapat band
        assert scalar(dwh, f"""select count(*) from silver_{s}.employee_profile_{s} p
                               join silver_{s}.employee_identification_{s} i on i.id_employee = p.id_employee
                               where i.job_class is not null and p.band_name is null""") == 0, s


def test_id_employee_8_digit_dan_tidak_bentrok_antar_sumber(dwh, sumber):
    """Kunci pegawai: VARCHAR 8 digit di semua perusahaan; awalan berbeda per perusahaan sehingga tidak pernah bentrok.
    Satu-satunya id yang muncul di dua perusahaan adalah pegawai Talent Mobility (id_employee ikut orangnya)."""
    awalan = set()
    for s in sumber:
        assert scalar(dwh, f"select count(*) from silver_{s}.employee_profile_{s} where id_employee !~ '^[0-9]{{8}}$'") == 0, s
        awalan |= {(s, r[0]) for r in query(dwh, f"""select distinct left(id_employee, 2) from silver_{s}.employee_profile_{s}
                                                    where id_employee not in (select id_employee from registry_grup.int_mobilitas_id_employee
                                                                              where source_system = '{s}')""")}
    assert len({a for _, a in awalan}) == len(sumber), awalan

