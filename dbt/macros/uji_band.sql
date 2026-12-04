{#
  Uji generik: setiap nilai job_class yang terisi harus jatuh di salah satu rentang tangga band perusahaan itu
  (job_class_min..job_class_max pada tabel band). Nilai di luar tangga, atau yang bukan angka (mis. 4B), tidak
  memperoleh band dan muncul di sini, satu baris per nilai beserta jumlah barisnya.
  Dipasang berstatus WARN: pegawai tetap dimuat (band-nya kosong), tetapi run memberi peringatan.

    tests:
      - dalam_tangga_band: {band: ref('band_<sumber>'), config: {severity: warn}}
#}
{% test dalam_tangga_band(model, column_name, band) %}
select m.{{ column_name }}::text as job_class_di_luar_tangga, count(*) as baris
from {{ model }} m
where m.{{ column_name }} is not null
  and not exists (
        select 1 from {{ band }} b
        where case when m.{{ column_name }}::text ~ '^[0-9]+$' then m.{{ column_name }}::text::int end
              between b.job_class_min and b.job_class_max)
group by 1
{% endtest %}
