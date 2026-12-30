-- depends_on: {{ ref('mart_data_reliability') }}
-- depends_on: {{ ref('mart_dim_brand') }}
-- depends_on: {{ ref('mart_dim_category') }}
-- depends_on: {{ ref('mart_dim_customer_segment') }}
-- depends_on: {{ ref('mart_dim_date') }}
-- depends_on: {{ ref('mart_dim_obf_product') }}
-- depends_on: {{ ref('mart_dim_product') }}
-- depends_on: {{ ref('mart_dim_promotion') }}
-- depends_on: {{ ref('mart_dim_store') }}
-- depends_on: {{ ref('mart_fct_inventory_daily') }}
-- depends_on: {{ ref('mart_fct_obf_label_summary') }}
-- depends_on: {{ ref('mart_fct_price_history') }}
-- depends_on: {{ ref('mart_fct_promo_exposure') }}
-- depends_on: {{ ref('mart_fct_review_daily') }}
-- depends_on: {{ ref('mart_fct_sales_line') }}
-- Power BI must never see individual-level or PII columns: fails with one row per offending (table, column) in the mart_bi dataset.
{% if execute %}
{% set banned = ['reviewer_sk', 'reviewer_salt_version', 'review_id', 'user_id', 'customer_id', 'email', 'phone', 'birth_year',
                 'home_store_id', 'ingredients_text', 'upc_raw', 'review_text'] %}
{% set offenders = [] %}
{% for n in graph.nodes.values() if n.resource_type == 'model' and n.config.meta.get('layer') == 'mart' %}
  {% for c in adapter.get_columns_in_relation(ref(n.name)) if c.name | lower in banned %}
    {% do offenders.append(n.name ~ '.' ~ c.name) %}
  {% endfor %}
{% endfor %}
{% endif %}
select offender from (select cast(null as {{ dbt.type_string() }}) as offender) x where 1 = 0
{% if execute %}{% for o in offenders %} union all select '{{ o }}'{% endfor %}{% endif %}
