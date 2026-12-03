{#
  Metrik keberhasilan 4 - rekonsiliasi: jumlah pegawai aktif di silver (employee_profile berstatus aktif) dibandingkan
  dengan jumlah baris fact_employee_snapshot pada tanggal snapshot terakhir. Satu baris per perusahaan; selisih harus 0.
#}
with silver as (
    select kode_sumber as company_code, count(*) filter (where employment_status = 'aktif') as aktif_silver
    from ({{ dari_silver('employee_profile', 'employment_status') }}) p
    group by 1
),
gold as (
    select c.company_code, count(*) as aktif_gold
    from {{ ref('fact_employee_snapshot') }} s
    join {{ ref('dim_company') }} c on c.company_key = s.company_key
    where s.date_key = (select max(date_key) from {{ ref('fact_employee_snapshot') }})
    group by 1
)
select
    s.company_code,
    (select max(date_key) from {{ ref('fact_employee_snapshot') }}) as date_key,
    s.aktif_silver,
    coalesce(g.aktif_gold, 0)                   as aktif_gold,
    s.aktif_silver - coalesce(g.aktif_gold, 0)  as selisih
from silver s
left join gold g on g.company_code = s.company_code
