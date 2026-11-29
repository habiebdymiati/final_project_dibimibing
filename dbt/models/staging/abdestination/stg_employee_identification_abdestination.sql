{# Mapping ABD: employee_identification <- employee_identifications (nama kolom sama dengan target). #}
select
    {{ id_employee('abdestination', abd('employee_identifications', 'id_employee')) }} as id_employee,
    {{ ke_tanggal(abd('employee_identifications', 'dt_birth')) }}         as dt_birth,
    {{ ke_tanggal(abd('employee_identifications', 'dt_start_work')) }}    as dt_start_work,
    {{ ke_tanggal(abd('employee_identifications', 'dt_grade_start')) }}   as dt_grade_start,
    {{ abd('employee_identifications', 'employment_type') }}              as employment_type,
    {{ abd('employee_identifications', 'job_class') }}                    as job_class,
    {{ abd('employee_identifications', 'gender') }}                       as gender,
    {{ kolom_teknis('abdestination') }}
from {{ source('raw_abd', 'employee_identifications') }} r
where {{ abd('employee_identifications', 'id_employee') }} is not null
