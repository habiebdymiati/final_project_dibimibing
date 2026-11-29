{#
  Mapping Angkasa Biru Retail: employee_performance_history <- performances (endpoint lama). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0).
    id_employee <- nik;  period_year <- year;  performance_score <- performance_nilai (skala 0-5 dari API).
#}
select
    {{ id_employee('angkasabiruretail', nip7(abr('performances', 'nik'))) }} as id_employee,
    {{ ke_int(abr('performances', 'year')) }} as period_year,
    {{ ke_desimal(abr('performances', 'performance_nilai')) }} as performance_score,
    {{ kolom_teknis('angkasabiruretail') }}
from {{ source('raw_abr', 'performances') }} r
where {{ abr('performances', 'id') }} is not null
