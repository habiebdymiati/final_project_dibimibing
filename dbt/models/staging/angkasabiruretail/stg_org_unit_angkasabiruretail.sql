{#
  Mapping Angkasa Biru Retail: org_unit <- org-units (id_org_unit, org_unit_name, org_level, id_parent_org_unit apa adanya dari API).
  Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0).
#}
select
    {{ abr('org__units', 'id_org_unit') }}        as id_org_unit,
    {{ abr('org__units', 'org_unit_name') }}      as org_unit_name,
    {{ ke_int(abr('org__units', 'org_level')) }} as org_level,
    {{ abr('org__units', 'id_parent_org_unit') }} as id_parent_org_unit,
    {{ kolom_teknis('angkasabiruretail') }}
from {{ source('raw_abr', 'org__units') }} r
where {{ abr('org__units', 'id_org_unit') }} is not null
