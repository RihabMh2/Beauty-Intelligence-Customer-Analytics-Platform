-- grain: OBF code, current version only. No ingredients_text, no raw tag arrays. Label flags derived from labels_tags.
{{ config(alias='dim_obf_product') }}
select
    product_obf_sk, code, product_name, coalesce(brand_sk, '-1') as brand_sk, coalesce(category_sk, '-1') as category_sk, quantity,
    coalesce(labels_tags_json like '%"en:vegan"%', false) as is_vegan,
    coalesce(labels_tags_json like '%"en:organic"%', false) as is_organic,
    coalesce(labels_tags_json like '%"en:cruelty-free"%', false) as is_cruelty_free,
    'obf' as data_origin
from {{ ref('dim_product_obf') }}
where is_current
