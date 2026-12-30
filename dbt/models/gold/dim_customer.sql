-- grain: 1 row per generated customer. PII columns carry policy tags (see schema.yml). Never linked to Amazon user_id.
select
    {{ bip_sk(['customer_id']) }} as customer_sk,
    customer_id, email, phone, country_code, birth_year, signup_date, loyalty_tier, marketing_opt_in, home_store_id,
    _source_system, _generator_version, _seed
from {{ ref('silver_syn_customers') }}
