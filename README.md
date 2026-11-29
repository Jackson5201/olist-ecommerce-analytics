# Olist E-Commerce Analytics & Data Quality Governance

![PostgreSQL](https://img.shields.io/badge/PostgreSQL-Star%20Schema%20%26%20DQ-336791?style=flat-square&logo=postgresql&logoColor=white)
![Power BI](https://img.shields.io/badge/Power%20BI-4--Page%20Executive%20BI-F2C811?style=flat-square&logo=powerbi&logoColor=black)
![Data Quality](https://img.shields.io/badge/Data%20Quality-18%20SQL%20Audit%20Rules-0D9488?style=flat-square)
![Scope](https://img.shields.io/badge/Dataset-1.55M%20Raw%20Rows%20%7C%2096.5K%20Orders-0F2942?style=flat-square)

> **End-to-end marketplace analytics and SQL data quality engineering on the Brazilian Olist E-Commerce dataset (9 relational tables, 1,550,851 raw rows).**  
> Designed for **Data Analyst / BI Analyst** workflows—combining a 6-dimension PostgreSQL Data Quality Audit, a Kimball Star Schema (`mart`), advanced SQL business analysis, and a 4-page Power BI executive dashboard.

---

## 30-Second Executive Summary

| Headline Metric | Verified Value | Business Context |
|---|---:|---|
| **Clean Delivered GMV** | **R$ 15.42M** | R$ 13.22M product revenue + R$ 2.20M freight (`14.26%` freight share) across **96,470** clean delivered orders |
| **Average Order Value (AOV)** | **R$ 159.83** | Across **110,189** delivered line items (`1.14` items/order) |
| **On-Time In-Full (OTIF) Rate** | **91.89%** | Avg delivery `10.9 days` on-time vs. `31.5 days` late (**2.9× longer**) |
| **Avg Customer Review Score** | **4.16 / 5.00** | Plunges from **4.29 ★** (on-time) to **2.57 ★** (late); 1–2★ dissatisfaction surges **6.7×** past 3 days late |
| **Repeat Customer Rate** | **3.00%** | Only `2,801` of `93,350` delivered unique customers re-ordered (`3.12%` across all raw orders) |
| **Data Quality Governance** | **18 SQL Checks** | Audited **6 DQ dimensions**; quarantined `8` delivered timestamp defects & prevented `551` review fan-out + `261.8K` geo duplicate traps |

---

## End-to-End Analytics Architecture

```mermaid
flowchart LR
    A["9 Raw CSV Tables<br/>1,550,851 Rows"] --> B["PostgreSQL: raw schema<br/>01_raw_schema.sql"]
    B --> C["PostgreSQL: dq schema<br/>02_data_quality_audit.sql<br/>18 Rules across 6 Dimensions"]
    C -->|Quarantine 2,971 rows| Q["dq.quarantine_orders<br/>& dq.audit_results"]
    C -->|Apply Remediation Rules| D["PostgreSQL: mart schema<br/>03_clean_and_star_schema.sql<br/>3 Facts + 5 Dimensions"]
    D --> E["Advanced SQL Insights<br/>04_business_insights.sql"]
    D --> F["4-Page Power BI Dashboard<br/>power_bi_build_guide.md"]
    E --> G["Executive Brief & Documentation<br/>docs/executive_summary.md"]
```

---

## Data Quality & Governance Scorecard (`sql/02_data_quality_audit.sql`)

Before calculating any executive KPI, all 9 raw tables are audited in PostgreSQL across **6 Data Quality dimensions**. Every defect is logged in `dq.audit_results`, excluded records are preserved transparently in `dq.quarantine_orders`, and explicit remediation rules are enforced in the Star Schema layer.

| Check ID | Dimension | Table(s) | Defect / Trap Audited | Failed Rows | Status | Remediation Decision Applied in `mart` |
|---|---|---|---|---:|:---:|---|
| `DQ-01` | Uniqueness | `raw.orders` | Duplicate primary key (`order_id`) | 0 | **PASS** | Primary key integrity verified (`99,441` unique orders). |
| `DQ-02` | Uniqueness | `raw.order_reviews` | Multiple reviews per `order_id` (fan-out trap) | 551 | **WARN** | Deduplicated 1:1 via `ROW_NUMBER()` (latest review) in `mart.fact_orders` to prevent GMV inflation. |
| `DQ-03` | Uniqueness | `raw.order_reviews` | Duplicate `review_id` shared across orders | 814 | **WARN** | Keyed review joins strictly on deduplicated `order_id`. |
| `DQ-04` | Uniqueness | `raw.geolocation` | Exact duplicate rows & zip fan-out (`1,000,163` rows) | 261,831 | **WARN** | Collapsed to `19,015` unique zip centroids in `mart.dim_geolocation`. |
| `DQ-05` | Completeness | `raw.orders` | Delivered orders missing `order_delivered_customer_date` | 8 | **FAIL** | Quarantined in `dq.quarantine_orders`; excluded from SLA & delivery lead-time KPIs. |
| `DQ-06` | Completeness | `raw.orders` | Delivered orders missing `approved_at` or `carrier_date` | 16 | **WARN** | Retained for headline GMV/delivery KPIs; intermediate milestones flagged. |
| `DQ-07` | Completeness | `raw.products` | Products with NULL `product_category_name` | 610 | **WARN** | Imputed as `'uncategorized'` in `mart.dim_products` so category GMV reconciles 100%. |
| `DQ-08` | Completeness | `raw.products` | Products with NULL dimensions (`2`) or `weight_g = 0` (`4`) | 6 | **WARN** | Coerced zero weight to `NULL` to avoid distorting freight-per-kg metrics. |
| `DQ-09` | Ref. Integrity | All 6 FK joins | Orphan foreign keys (`orders`, `items`, `payments`, `reviews`) | 0 | **PASS** | 100% referential integrity verified across all relational joins. |
| `DQ-10` | Ref. Integrity | `orders → items` | Orders with zero line items (`0` delivered affected) | 775 | **PASS** | All `775` are canceled/unavailable/created; excluded by delivered scope. |
| `DQ-11` | Ref. Integrity | `orders → payments` | Orders missing a payment record | 1 | **WARN** | Left-joined payment rollups; anchored GMV strictly on `order_items`. |
| `DQ-12` | Ref. Integrity | `products → translation` | Untranslated categories (`pc_gamer`, `portateis_cozinha...`) | 13 | **WARN** | Patched explicit English fallback mappings in `mart.dim_products`. |
| `DQ-13` | Validity | `raw.order_payments` | `not_defined` type (`3`), value `<= 0` (`9`), installments `= 0` (`2`) | 11 | **WARN** | Filtered invalid lines in `mart.fact_order_payments`; clamped 0 installments to 1. |
| `DQ-14` | Validity | `items` & `reviews` | `price <= 0`, `freight < 0`, or `review_score` outside `[1..5]` | 0 | **PASS** | All monetary line items and ratings pass strict domain validation. |
| `DQ-15` | Validity | `raw.geolocation` | Lat/Lng outside Brazil bounding box (`[-34,6]`, `[-74,-34]`) | 42 | **WARN** | Filtered out-of-bounds coordinates prior to zip centroid aggregation. |
| `DQ-16` | Consistency | `raw.orders` | Timestamp sequence anomalies (`1,359` carrier<approved; `23` deliv<carrier) | 1,382 | **WARN** | `0` orders have `delivered < purchase`; flagged intermediate scan anomalies via `has_sequence_anomaly`. |
| `DQ-17` | Consistency | `payments vs items` | Orders with `\|SUM(payment) - SUM(price+freight)\| > R$ 1.00` | 249 | **WARN** | Standardized GMV on `order_items` and documented tender rounding/voucher variance. |
| `DQ-18` | Timeliness | `raw.orders` | Severely truncated boundary months (`2016-09/10/12`, `2018-09/10`) | 349 | **WARN** | Added `is_full_operational_month` flag in `mart.dim_date` (`2017-01`–`2018-08`) to avoid fake `-99%` MoM cliffs. |

---

## Core Business Insights (4 Pillars)

### 1. Sales & Revenue Performance
- **Rapid Scale & Seasonal Surge**: Across the **20 complete operational months (`2017-01` – `2018-08`)**, monthly GMV expanded **7.7×** from `R$ 127.5K` (`750` orders) to `R$ 985.5K` (`6,351` orders), peaking during **Black Friday (Nov 2017)** at **R$ 1.15M** (`7,288` orders, `+53.5%` MoM).
- **Category Concentration**: The top 10 product categories generate **62.4% of total GMV** (`R$ 9.62M`), led by **`health_beauty` (R$ 1.41M, 9.16%)**, **`watches_gifts` (R$ 1.26M, 8.20%)**, and **`bed_bath_table` (R$ 1.23M, 7.95%)**. Notably, `bed_bath_table` is #1 in order volume (`9,272` orders) but has the **lowest average review score (`3.92 ★`)** among the top 10 categories.

### 2. Operations & Delivery SLA — The 4-Day SLA Cliff
Delivery reliability is the single dominant driver of customer satisfaction. Breaking delays into granular SLA buckets reveals a **sharp cliff after 3 days late**:

| SLA Delay Bucket | Delivered Orders | Order Share | Reviewed Orders | Avg Review Score | Severe Dissatisfaction (1–2 ★) |
|---|---:|---:|---:|---:|---:|
| **On-Time / Early** | 88,644 | 91.89% | 88,163 | **4.29 ★** | **9.22%** |
| **1–3 Days Late** | 2,662 | 2.76% | 2,636 | **3.77 ★** | **19.12%** |
| **4–7 Days Late** | 1,819 | 1.89% | 1,773 | **2.32 ★** | **61.31%** |
| **8+ Days Late** | 3,345 | 3.47% | 3,252 | **1.73 ★** | **78.44%** |

- **Carrier Disruption Spikes**: Monthly late delivery rates stayed low (`3–5%`) for most of 2017 but spiked sharply during **Nov 2017 Black Friday (`14.31%`)** and **Feb–Mar 2018 (`15.99%` → `21.36%`)**—indicating systemic peak-load carrier bottlenecks.
- **Interstate Bottleneck**: **63.82%** of all items ship across state borders, taking nearly **2× longer** than intrastate orders (**15.0 days** & `9.00%` late vs. **7.9 days** & `5.98%` late).

### 3. Customers, Retention & Payment Behavior
- **Acquisition-Heavy, Low-Retention Model**: **97.00%** of delivered unique customers (`90,549` of `93,350`) purchased only once; just **3.00%** (`2,801` customers) placed 2+ delivered orders (`3.12%` across all raw orders).
- **Credit Card & Installment Dominance**: **Credit cards** account for **74.03%** of payment transactions and **78.46%** of total payment value (**R$ 12.10M**) at an average of **3.50 installments**, followed by **Boleto** (`17.96%` value, `1.00x`). Installment financing directly enables higher-ticket purchases.

### 4. Geography & Seller Concentration (Pareto)
- **Extreme Seller Concentration**: Out of `2,970` active sellers on delivered orders, the **Top 10% (297 sellers) generate 66.29% of total GMV**. Furthermore, **59.74%** of sellers—and **9 of the Top 10 revenue-generating sellers**—are located in **São Paulo (SP)**, accounting for **64.57%** of marketplace GMV.
- **Regional SLA Disparity**: While **São Paulo** enjoys an `8.8-day` average delivery time and `5.89%` late rate (`4.25 ★`), **Rio de Janeiro** (`#2` market at `13.33%` GMV) suffers a **`13.47%` late rate (`3.97 ★`)**, and **Northeast states** face severe delays and high freight burdens: **AL (`23.93%` late, `24.5 days`)**, **MA (`19.67%`, `21.6 days`, `20.83%` freight share)**, **PI (`15.97%`)**, **CE (`15.32%`)**, and **BA (`14.04%`)**.

---

## Actionable Business Recommendations

| Priority | Business Finding | Recommended Action | Expected Business Impact |
|---|---|---|---|
| **P0 — Critical** | **4-Day SLA Cliff**: 1–2★ dissatisfaction triples from `19.1%` (1–3d late) to `61.3%` (4–7d late). | Implement automated **Day-0 / Day-2 delay alerts**, proactive carrier escalation at Day 2 late, and auto-issued apology vouchers before orders cross the 4-day cliff. | Cuts severe dissatisfaction on recoverable 4–7d late orders and protects seller ratings. |
| **P1 — High** | **São Paulo Seller Concentration (`64.6%` GMV)** forces `63.8%` interstate shipping & `13–24%` late rates in RJ and Northeast. | Launch **regional fulfillment/cross-dock hubs** serving Rio de Janeiro and Northeast corridors (BA/PE/CE) and recruit local Northeast merchants in top categories. | Compresses interstate delivery time from `15.0d` toward `<10d` and reduces `16–21%` regional freight burden. |
| **P2 — High** | **97.0% Single-Purchase Customers** limit LTV despite strong acquisition momentum. | Deploy **post-delivery retention triggers** (only for on-time 4–5★ orders) offering a 30-day second-order credit or cross-sell bundle in high-repeat categories (`health_beauty`, `bed_bath_table`). | Lifting repeat rate from `3.0%` to `5.0%` unlocks **~1,870 incremental orders** (~R$ 300K GMV) with near-zero CAC. |
| **P3 — Medium** | **`bed_bath_table`** (#1 volume) trails peers on rating (`3.92 ★`); **610 SKUs** lack category metadata. | Audit top late/low-rated sellers in `bed_bath_table` for packaging/dispatch SLAs and enforce mandatory category & weight validation at seller onboarding (`DQ-07`/`DQ-08`). | Eliminates catalog blind spots and improves CSAT in Olist's highest-volume category. |

---

## Star Schema ER Diagram (`mart` Layer)

> Full Raw-to-Mart ER diagrams and column-level Data Dictionary available in [`docs/er_diagram.md`](docs/er_diagram.md).

```mermaid
erDiagram
    dim_date ||--o{ fact_orders : purchase_date
    dim_date ||--o{ fact_order_items : purchase_date
    dim_date ||--o{ fact_order_payments : purchase_date
    dim_customers ||--o{ fact_orders : bought_by
    dim_customers ||--o{ fact_order_items : bought_by
    dim_customers ||--o{ fact_order_payments : paid_by
    dim_products ||--o{ fact_order_items : sku
    dim_sellers ||--o{ fact_order_items : fulfilled_by
    dim_geolocation ||--o{ dim_customers : zip_centroid
    dim_geolocation ||--o{ dim_sellers : zip_centroid
```

---

## Power BI 4-Page Executive Dashboard

The Power BI model connects directly to PostgreSQL's `mart` schema using clean single-direction `1:*` Star Schema relationships and 16 organized DAX measures (see full setup & DAX library in [`power_bi/power_bi_build_guide.md`](power_bi/power_bi_build_guide.md)).

| Page | Executive Focus | Key Visuals |
|---|---|---|
| **1. Executive Overview** | Headline KPIs, 20-month GMV growth & category leaders | 5 KPI Cards, Monthly GMV/Orders Combo Chart, Top 8 Categories, DQ Health Badge |
| **2. Sales & Sellers** | Category Pareto, review quality & SP seller concentration | Category GMV vs. Review Table, Top 10% Seller Pareto Donut, Top 8 Sellers Leaderboard |
| **3. Operations & SLA** | 4-Day SLA Cliff, regional delivery table & carrier spikes | SLA Bucket Cliff Chart, Monthly Late Rate Trend, Worst-SLA States Table, Intra vs. Interstate Card |
| **4. Customers & Payments** | Repeat vs. one-time buyers & credit installment behavior | Repeat Rate Donut, Order Frequency & LTV Table, Payment Mix & Installment Ticket Size |

### Dashboard Preview Gallery

#### Page 1 — Executive Overview
![Page 1: Executive Overview](assets/screenshots/01_executive_overview.png)

#### Page 2 — Sales, Categories & Sellers
![Page 2: Sales, Categories & Sellers](assets/screenshots/02_sales_and_sellers.png)

#### Page 3 — Operations & Delivery SLA
![Page 3: Operations & Delivery SLA](assets/screenshots/03_operations_sla.png)

#### Page 4 — Customers & Payments
![Page 4: Customers & Payments](assets/screenshots/04_customers_payments.png)

---

## Repository Structure

```text
olist-ecommerce-analytics/
├── README.md                          # Executive overview, DQ scorecard, ER diagram & verified insights
├── sql/
│   ├── 01_raw_schema.sql              # 9 raw landing tables + PostgreSQL \copy loader
│   ├── 02_data_quality_audit.sql      # 18 automated SQL DQ checks across 6 dimensions + quarantine
│   ├── 03_clean_and_star_schema.sql   # DQ remediation + Kimball Star Schema (3 Facts, 5 Dims)
│   └── 04_business_insights.sql       # 4 business pillars using CTEs & Window Functions
├── power_bi/
│   └── power_bi_build_guide.md        # Star Schema setup, 16 DAX measures & 4-page layout spec
├── docs/
│   ├── er_diagram.md                  # Raw + Star Schema Mermaid ERDs & Data Dictionary
│   ├── executive_summary.md           # 1-page printable Executive Brief (PDF-ready)
│   └── interview_and_resume_kit.md    # ATS resume bullet points + STAR interview guide
└── assets/
    └── screenshots/                   # Place exported Power BI screenshots (*.png) here
```

---

## Quickstart (Reproduce in PostgreSQL)

```bash
# 1. Create database
createdb olist_analytics

# 2. Build raw schema and load the 9 Olist CSV files (see \copy commands in 01_raw_schema.sql)
psql -d olist_analytics -f sql/01_raw_schema.sql

# 3. Run the 6-dimension Data Quality Audit & inspect dq.audit_results
psql -d olist_analytics -f sql/02_data_quality_audit.sql

# 4. Build the cleaned Kimball Star Schema (mart.*)
psql -d olist_analytics -f sql/03_clean_and_star_schema.sql

# 5. Execute all 4 business pillar analytical queries
psql -d olist_analytics -f sql/04_business_insights.sql
```
