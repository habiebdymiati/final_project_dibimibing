{#
  Mapping AB: employee_position_history <- employee_position_history (id_position_history, new_nip,
  fk_position_variant_id, dt_position_start). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0).
  fk_position_variant_id: nilai API; bila kosong, HANYA baris riwayat terakhir diisi dari nominatif
  (aturannya di int_posisi_terkini_angkasabiru). Baris lama tetap apa adanya karena nominatif hanya menggambarkan satu waktu.
#}
select
    {{ ab('employee_position_history', 'id_position_history') }}    as id_position_history,
    cast({{ ab('employee_position_history', 'new_nip') }} as varchar) as new_nip,
    coalesce({{ ab('employee_position_history', 'fk_position_variant_id') }},
             case when t.id_riwayat_terakhir = {{ ab('employee_position_history', 'id_position_history') }}
                  then t.fk_position_variant_id_nominatif end) as fk_position_variant_id,
    {{ ke_tanggal(ab('employee_position_history', 'dt_position_start')) }} as dt_position_start,
    {{ kolom_teknis('angkasabiru') }}
from {{ source('raw_ab', 'employee_position_history') }} r
left join {{ ref('int_posisi_terkini_angkasabiru') }} t
       on t.new_nip = {{ ab('employee_position_history', 'new_nip') }}
where {{ ab('employee_position_history', 'id_position_history') }} is not null
