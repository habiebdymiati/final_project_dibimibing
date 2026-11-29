{#
  Mapping Angkasa Biru Retail (katalog BRD 4.5): competency_assessment <- assessment_results
  (id_employee, job_fit_score, dt_assessment). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0).
    job_fit_score <- hasil_ases (turunan): nilai angka dipakai langsung; hasil kategorikal dipetakan ke
                     skor 0-100 (Disarankan 90, Memenuhi Persyaratan 85, Disarankan dengan Pengembangan 75,
                     Memenuhi Persyaratan dengan Catatan 70, Dipertimbangkan 60, Belum Memenuhi Persyaratan 45,
                     Belum Sesuai dengan Kriteria Jabatan Saat Ini 40).
    dt_assessment <- berlaku_dari
  id_employee: nik endpoint ini berisi NIP LAMA -> dipetakan ke kunci pegawai DWH.
#}
select
    {{ id_employee('angkasabiruretail', nip7(abr('assessment_results', 'nik'))) }} as id_employee,
    coalesce({{ ke_desimal(abr('assessment_results', 'hasil_ases')) }},
             case lower({{ abr('assessment_results', 'hasil_ases') }})
                  when 'disarankan'                                    then 90
                  when 'memenuhi persyaratan'                          then 85
                  when 'disarankan dengan pengembangan'                then 75
                  when 'memenuhi persyaratan dengan catatan'           then 70
                  when 'dipertimbangkan'                               then 60
                  when 'belum memenuhi persyaratan'                    then 45
                  when 'belum sesuai dengan kriteria jabatan saat ini' then 40
                  when 'sudah sesuai dengan kriteria jabatan saat ini' then 85
                  when 'sesuai dengan kriteria jabatan saat ini'       then 85
                  when 'kurang disarankan'                             then 50
                  when 'tidak disarankan'                              then 35
             end)                                                    as job_fit_score,
    {{ ke_tanggal(abr('assessment_results', 'berlaku_dari')) }}      as dt_assessment,
    {{ kolom_teknis('angkasabiruretail') }}
from {{ source('raw_abr', 'assessment_results') }} r
where {{ abr('assessment_results', 'id') }} is not null
