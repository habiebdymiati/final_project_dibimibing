{#
  Lima metrik keberhasilan proyek: target dan HASIL TERUKUR pada run terakhir. Satu baris per metrik; dibaca dashboard
  Metabase "Gold · Metrik Keberhasilan".
    1 cakupan pemetaan label    : monitor_cakupan_label        (baris sesuai nilai baku / baris terisi)   target >= 99%
    2 konsistensi lintas perusahaan : monitor_konsistensi_struktur (kolom silver yang ada dan bertipe sama)  target 100%
    3 cakupan sumber             : perusahaan yang punya pegawai di snapshot gold terakhir                 target semua
    4 rekonsiliasi               : monitor_rekonsiliasi         (selisih pegawai aktif silver vs gold)       target 0
    5 efisiensi pelaporan        : jumlah tabel fakta yang harus dibaca untuk laporan pegawai lintas perusahaan = 1.
                                   Ini sifat rancangan (satu fakta gabungan ber-company_key), bukan hasil ukur per run.
#}
{% set n_sumber = var('gold_sources') | length %}
with label as (
    select 100.0 * sum(baris_sesuai) / nullif(sum(baris_terisi), 0) as pct from {{ ref('monitor_cakupan_label') }}
),
struktur as (
    select 100.0 * count(*) filter (where konsisten) / nullif(count(*), 0) as pct from {{ ref('monitor_konsistensi_struktur') }}
),
sumber as (
    select count(*) filter (where aktif_gold > 0) as n from {{ ref('monitor_rekonsiliasi') }}
),
rekon as (
    select sum(abs(selisih)) as n, max(date_key) as date_key from {{ ref('monitor_rekonsiliasi') }}
)
select 1 as urutan, cast('Cakupan pemetaan label' as text) as metrik,
       cast('Baris silver yang nilainya ada di daftar nilai baku' as text) as cara_mengukur,
       cast('≥ 99%' as text) as target, round(l.pct, 2) as hasil_angka,
       replace(round(l.pct, 2)::text, '.', ',') || '%' as hasil, coalesce(l.pct >= 99, false) as tercapai, r.date_key as diukur_pada
from label l cross join rekon r
union all
select 2, 'Konsistensi lintas perusahaan', 'Kolom silver yang ada di semua perusahaan dengan tipe yang sama',
       '100%', round(s.pct, 2), replace(round(s.pct, 2)::text, '.', ',') || '%', coalesce(s.pct = 100, false), r.date_key
from struktur s cross join rekon r
union all
select 3, 'Cakupan sumber', 'Perusahaan yang datanya sampai gold layer',
       '{{ n_sumber }} dari {{ n_sumber }}', s.n, s.n || ' dari {{ n_sumber }}', s.n = {{ n_sumber }}, r.date_key
from sumber s cross join rekon r
union all
select 4, 'Rekonsiliasi', 'Selisih jumlah pegawai aktif antara silver dan gold',
       '0', r.n, r.n::text, r.n = 0, r.date_key
from rekon r
union all
select 5, 'Efisiensi pelaporan', 'Jumlah query untuk laporan pegawai lintas perusahaan (satu fakta gabungan)',
       '1 query', 1, '1 query', true, r.date_key
from rekon r
