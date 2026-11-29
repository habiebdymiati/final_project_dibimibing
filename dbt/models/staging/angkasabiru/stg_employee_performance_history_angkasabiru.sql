{#
  Mapping AB: employee_performance_history <- employee_performance (id_employee, period_year, performance_score). Hanya field yang dibaca gold yang dimuat (Data Catalogue 4.0).
    performance_score = konversi dari kolom raw performance_rating lewat seed ref_performance_rating_angkasabiru
                        (75 / 100 / 110 / 120); rating yang tidak dikenal menghasilkan NULL.
#}
select
    {{ id_employee('angkasabiru', ab('employee_performance', 'id_employee')) }} as id_employee,
    {{ ke_int(ab('employee_performance', 'period_year')) }}             as period_year,
    k.performance_score                                                 as performance_score,
    {{ kolom_teknis('angkasabiru') }}
from {{ source('raw_ab', 'employee_performance') }} r
left join {{ ref('ref_performance_rating_angkasabiru') }} k
       on k.source_system = 'angkasabiru'
      and lower(k.performance_rating) = lower({{ ab('employee_performance', 'performance_rating') }})
