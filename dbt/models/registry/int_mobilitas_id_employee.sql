{#
  Pegawai Talent Mobility (diperbantukan antar perusahaan grup) TETAP satu orang dengan satu id_employee.
  Di perusahaan baru ia mendapat nomor pegawai (new_nip) baru, dan old_nip-nya berisi new_nip di perusahaan lama.
  Model ini memetakan nomor pegawai di perusahaan TUJUAN ke id_employee yang sudah dimiliki di perusahaan ASAL,
  sehingga macro id_employee() mengembalikan id yang sama di kedua perusahaan.

  Sebuah baris dianggap pindahan hanya bila DUA syarat terpenuhi: nomor lama (old_nip; pada HRIS ABR dibawa kolom
  previous_nip karena old_nip di sana adalah nomor pegawai ABR sendiri) sama dengan nomor pegawai di perusahaan
  lain, DAN nomor KTP (id_nik) keduanya sama. Syarat KTP mencegah old_nip yang kebetulan mirip ikut terpetakan.

  Perpindahan berantai (A -> B -> C): id_employee selalu milik perusahaan PERTAMA. Rantai ditelusuri mundur sampai
  ke akarnya, supaya orang yang berpindah lebih dari sekali tetap ber-id_employee sama di semua perusahaan.
  source_system_asal dan nip_asal tetap berisi perusahaan dan nomor tepat sebelum perpindahan itu.
#}
{{ config(schema='registry_grup', materialized='table') }}
with recursive pegawai as (
    select cast('angkasabiru' as text) as source_system,
           {{ ab('employee_profile', 'new_nip', 'p') }}          as nip,
           {{ ab('employee_profile', 'old_nip', 'p') }}          as nip_asal,
           {{ ab('employee_identification', 'id_nik', 'i') }}    as id_nik
    from {{ source('raw_ab', 'employee_profile') }} p
    join {{ source('raw_ab', 'employee_identification') }} i
      on {{ ab('employee_identification', 'id_employee', 'i') }} = {{ ab('employee_profile', 'new_nip', 'p') }}
    union all
    select cast('angkasabiruretail' as text),
           {{ abr('employee__profile', 'old_nip', 'p') }},
           {{ abr('employee__profile', 'previous_nip', 'p') }},
           {{ abr('employee__personal__details', 'id_nik', 'i') }}
    from {{ source('raw_abr', 'employee__profile') }} p
    join {{ source('raw_abr', 'employee__personal__details') }} i
      on {{ abr('employee__personal__details', 'id_employee', 'i') }} = {{ abr('employee__profile', 'id_employee', 'p') }}
    union all
    select cast('abdestination' as text),
           {{ abd('employee_profiles', 'new_nip', 'p') }},
           {{ abd('employee_profiles', 'old_nip', 'p') }},
           {{ abd('employee_identifications', 'id_nik', 'i') }}
    from {{ source('raw_abd', 'employee_profiles') }} p
    join {{ source('raw_abd', 'employee_identifications') }} i
      on {{ abd('employee_identifications', 'id_employee', 'i') }} = {{ abd('employee_profiles', 'new_nip', 'p') }}
),
registri as (
    select source_system, nip, id_employee from {{ ref('registry_id_employee_angkasabiru') }}
    union all select source_system, nip, id_employee from {{ ref('registry_id_employee_angkasabiruretail') }}
    union all select source_system, nip, id_employee from {{ ref('registry_id_employee_abdestination') }}
),
-- satu baris per perpindahan: nomor di perusahaan tujuan -> nomor di perusahaan tepat sebelumnya
pindah as (
    select t.source_system, t.nip, a.source_system as source_system_asal, a.nip as nip_asal
    from pegawai t
    join pegawai a
      on a.nip = t.nip_asal
     and a.source_system <> t.source_system
     and a.id_nik = t.id_nik
    where t.nip is not null and t.id_nik is not null
),
-- telusuri mundur: bila perusahaan asal ternyata juga hasil perpindahan, lanjut ke asalnya (dibatasi 10 langkah)
rantai as (
    select source_system, nip, source_system_asal, nip_asal,
           source_system_asal as source_system_akar, nip_asal as nip_akar, 1 as langkah
    from pindah
    union all
    select r.source_system, r.nip, r.source_system_asal, r.nip_asal,
           p.source_system_asal, p.nip_asal, r.langkah + 1
    from rantai r
    join pindah p on p.source_system = r.source_system_akar and p.nip = r.nip_akar
    where r.langkah < 10
),
akar as (
    select distinct on (source_system, nip) *
    from rantai
    order by source_system, nip, langkah desc
)
select
    k.source_system,
    k.nip,
    r.id_employee,
    k.source_system_asal,
    k.nip_asal
from akar k
join registri r
  on r.source_system = k.source_system_akar
 and r.nip = k.nip_akar
