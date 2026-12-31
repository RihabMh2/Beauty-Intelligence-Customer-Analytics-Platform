# KPI catalogue — Beauty Intelligence & Customer Analytics Platform

Status: draft v1 (T4 / RIH-6). Owner of definitions: Senior Data Analyst. Table owners: Senior Data Engineer (`mart_bi`).
Nothing in this file was executed against data: formulas are specifications; reference SQL for QC is in section 10 (not run).

## 0. Ground rules (apply to every KPI)
1. **Three data domains, never silently mixed.**
   | Domain | Tag in report | Real/generated | Period |
   | --- | --- | --- | --- |
   | Amazon Reviews 2023 (reviews, product catalogue, list price) | `Amazon (real, frozen Sep 2023)` | real, licence unclear (R1) | 1996 → Sep 2023 |
   | Open Beauty Facts (OBF) | `OBF (real, ODbL)` | real, mostly EU | nightly export, SCD2 from first load |
   | Generator (customers, stores, orders, stock, promotions, price history) | `GENERATED DATA` | **synthetic**, seed-based | recent period, no real correlation with Amazon reviews (R5) |
2. **Brand is the only cross-source pivot.** Product-level Amazon↔OBF match is 0.26 % of Amazon items with a UPC (159 items, 0.14 % of all items; measured, `01-source-verification.md` §3). No KPI may assume a merged product.
3. **No cross-domain time comparison** (e.g. rating vs sales on the same month) — the periods do not overlap by construction.
4. **Currency**: generated prices are `EUR` by modelling choice; Amazon list prices are source prices (USD in the original dataset, unconverted) and null for ~81 % of the All_Beauty sample. Never sum or compare the two.
5. **No individual-level reviewer data**: `reviewer_sk`, `user_id`, review text, e-mail, phone are not exposed to Power BI (R4).
6. "Grain" = the grain at which the KPI is stored/computed; every KPI is additive-safe only where stated.
7. Source tables are the proposed `mart_bi` contract (see `powerbi-model.md` §2). Gold lineage in the *Gold source* column.

Columns: **ID · KPI · Business definition · Formula · Grain/filters · mart_bi table (gold source) · Caveats**. Owner for all = Data Analyst unless stated.

## 1. Products, brands, categories (domain: Amazon + OBF)
| ID | KPI | Definition | Formula | Grain / filters | Table | Caveats |
| --- | --- | --- | --- | --- | --- | --- |
| P01 | Amazon products | Distinct Amazon catalogue items | `DISTINCTCOUNT(dim_product[parent_asin])` | product | `dim_product` (`dim_product_amazon`) | All_Beauty = 112,590 items measured; Beauty_and_Personal_Care not loaded unless T1 config says so |
| P02 | OBF products (current) | Non-deleted current OBF codes | `COUNTROWS(FILTER(dim_obf_product, is_current))` | OBF code | `dim_obf_product` | 86,133 at profiling (2026-12-30). Deletions only seen via full export (R6) |
| P03 | Active brands | Brands with ≥1 product in the selected source | `DISTINCTCOUNT(dim_brand[brand_sk])` in context | brand | `dim_brand` | Local run: 40,078 brands. Normalisation/synonyms table incomplete → duplicates possible |
| P04 | Brands in both sources | Brands with `in_amazon` and `in_obf` | `COUNTROWS(FILTER(dim_brand, in_amazon && in_obf))` | brand | `dim_brand` | Local run: 1,644. Only valid cross-source overlap measure |
| P05 | Brand cross-source coverage % | P04 / brands in Amazon | `DIVIDE(P04, COUNTROWS(FILTER(dim_brand,in_amazon)))` | brand | `dim_brand` | Depends on synonym quality |
| P06 | Product match rate (Amazon→OBF) | Share of Amazon items with an exact barcode match in OBF | `DIVIDE(matched items, items with barcode)` | product | `dim_product[has_obf_match]`, `has_barcode` | Expected ≈0.26 % (measured). Display as reliability KPI , not performance (see Q06) |
| P07 | Products per category | Items per category | `DISTINCTCOUNT(parent_asin)` by `dim_category` | category × source | `dim_category` | Amazon = `main_category` only (All_Beauty `categories` empty); OBF = first `categories_tags`; no cross-source hierarchy |
| P08 | Attribute completeness % | Share of products with attribute non-null (brand, category, barcode, ingredients, skin type …) | `DIVIDE(COUNTROWS(non-null), COUNTROWS)` | product | `dim_product`, `dim_obf_product` | OBF fill rates (sample): brand 83 %, categories 54 %, ingredients 54 % |
| P09 | Top brands by item count | Ranking | `RANKX(ALL(dim_brand[brand_name]), [P01 or P02])` | brand | `dim_brand` | Top-N visual filter |

## 2. Reviews & satisfaction (domain: Amazon, real)
| ID | KPI | Definition | Formula | Grain / filters | Table | Caveats |
| --- | --- | --- | --- | --- | --- | --- |
| S01 | Review count | Reviews | `SUM(fct_review_daily[review_count])` | product × day × rating | `fct_review_daily` (`fct_review`) | Aggregated; no reviewer id. All_Beauty 694,252 distinct after de-dup (measured) |
| S02 | Average rating | Review-weighted mean rating | `DIVIDE(SUMX(fct_review_daily, rating × review_count), SUM(review_count))` | same | `fct_review_daily` | Never average of averages. `dim_product[average_rating]` is Amazon's own static field: use only for catalogue display |
| S03 | % positive (4–5★) | Share of reviews rating ≥4 | `DIVIDE(CALCULATE([S01], rating>=4), [S01])` | rating | `fct_review_daily` | |
| S04 | % negative (1–2★) | | `DIVIDE(CALCULATE([S01], rating<=2), [S01])` | rating | idem | |
| S05 | Satisfaction index (net) | %positive − %negative | `[S03] - [S04]` | | idem | Range −1..+1; explainable alternative to NPS (not NPS) |
| S06 | Rating distribution | Count per 1–5★ | `[S01]` by `rating` | rating | idem | `accepted_values` 1–5 tested in dbt |
| S07 | Verified-purchase share | | `DIVIDE(SUM(verified_count), [S01])` | | idem | |
| S08 | Helpful votes per review | | `DIVIDE(SUM(helpful_vote_sum), [S01])` | | idem | |
| S09 | Average review length | Chars of text | `DIVIDE(SUM(text_length_sum), [S01])` | | idem | Text itself never exposed |
| S10 | Reviewed products | Products with ≥1 review in context | `DISTINCTCOUNT(fct_review_daily[product_sk])` | | idem | |
| S11 | Brand rating (min-volume) | Avg rating per brand shown only when `[S01] ≥ threshold` (parameter, default 30) | `IF([S01]>=[Min reviews], [S02])` | brand | idem + `dim_brand` | Prevents small-sample rankings |
| S12 | Rating YoY change | Δ average rating vs same period prior year | `[S02] - CALCULATE([S02], SAMEPERIODLASTYEAR(dim_date[date_day]))` | month/year | idem | Frozen data: last period Sep 2023 (partial month) |

## 3. Consumer trends (domain: Amazon reviews + OBF)
| ID | KPI | Definition | Formula | Grain | Table | Caveats |
| --- | --- | --- | --- | --- | --- | --- |
| T01 | Review volume trend | S01 by month | `[S01]` over `dim_date[month_start]` | month | `fct_review_daily` | Reviews ≠ sales; 2020+ pandemic effects |
| T02 | Category share of reviews | Category reviews / total reviews | `DIVIDE([S01], CALCULATE([S01], ALL(dim_category)))` | category | idem | Amazon `main_category` only |
| T03 | Brand momentum | Reviews last 12 months of data vs previous 12 | `DIVIDE([S01 L12M], [S01 P12M]) - 1` | brand | idem | Anchored on `MAX(date)` of the data, not `TODAY()` (frozen at Sep 2023) |
| T04 | Rating trend by category | S02 by quarter × category | | quarter | idem | |
| T05 | OBF label prevalence | Share of current OBF products carrying a label tag (e.g. vegan, organic, cruelty-free) | `DIVIDE(SUM(product_count), SUM(total_in_context))` | label × category × brand | `fct_obf_label_summary` (from `labels_tags_json`) | Labels filled for ~30 % of products; EU-biased. A prevalence snapshot, not a trend |
| T06 | OBF catalogue additions (by first-seen date) | New OBF codes by month first loaded | `COUNTROWS(dim_obf_product[valid_from first version])` | month | `dim_obf_product` | **First-seen = our first load, not OBF creation date**; do not present as market trend until history accumulates |

## 4. Orders, sales, commercial performance (domain: **GENERATED**)
All visuals carry the "GENERATED DATA" label. Source: `fct_sales_line`. Statuses: only lines whose `order_status` is in the "valid" set (parameter `Valid statuses`, default = completed/shipped as defined by the generator; confirm with Data Engineer).

| ID | KPI | Definition | Formula | Grain | Table | Caveats |
| --- | --- | --- | --- | --- | --- | --- |
| C01 | Gross sales | Σ unit_price × quantity | `SUM(fct_sales_line[gross_amount])` | order line | `fct_sales_line` | EUR (modelling choice) |
| C02 | Discount amount | | `SUM(discount_amount)` | line | idem | `discount ≤ gross` tested |
| C03 | Net sales | Gross − discount | `SUM(net_amount)` | line | idem | Order total = Σ lines tested in dbt |
| C04 | Orders | Distinct orders | `DISTINCTCOUNT(order_id)` | order | idem | |
| C05 | Units sold | | `SUM(quantity)` | | idem | |
| C06 | Average order value (AOV) | Net sales / orders | `DIVIDE([C03],[C04])` | order | idem | |
| C07 | Units per order | | `DIVIDE([C05],[C04])` | | idem | |
| C08 | Discount rate | Discount / gross | `DIVIDE([C02],[C01])` | | idem | |
| C09 | Active customers | Distinct `customer_sk` with ≥1 order | `DISTINCTCOUNT(customer_sk)` | | idem | Generated customers only |
| C10 | Repeat-customer rate | Customers with ≥2 orders / active customers | `DIVIDE(COUNTROWS(FILTER(VALUES(customer_sk), [C04]>=2)), [C09])` | customer | idem | Iterator over customers: check performance at 200k customers |
| C11 | Net sales growth (MoM / YoY) | | `DIVIDE([C03]-[C03 PY],[C03 PY])` | month | idem | Generator has Q4 uplift by construction |
| C12 | Net sales by store / country / channel | | `[C03]` | store, channel | `fct_sales_line`+`dim_store` | Store attributes point-in-time via `store_version_sk` (SCD2) |
| C13 | Sales by brand / category | Join via Amazon product → brand | `[C03]` by `dim_brand` | | idem | Generated catalogue = Amazon items; synthetic quantities ≠ real demand |
| C14 | Net sales per loyalty tier | | `[C03]` by `dim_customer_segment[loyalty_tier]` | | idem | |
| C15 | Share of revenue top 10 % products (concentration) | Pareto | DAX window/RANKX; see model doc | product | idem | Zipf-like popularity by generator design |
| C16 | Brand satisfaction vs sales (bridge KPI) | S02 (Amazon) next to C03 (generated) per brand | two independent measures on the brand axis | brand | both facts | **Illustrative only**: no real correlation exists (R5). Tooltip must say so |

## 5. Stock & availability (domain: **GENERATED**)
| ID | KPI | Definition | Formula | Grain | Table | Caveats |
| --- | --- | --- | --- | --- | --- | --- |
| I01 | Units on hand | Stock at the **last day in context** (semi-additive) | `CALCULATE(SUM(on_hand_qty), LASTDATE(dim_date[date_day]))` | product × store × day | `fct_inventory_daily` | Not summable over time |
| I02 | Units on order | idem with `on_order_qty` | | | idem | |
| I03 | Stock-out rate | Stocked product-store-days that are out of stock / all product-store-days | `DIVIDE(SUM(stockout_flag), COUNTROWS(fct_inventory_daily))` | | idem | Flag is `is_stockout` cast to 0/1 in mart |
| I04 | Availability rate | 1 − I03 | | | idem | |
| I05 | Stock cover (days) | On hand / average daily units sold over last 28 days | `DIVIDE([I01], [Avg daily units 28d])` | product × store | inventory + sales | Orders and inventory are independent generated tables → treat as indicative; blank when no sales |
| I06 | Products out of stock (current) | Distinct products with on_hand = 0 on last day | | | idem | |
| I07 | Overstock units | On hand where cover > threshold (parameter, default 90 d) | | | idem | |
| I08 | Lost-sales proxy | Avg daily net sales × stock-out days | | product | idem + sales | **Estimate, label as such**; method not validated |

## 6. Prices & promotions (domain: **GENERATED**; Amazon list price only as reference)
| ID | KPI | Definition | Formula | Grain | Table | Caveats |
| --- | --- | --- | --- | --- | --- | --- |
| R01 | Current price | Price whose validity covers the last date in context | `CALCULATE(MAX(price), valid_from<=d, valid_to>d or null)` | product | `fct_price_history` | SCD2; `valid_to` exclusive |
| R02 | Price changes | Count of price versions started in context | `COUNTROWS(fct_price_history)` in date ctx on `valid_from` | | idem | |
| R03 | Average price change % | | `AVERAGEX(…, price/prev_price-1)` | | idem (`prev_price` precomputed in mart) | |
| R04 | Realised price vs list price | Net sales / gross sales per unit | `DIVIDE([C03],[C01])` | | sales | = 1 − C08 |
| R05 | Active promotions | Promotions with ≥1 active day in context | `DISTINCTCOUNT(fct_promo_exposure[promotion_sk])` | | `fct_promo_exposure` | |
| R06 | Promoted product-days | Σ exposure rows | `COUNTROWS(fct_promo_exposure)` | product × promo × day | idem | |
| R07 | Promotion coverage % | Promoted product-days / product-days | | | idem | |
| R08 | Promo sales uplift | Net sales/day of promoted products during promo vs same products' baseline outside promo | measure uses `flag_on_promo` on `fct_sales_line` | product | sales + exposure | Generator may not model uplift; interpret as sanity check. Flag `on_promo` must be computed in mart (order_date ∈ exposure) |
| R09 | Average discount % on promoted lines | | `DIVIDE([C02],[C01])` filtered `on_promo` | | sales | |
| R10 | Amazon list price distribution | Median/avg `list_price` by brand | | product | `dim_product` | 81 % null in sample → always show coverage (Q08) and "n priced" |

## 7. Data reliability (domain: platform)
Source: `mart_bi.data_reliability` (one row per source-table per run/day) and `dim_product`/`dim_brand` flags.
| ID | KPI | Definition | Formula | Table | Caveats |
| --- | --- | --- | --- | --- | --- |
| Q01 | Freshness (h) | Now − last successful load per source | `DATEDIFF(MAX(loaded_at), NOW(), HOUR)` | `data_reliability` | Amazon expected frozen (SLO n/a); OBF target ≤ 48 h; generator per schedule |
| Q02 | Freshness SLO met | Marts ready by 07:00 Europe/Paris (design §8, target 95 %) | share of days met | idem | Target is *proposed*, pending DRE confirmation |
| Q03 | Row-count vs previous load | Volume drift | `DIVIDE(rows, prev_rows)-1` | idem | dbt tolerance ±30 % |
| Q04 | Quarantine ratio | Invalid JSON rows / rows | `DIVIDE(quarantined, rows)` | idem | dbt threshold ≤ 0.1 % |
| Q05 | dbt test pass rate | Passed / run tests | | idem | Requires T1/T3 to write run results into mart |
| Q06 | Cross-source coverage | P05 and P06 shown together with data-origin label | | `dim_brand`, `dim_product` | Makes the 0.26 % visible instead of hiding it |
| Q07 | Synthetic share of facts | Rows from generator / all rows shown on page | | all facts via `_source_system` | Drives the "generated data" banner |
| Q08 | Priced-item coverage | Amazon items with non-null list price | `DIVIDE(COUNTROWS(price not null), COUNTROWS)` | `dim_product` | ≈19 % in sample |

## 8. Mandatory labels (report-level)
* Footer on **every page**: "Contains data from Open Beauty Facts, available under the Open Database License." (+ link to ODbL; OBF contents under DbCL).
* Banner on pages/visuals using generator tables: "GENERATED DATA — synthetic, not real sales/stock/customers."
* Banner on Amazon pages: "Amazon Reviews 2023 — static snapshot to Sep 2023. Hou et al., 2024 (arXiv:2403.03952)."

## 9. Open items needing a decision
* Valid order statuses and the `channel` list — confirm with Data Engineer (read from `silver_syn_orders`).
* Amazon licence (R1) must be cleared before any external publication of the report.
* Whether to load Beauty_and_Personal_Care (23.9 M reviews) — drives Import size (see model doc §4).

## 10. Reference SQL for QC (specification, **not run**)
```sql
-- S02 average rating (BigQuery)
select sum(rating * review_count)/sum(review_count) from `mart_bi.fct_review_daily`;
-- must equal
select avg(rating) from `gold.fct_review`;
-- C03 net sales
select sum(net_amount) from `mart_bi.fct_sales_line` where order_status in (<valid>);
-- C06 AOV
select sum(net_amount)/count(distinct order_id) from `mart_bi.fct_sales_line` where order_status in (<valid>);
-- I03 stock-out rate
select countif(is_stockout)/count(*) from `gold.fct_inventory_snapshot`;
-- P06 match rate
select count(distinct parent_asin)/(select count(*) from `gold.dim_product_amazon` where has_barcode) from `gold.bridge_product_match`;
```
