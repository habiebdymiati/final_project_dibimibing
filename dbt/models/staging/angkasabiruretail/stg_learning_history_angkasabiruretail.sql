{#
  Mapping Angkasa Biru Retail (katalog BRD 4.3): learning_history <- gabungan trainings + learnings
  (id_employee, is_mandatory, dt_completion). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0).
    trainings : endpoint lama; tidak punya is_mandatory (NULL); dt_completion <- end_date.
    learnings : endpoint baru. API asli hanya mengirim 1 baris -> dilengkapi mock.
  id_employee kedua endpoint berisi NIP LAMA -> dipetakan ke kunci pegawai DWH.
#}
select
    {{ id_employee('angkasabiruretail', nip7(abr('trainings', 'nik'))) }} as id_employee,
    cast(null as boolean)                                 as is_mandatory,
    {{ ke_tanggal(abr('trainings', 'end_date')) }}        as dt_completion,
    {{ kolom_teknis('angkasabiruretail') }}
from {{ source('raw_abr', 'trainings') }} r
where {{ abr('trainings', 'id') }} is not null
union all
select
    {{ id_employee('angkasabiruretail', nip7(abr('learnings', 'id_employee'))) }} as id_employee,
    {{ ke_boolean(abr('learnings', 'is_mandatory')) }}    as is_mandatory,
    {{ ke_tanggal(abr('learnings', 'dt_completion')) }}   as dt_completion,
    {{ kolom_teknis('angkasabiruretail') }}
from {{ source('raw_abr', 'learnings') }} r
where {{ abr('learnings', 'id_learning') }} is not null
