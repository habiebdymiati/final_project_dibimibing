{#
  Metrik keberhasilan 2 - konsistensi lintas perusahaan: tiap kolom silver harus ADA di semua perusahaan dengan TIPE
  yang sama. Dibaca dari struktur foreign table fdw_silver_<sumber> (cermin silver di Data Hub), jadi yang diukur adalah
  tabel yang benar-benar terbangun. Satu baris per (entitas, kolom).
#}
{% set sumber = var('gold_sources').keys() | list %}
-- depends_on: {{ ref('dim_company') }}
with kolom as (
    select
        substr(c.table_schema, length('fdw_silver_') + 1)                                             as sumber,
        left(c.table_name, length(c.table_name) - length(substr(c.table_schema, length('fdw_silver_') + 1)) - 1) as entitas,
        c.column_name                                                                                as kolom,
        c.data_type                                                                                  as tipe
    from information_schema.columns c
    where c.table_schema in ({% for s in sumber %}'fdw_silver_{{ s }}'{% if not loop.last %}, {% endif %}{% endfor %})
)
select
    entitas,
    kolom,
    count(distinct sumber)                                         as jumlah_perusahaan,
    count(distinct tipe)                                           as jumlah_tipe,
    min(tipe)                                                      as tipe,
    (count(distinct sumber) = {{ sumber | length }} and count(distinct tipe) = 1) as konsisten
from kolom
group by 1, 2
