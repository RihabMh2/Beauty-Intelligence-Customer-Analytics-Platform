{# Use the custom schema name verbatim (bronze/silver/gold/snapshots), no <target>_ prefix.
   Exception: the Power BI dataset gets the environment suffix: mart_bi + var('dataset_suffix') -> mart_bi_dev / mart_bi_prod. #}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}{{ target.schema }}
    {%- elif custom_schema_name | trim == 'mart_bi' -%}{{ 'mart_bi' ~ var('dataset_suffix', '') }}
    {%- else -%}{{ custom_schema_name | trim }}{%- endif -%}
{%- endmacro %}
