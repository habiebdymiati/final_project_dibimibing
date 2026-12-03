{#
  Metrik keberhasilan 1 - cakupan pemetaan label: untuk tiap atribut silver yang punya daftar nilai baku, berapa baris
  terisi yang nilainya ADA di daftar itu. Satu baris per (perusahaan, entitas, atribut). Daftar nilai baku di sini sama
  dengan uji accepted_values di _silver_<sumber>.yml dan DOMAIN di tests/test_harmonisasi.py.
  Perusahaan yang tabelnya kosong (mis. employee_contract Angkasa Biru) tidak punya baris untuk atribut itu.
#}
{% set daftar = [
    ('employee_profile',        'employment_status', ['aktif', 'tidak aktif']),
    ('employee_identification', 'gender',            ['L', 'P']),
    ('employee_identification', 'employment_type',   ['PKWTT', 'PKWT', 'Non Pegawai', 'Talent Mobility']),
    ('employee_contract',       'contract_type',     ['PKWTT', 'PKWT']),
    ('employee_contract',       'contract_status',   ['aktif', 'berakhir']),
    ('career_aspiration',       'aspiration_source', ['individual', 'supervisor', 'job_holder', 'unit']),
] %}
{% for entitas, atribut, nilai in daftar %}
select
    kode_sumber                              as company_code,
    cast('{{ entitas }}' as text)            as entitas,
    cast('{{ atribut }}' as text)            as atribut,
    cast('{{ nilai | join(" · ") }}' as text) as nilai_baku,
    count({{ atribut }})                     as baris_terisi,
    count(*) filter (where {{ atribut }} in ({% for n in nilai %}'{{ n }}'{% if not loop.last %}, {% endif %}{% endfor %})) as baris_sesuai
from ({{ dari_silver(entitas, atribut) }}) t
group by 1
having count({{ atribut }}) > 0
{% if not loop.last %}union all{% endif %}
{% endfor %}
