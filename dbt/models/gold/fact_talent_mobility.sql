{#
  Perpindahan Talent Mobility (pegawai diperbantukan antar perusahaan grup). Orangnya satu dengan SATU id_employee: di perusahaan
  TUJUAN ia mendapat nomor pegawai baru (new_nip) dan old_nip berisi new_nip-nya di perusahaan ASAL; di perusahaan
  asal catatannya non-aktif (tinggal record history). id_employee dijaga tetap sama oleh registri DWH
  (int_mobilitas_id_employee: old_nip cocok dengan nomor pegawai di perusahaan lain DAN nomor KTP sama).
  employment_type bukan penanda: pegawai Talent Mobility berstatus PKWTT.

  Grain: satu baris per PERPINDAHAN, bukan per orang. Orang yang berpindah lebih dari sekali (A -> B -> C) punya satu baris
  untuk tiap perpindahan, semuanya ber-id_employee sama:
    talent_mobility_key : id_employee | kode perusahaan tujuan | new_nip di perusahaan tujuan. Nomor pegawai unik di dalam
                          satu perusahaan, jadi kunci ini unik per perpindahan dan tidak bergeser ketika ada perpindahan baru.
    mobility_sequence   : urutan perpindahan orang itu (1 = pertama), menurut tanggal mulai di perusahaan tujuan.
    is_current          : true pada perpindahan ke perusahaan tempatnya aktif sekarang; perpindahan lama bernilai false.
#}
with profil as (
    {{ dari_silver('employee_profile', 'id_employee, new_nip, old_nip, full_name, employment_status') }}
),
identitas as (
    {{ dari_silver('employee_identification', 'id_employee, dt_start_work') }}
),
gabung as (
    select p.kode_sumber, p.id_employee, p.new_nip, p.old_nip, p.full_name, p.employment_status, i.dt_start_work
    from profil p
    left join identitas i on i.source_system_code = p.source_system_code and i.id_employee = p.id_employee
)
select
    t.id_employee || '|' || t.kode_sumber || '|' || t.new_nip as talent_mobility_key,
    t.id_employee                       as id_employee,
    cast(row_number() over (partition by t.id_employee
                            order by t.dt_start_work nulls last, t.kode_sumber, t.new_nip) as integer) as mobility_sequence,
    t.new_nip                           as new_nip,
    t.old_nip                           as old_nip,
    t.full_name                         as full_name,
    a.kode_sumber                       as company_origin_code,
    t.kode_sumber                       as company_current_code,
    a.dt_start_work                     as dt_start_origin,
    t.dt_start_work                     as dt_mobility_start,
    coalesce(t.employment_status = 'aktif', false) as is_current
from gabung t
join gabung a
  on a.id_employee = t.id_employee
 and a.kode_sumber <> t.kode_sumber
 and a.new_nip = t.old_nip
where a.employment_status <> 'aktif'
