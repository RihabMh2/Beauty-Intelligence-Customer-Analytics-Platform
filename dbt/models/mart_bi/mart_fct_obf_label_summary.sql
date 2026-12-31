-- grain: label x category x brand (current OBF products). Aggregate: product_count.
{{ config(alias='fct_obf_label_summary') }}
select
    label, coalesce(p.category_sk, '-1') as category_sk, coalesce(p.brand_sk, '-1') as brand_sk,
    count(distinct p.code) as product_count, 'obf' as data_origin
from {{ ref('dim_product_obf') }} p,
     {{ bip_unnest(bip_regex_extract_all('p.labels_tags_json', '[a-z]{2}:[^"]+'), 'label') }}
where p.is_current
group by 1, 2, 3
