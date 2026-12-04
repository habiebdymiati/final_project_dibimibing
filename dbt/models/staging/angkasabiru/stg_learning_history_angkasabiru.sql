{#
  Mapping AB (katalog BRD 4.3): learning_history <- employee_learning (id_employee, is_mandatory, dt_completion). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0).
  is_mandatory tidak ada di API asli -> dilengkapi instance tiruan (mock); bila kosong dianggap false.
  Baris kembar identik dari sumber disatukan per pelatihan (id_learning) sebelum kolomnya dipangkas.
#}
select id_employee, is_mandatory, dt_completion, dwh_source_system, dwh_batch_id, dwh_extracted_at
from (
    -- baris kembar identik dari sumber disatukan per pelatihan (id_learning), sebelum kolomnya dipangkas
    select distinct
        {{ id_employee('angkasabiru', ab('employee_learning', 'id_employee')) }} as id_employee,
        coalesce({{ ab('employee_learning', 'id_learning') }}, 'AB-LRN-AB-' || md5(r._row_hash)) as id_learning,
        coalesce({{ ke_boolean(ab('employee_learning', 'is_mandatory')) }}, false) as is_mandatory,
        {{ ke_tanggal(ab('employee_learning', 'dt_completion')) }}        as dt_completion,
        {{ kolom_teknis('angkasabiru') }}
    from {{ source('raw_ab', 'employee_learning') }} r
    where {{ ab('employee_learning', 'learning_name') }} is not null
) x
