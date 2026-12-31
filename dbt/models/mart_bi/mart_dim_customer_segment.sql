-- grain: generated customer (pseudonymous customer_sk). PII removed: no customer_id, email, phone, home_store_id;
-- birth_year -> 10-year age band; signup_date -> signup_year. Includes the '-1' Unknown member.
{{ config(alias='dim_customer_segment') }}
select
    customer_sk, country_code, loyalty_tier, marketing_opt_in,
    cast(extract(year from signup_date) as {{ dbt.type_int() }}) as signup_year,
    case when birth_year is null then 'unknown'
         else cast(floor((extract(year from current_date) - birth_year) / 10) * 10 as {{ dbt.type_int() }}) || '-'
              || cast(floor((extract(year from current_date) - birth_year) / 10) * 10 + 9 as {{ dbt.type_int() }}) end as age_band,
    'synthetic' as data_origin
from {{ ref('dim_customer') }}
union all
select '-1', 'XX', 'unknown', null, null, 'unknown', 'unknown'
