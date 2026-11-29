{# Mapping AB: job_function <- job_functions (id_job_function, job_function_name). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0). #}
select
    {{ ab('job_functions', 'id_job_function') }}   as id_job_function,
    upper({{ ab('job_functions', 'job_function_name') }}) as job_function_name,
    {{ kolom_teknis('angkasabiru') }}
from {{ source('raw_ab', 'job_functions') }} r
where {{ ab('job_functions', 'id_job_function') }} is not null
