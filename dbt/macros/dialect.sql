{# Thin cross-engine layer. duckdb = local/test engine, bigquery = production. #}

{% macro bip_json_str(col, path) %}{{ return(adapter.dispatch('bip_json_str', 'bip')(col, path)) }}{% endmacro %}
{% macro default__bip_json_str(col, path) %}json_extract_string({{ col }}, '{{ path }}'){% endmacro %}
{% macro bigquery__bip_json_str(col, path) %}JSON_VALUE({{ col }}, '{{ path }}'){% endmacro %}

{% macro bip_json_array_str(col, path) %}{{ return(adapter.dispatch('bip_json_array_str', 'bip')(col, path)) }}{% endmacro %}
{% macro default__bip_json_array_str(col, path) %}cast(json_extract({{ col }}, '{{ path }}') as varchar){% endmacro %}
{% macro bigquery__bip_json_array_str(col, path) %}TO_JSON_STRING(JSON_QUERY({{ col }}, '{{ path }}')){% endmacro %}

{% macro bip_ts_from_ms(col) %}{{ return(adapter.dispatch('bip_ts_from_ms', 'bip')(col)) }}{% endmacro %}
{% macro default__bip_ts_from_ms(col) %}epoch_ms({{ col }}){% endmacro %}
{% macro bigquery__bip_ts_from_ms(col) %}TIMESTAMP_MILLIS({{ col }}){% endmacro %}

{% macro bip_ts_from_s(col) %}{{ return(adapter.dispatch('bip_ts_from_s', 'bip')(col)) }}{% endmacro %}
{% macro default__bip_ts_from_s(col) %}epoch_ms(({{ col }}) * 1000){% endmacro %}
{% macro bigquery__bip_ts_from_s(col) %}TIMESTAMP_SECONDS({{ col }}){% endmacro %}

{% macro bip_sha256(expr) %}{{ return(adapter.dispatch('bip_sha256', 'bip')(expr)) }}{% endmacro %}
{% macro default__bip_sha256(expr) %}sha256({{ expr }}){% endmacro %}
{% macro bigquery__bip_sha256(expr) %}TO_HEX(SHA256({{ expr }})){% endmacro %}

{% macro bip_regex_extract_all(expr, pattern) %}{{ return(adapter.dispatch('bip_regex_extract_all', 'bip')(expr, pattern)) }}{% endmacro %}
{% macro default__bip_regex_extract_all(expr, pattern) %}regexp_extract_all({{ expr }}, '{{ pattern }}'){% endmacro %}
{% macro bigquery__bip_regex_extract_all(expr, pattern) %}REGEXP_EXTRACT_ALL({{ expr }}, r'{{ pattern }}'){% endmacro %}

{% macro bip_regex_replace(expr, pattern, repl) %}{{ return(adapter.dispatch('bip_regex_replace', 'bip')(expr, pattern, repl)) }}{% endmacro %}
{% macro default__bip_regex_replace(expr, pattern, repl) %}regexp_replace({{ expr }}, '{{ pattern }}', '{{ repl }}', 'g'){% endmacro %}
{% macro bigquery__bip_regex_replace(expr, pattern, repl) %}REGEXP_REPLACE({{ expr }}, r'{{ pattern }}', '{{ repl }}'){% endmacro %}

{% macro bip_strip_accents(expr) %}{{ return(adapter.dispatch('bip_strip_accents', 'bip')(expr)) }}{% endmacro %}
{% macro default__bip_strip_accents(expr) %}strip_accents({{ expr }}){% endmacro %}
{% macro bigquery__bip_strip_accents(expr) %}REGEXP_REPLACE(NORMALIZE({{ expr }}, NFD), r'\pM', ''){% endmacro %}

{% macro bip_split_first(expr, delim) %}{{ return(adapter.dispatch('bip_split_first', 'bip')(expr, delim)) }}{% endmacro %}
{% macro default__bip_split_first(expr, delim) %}str_split({{ expr }}, '{{ delim }}')[1]{% endmacro %}
{% macro bigquery__bip_split_first(expr, delim) %}SPLIT({{ expr }}, '{{ delim }}')[SAFE_OFFSET(0)]{% endmacro %}

{# fragment placed after a comma in FROM: ", <this>" -> lateral unnest of an array column #}
{% macro bip_unnest(arr, alias) %}{{ return(adapter.dispatch('bip_unnest', 'bip')(arr, alias)) }}{% endmacro %}
{% macro default__bip_unnest(arr, alias) %}unnest({{ arr }}) as _u({{ alias }}){% endmacro %}
{% macro bigquery__bip_unnest(arr, alias) %}UNNEST({{ arr }}) AS {{ alias }}{% endmacro %}

{% macro bip_date_spine(start_date, end_date) %}{{ return(adapter.dispatch('bip_date_spine', 'bip')(start_date, end_date)) }}{% endmacro %}
{% macro default__bip_date_spine(start_date, end_date) %}select cast(d as date) as date_day from generate_series(date '{{ start_date }}', date '{{ end_date }}', interval 1 day) as t(d){% endmacro %}
{% macro bigquery__bip_date_spine(start_date, end_date) %}select d as date_day from unnest(generate_date_array(date '{{ start_date }}', date '{{ end_date }}')) as d{% endmacro %}

{% macro bip_epoch_ts(col) %}{{ return(adapter.dispatch('bip_epoch_ts', 'bip')(col)) }}{% endmacro %}
{% macro default__bip_epoch_ts(col) %}epoch_ms(({{ col }}) * 1000){% endmacro %}
{% macro bigquery__bip_epoch_ts(col) %}TIMESTAMP_SECONDS({{ col }}){% endmacro %}

{# ---- business normalisation (same on both engines) ---- #}
{% macro bip_norm_barcode(expr) -%}
nullif(ltrim({{ bip_regex_replace('cast(' ~ expr ~ ' as ' ~ dbt.type_string() ~ ')', '[^0-9]', '') }}, '0'), '')
{%- endmacro %}

{% macro bip_norm_brand(expr) -%}
nullif(trim({{ bip_regex_replace(bip_regex_replace('lower(' ~ bip_strip_accents(expr) ~ ')', '[^a-z0-9]+', ' '), ' +', ' ') }}), '')
{%- endmacro %}

{% macro bip_sk(parts) -%}
{{ bip_sha256("coalesce(cast(" ~ parts | join(" as " ~ dbt.type_string() ~ "), '') || '|' || coalesce(cast(") ~ " as " ~ dbt.type_string() ~ "), '')") }}
{%- endmacro %}

{% macro bip_star_except(cols) %}{{ return(adapter.dispatch('bip_star_except', 'bip')(cols)) }}{% endmacro %}
{% macro default__bip_star_except(cols) %}* exclude ({{ cols | join(', ') }}){% endmacro %}
{% macro bigquery__bip_star_except(cols) %}* except ({{ cols | join(', ') }}){% endmacro %}
