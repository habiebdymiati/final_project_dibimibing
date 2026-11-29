{#
  Mapping Angkasa Biru Retail: employee_identification <- employee-personal-details (nama kolom sama dengan target). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0).
  id_employee : kunci pegawai DWH dari registri; endpoint ini memakai ID sistem baru, jadi NIP lamanya diambil dari
                employee-profile (id_employee yang sama).
  job_class   : apa adanya dari API (bisa memuat kelas berhuruf seperti 4B).  gender: diseragamkan ke L / P.
#}
select
    {{ id_employee('angkasabiruretail', abr('employee__profile', 'old_nip', 'p')) }} as id_employee,
    {{ ke_tanggal(abr('employee__personal__details', 'dt_birth')) }}              as dt_birth,
    {{ ke_tanggal(abr('employee__personal__details', 'dt_start_work')) }}         as dt_start_work,
    {{ ke_tanggal(abr('employee__personal__details', 'dt_grade_start')) }}        as dt_grade_start,
    {{ abr('employee__personal__details', 'employment_type') }} as employment_type,
    {{ abr('employee__personal__details', 'job_class') }}       as job_class,
    {{ baku('angkasabiruretail', 'gender', abr('employee__personal__details', 'gender')) }} as gender,
    {{ kolom_teknis('angkasabiruretail') }}
from {{ source('raw_abr', 'employee__personal__details') }} r
join {{ source('raw_abr', 'employee__profile') }} p
  on {{ abr('employee__profile', 'id_employee', 'p') }} = {{ abr('employee__personal__details', 'id_employee') }}
