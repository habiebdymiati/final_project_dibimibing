{#
  Mapping Angkasa Biru Retail: employee_position_history <- position_histories (endpoint lama). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0).
    id_position_history <- id;  new_nip <- nik (NIP lama; nol di depan dikembalikan);  fk_position_variant_id <- position_code;
    dt_position_start <- start_date.
#}
select
    {{ abr('position_histories', 'id') }}            as id_position_history,
    cast({{ nip7(abr('position_histories', 'nik')) }} as varchar) as new_nip,
    {{ abr('position_histories', 'position_code') }} as fk_position_variant_id,
    {{ ke_tanggal(abr('position_histories', 'start_date')) }} as dt_position_start,
    {{ kolom_teknis('angkasabiruretail') }}
from {{ source('raw_abr', 'position_histories') }} r
where {{ abr('position_histories', 'id') }} is not null
