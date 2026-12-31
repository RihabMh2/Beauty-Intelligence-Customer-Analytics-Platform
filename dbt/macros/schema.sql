{# Dataset mapping (ADR 05, docs/architecture/05-adr-dbt-dataset-wiring.md). The ONLY place that maps layer+domain -> dataset.

   DuckDB (local/tests): layers keep their plain names bronze/silver/gold/snapshots/private (mart_bi is the historical exception: it
   carries var('dataset_suffix') on every engine).
   BigQuery: layer+domain -> the datasets Terraform created, with var('dataset_suffix') ('_dev' | '_prod'):
     bronze  + amazon|obf|synthetic -> bronze_<domain><sfx>      silver + amazon|obf|synthetic -> silver_<domain><sfx>
     gold -> gold_core<sfx>   mart_bi -> mart_bi<sfx>   private -> private<sfx>
   Unknown layer or domain raises a compile error (no default dataset). #}
{% macro bip_dataset(layer, domain=none) -%}
    {%- set sfx = var('dataset_suffix', '') -%}
    {%- if layer == 'mart_bi' -%}{{ 'mart_bi' ~ sfx }}
    {%- elif target.type != 'bigquery' -%}
        {%- if layer in ['bronze', 'silver', 'gold', 'snapshots', 'private'] -%}{{ layer }}
        {%- else -%}{{ exceptions.raise_compiler_error("bip_dataset: unknown layer '" ~ layer ~ "'") }}{%- endif -%}
    {%- elif layer in ['bronze', 'silver'] -%}
        {%- if domain in ['amazon', 'obf', 'synthetic'] -%}{{ layer ~ '_' ~ domain ~ sfx }}
        {%- else -%}{{ exceptions.raise_compiler_error("bip_dataset: layer '" ~ layer ~ "' needs domain amazon|obf|synthetic, got '" ~ domain ~ "'") }}{%- endif -%}
    {%- elif layer == 'gold' -%}{{ 'gold_core' ~ sfx }}
    {%- elif layer == 'private' -%}{{ 'private' ~ sfx }}
    {%- else -%}{{ exceptions.raise_compiler_error("bip_dataset: unknown layer '" ~ layer ~ "'") }}{%- endif -%}
{%- endmacro %}

{# silver domain of a node (model/seed/snapshot), by name. Unmapped -> compile error. #}
{% macro bip_silver_domain(node) -%}
    {%- set n = node.name -%}
    {%- if n.startswith('silver_amazon_') or n == 'brand_synonyms' -%}amazon
    {%- elif n.startswith('silver_obf_') or n == 'silver_ingest_ledger' or n == 'snap_obf_product' -%}obf
    {%- elif n.startswith('silver_syn_') or n in ['snap_store', 'snap_promotion', 'snap_product_price'] -%}synthetic
    {%- else -%}{{ exceptions.raise_compiler_error("No BigQuery silver dataset mapped for " ~ node.resource_type ~ " '" ~ n ~ "'; add it to bip_silver_domain in macros/schema.sql") }}{%- endif -%}
{%- endmacro %}

{# Custom schema names (+schema in dbt_project.yml): silver | gold | mart_bi | snapshots. #}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}{{ target.schema }}
    {%- else -%}
        {%- set s = custom_schema_name | trim -%}
        {%- if s == 'dbt_test__audit' -%}{{ s }}{# store_failures; unused (not enabled) #}
        {%- elif target.type != 'bigquery' -%}{{ bip_dataset(s) }}
        {%- elif s in ['silver', 'snapshots'] -%}{{ bip_dataset('silver', bip_silver_domain(node) | trim) }}
        {%- elif s in ['gold', 'mart_bi'] -%}{{ bip_dataset(s) }}
        {%- else -%}{{ exceptions.raise_compiler_error("generate_schema_name: unmapped custom schema '" ~ s ~ "'") }}{%- endif -%}
    {%- endif -%}
{%- endmacro %}
