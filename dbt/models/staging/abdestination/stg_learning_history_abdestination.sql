{# Mapping ABD (katalog BRD 4.3): learning_history <- learning_histories (transaction/learning-histories). #}
select
    {{ id_employee('abdestination', abd('learning_histories', 'id_employee')) }} as id_employee,
    coalesce({{ ke_boolean(abd('learning_histories', 'is_mandatory')) }}, false) as is_mandatory,
    {{ ke_tanggal(abd('learning_histories', 'dt_completion')) }} as dt_completion,
    {{ kolom_teknis('abdestination') }}
from {{ source('raw_abd', 'learning_histories') }} r
where {{ abd('learning_histories', 'id_learning') }} is not null
