{# Mapping ABD: org_unit <- org_units (id, nama, level, induk). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0). #}
select
    {{ abd('org_units', 'id_org_unit') }}        as id_org_unit,
    {{ abd('org_units', 'org_unit_name') }}      as org_unit_name,
    {{ ke_int(abd('org_units', 'org_level')) }}  as org_level,
    {{ abd('org_units', 'id_parent_org_unit') }} as id_parent_org_unit,
    {{ kolom_teknis('abdestination') }}
from {{ source('raw_abd', 'org_units') }} r
where {{ abd('org_units', 'id_org_unit') }} is not null
