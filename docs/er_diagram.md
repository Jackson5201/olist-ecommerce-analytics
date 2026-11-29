# Entity-Relationship Diagrams & Data Model Architecture

This project separates ingestion from analytics using a **Medallion-style 3-schema PostgreSQL architecture** (`raw` → `dq` → `mart`). Splitting the raw operational schema from the Star Schema prevents classic BI fan-out bugs (such as multiplying GMV by duplicate reviews or 1M-row geolocation joins) and ensures fast, unambiguous Power BI filtering.

---

## 1. Source Relational Model (`raw` Schema — 9 Tables, 1,550,851 Rows)

```mermaid
erDiagram
    raw_customers {
        varchar customer_id PK "Unique per order (99,441)"
        varchar customer_unique_id "Unique per person (96,096)"
        varchar customer_zip_code_prefix
        varchar customer_city
        char customer_state
    }
    raw_orders {
        varchar order_id PK "99,441 rows"
        varchar customer_id FK
        varchar order_status
        timestamp order_purchase_timestamp
        timestamp order_approved_at
        timestamp order_delivered_carrier_date
        timestamp order_delivered_customer_date
        timestamp order_estimated_delivery_date
    }
    raw_order_items {
        varchar order_id PK,FK "112,650 rows"
        int order_item_id PK
        varchar product_id FK
        varchar seller_id FK
        timestamp shipping_limit_date
        numeric price
        numeric freight_value
    }
    raw_order_payments {
        varchar order_id PK,FK "103,886 rows"
        int payment_sequential PK
        varchar payment_type
        int payment_installments
        numeric payment_value
    }
    raw_order_reviews {
        varchar review_id "814 duplicates (not unique PK)"
        varchar order_id FK "551 orders have 2+ reviews"
        smallint review_score
        timestamp review_creation_date
        timestamp review_answer_timestamp
    }
    raw_products {
        varchar product_id PK "32,951 rows"
        varchar product_category_name FK "610 NULLs"
        int product_name_lenght "Source typo"
        numeric product_weight_g
    }
    raw_category_translation {
        varchar product_category_name PK "71 rows (2 missing)"
        varchar product_category_name_english
    }
    raw_sellers {
        varchar seller_id PK "3,095 rows"
        varchar seller_zip_code_prefix
        varchar seller_city
        char seller_state
    }
    raw_geolocation {
        varchar geolocation_zip_code_prefix "1,000,163 rows -> 19,015 zips"
        float geolocation_lat
        float geolocation_lng
        varchar geolocation_city
        char geolocation_state
    }

    raw_customers ||--|| raw_orders : places
    raw_orders ||--o{ raw_order_items : contains
    raw_orders ||--o{ raw_order_payments : paid_via
    raw_orders ||--o{ raw_order_reviews : reviewed_by
    raw_products ||--o{ raw_order_items : ordered_as
    raw_sellers ||--o{ raw_order_items : fulfilled_by
    raw_category_translation ||--o{ raw_products : translates
```

> **Why we do NOT connect Power BI directly to `raw`:**
> 1. Joining `raw.orders` directly to `raw.order_reviews` duplicates **551 orders** and silently inflates GMV.
> 2. Joining `raw.customers` or `raw.sellers` directly to `raw.geolocation` triggers a massive many-to-many fan-out across **1,000,163 rows** (261,831 exact duplicates).
> 3. Mixing canceled/unavailable orders and 8 delivered orders missing delivery timestamps distorts OTIF and delivery lead-time metrics.

---

## 2. Kimball Star Schema (`mart` Schema — Power BI Consumption Layer)

```mermaid
erDiagram
    dim_date {
        int date_key PK "YYYYMMDD"
        date full_date
        smallint year
        smallint quarter
        varchar year_month
        boolean is_weekend
        boolean is_full_operational_month "2017-01 to 2018-08"
    }
    dim_customers {
        varchar customer_id PK
        varchar customer_unique_id
        varchar zip_code_prefix FK
        varchar customer_city
        char customer_state
        varchar customer_region
        int lifetime_delivered_orders
        boolean is_repeat_customer
    }
    dim_products {
        varchar product_id PK
        varchar category_name_pt
        varchar category_name_en "610 imputed + 2 patched"
        int product_name_length "Typo fixed"
        numeric product_weight_g
        numeric product_volume_cm3
    }
    dim_sellers {
        varchar seller_id PK
        varchar zip_code_prefix FK
        varchar seller_city
        char seller_state
        varchar seller_region
    }
    dim_geolocation {
        varchar zip_code_prefix PK "19,015 unique centroids"
        float latitude
        float longitude
        varchar city
        char state
    }
    fact_orders {
        varchar order_id PK "96,470 clean delivered orders"
        varchar customer_id FK
        int purchase_date_key FK
        int item_count
        numeric product_revenue
        numeric freight_revenue
        numeric order_gmv
        numeric total_payment_value
        varchar primary_payment_type
        numeric delivery_days
        numeric delay_days
        boolean is_late
        varchar sla_bucket
        smallint review_score "Deduplicated 1:1"
        boolean is_low_review
        boolean has_sequence_anomaly
    }
    fact_order_items {
        varchar order_id PK,FK "110,189 delivered items"
        int order_item_id PK
        int purchase_date_key FK
        varchar customer_id FK
        varchar product_id FK
        varchar seller_id FK
        numeric price
        numeric freight_value
        numeric item_gmv
        numeric freight_share_pct
        boolean is_interstate
    }
    fact_order_payments {
        varchar order_id PK,FK "Valid payment lines"
        int payment_sequential PK
        int purchase_date_key FK
        varchar customer_id FK
        varchar payment_type
        int payment_installments
        numeric payment_value
    }

    dim_date ||--o{ fact_orders : purchase_date
    dim_date ||--o{ fact_order_items : purchase_date
    dim_date ||--o{ fact_order_payments : purchase_date
    dim_customers ||--o{ fact_orders : bought_by
    dim_customers ||--o{ fact_order_items : bought_by
    dim_customers ||--o{ fact_order_payments : paid_by
    dim_products ||--o{ fact_order_items : includes_sku
    dim_sellers ||--o{ fact_order_items : shipped_by
    dim_geolocation ||--o{ dim_customers : zip_centroid
    dim_geolocation ||--o{ dim_sellers : zip_centroid
```

---

## 3. Mart Table Grain & Data Dictionary Summary

| Schema.Table | Table Type | Grain (1 Row Represents) | Row Count | Key Governance / Cleaning Applied |
|---|---|---|---:|---|
| `mart.fact_orders` | Fact | 1 clean delivered order | 96,470 | Excludes non-delivered (2,963) & timestamp-null defects (8); deduplicates reviews 1:1; flags 1,382 scan-order anomalies |
| `mart.fact_order_items` | Fact | 1 line item in a clean delivered order | 110,189 | Pre-computes `item_gmv`, `freight_share_pct`, and `is_interstate` flag |
| `mart.fact_order_payments` | Fact | 1 valid payment tender line on delivered orders | 100,744 | Removes `not_defined` (3) and zero-value payment lines; clamps `0` installments to `1` |
| `mart.dim_date` | Dimension | 1 calendar day (`2016-09-01` – `2018-12-31`) | 852 | Adds `is_full_operational_month` flag for `2017-01`..`2018-08` (20 complete months) |
| `mart.dim_customers` | Dimension | 1 order-level `customer_id` (linked to `customer_unique_id`) | 99,441 | Adds Brazil macro-region, lifetime delivered order count, and `is_repeat_customer` |
| `mart.dim_products` | Dimension | 1 product SKU | 32,951 | Fixes `lenght` typos; imputes 610 NULL categories; patches 2 missing English translations; nullifies 4 zero weights |
| `mart.dim_sellers` | Dimension | 1 marketplace seller | 3,095 | Standardizes city/state casing and assigns Brazil macro-region |
| `mart.dim_geolocation` | Dimension | 1 Brazilian zip code prefix centroid | 19,015 | Collapses 1,000,163 raw rows; filters 42 out-of-Brazil lat/lng outliers |
| `dq.audit_results` | Governance | 1 automated SQL data quality check | 18 | Tracks pass rate, failed row count, severity, status, and remediation rule across 6 DQ dimensions |
| `dq.quarantine_orders` | Governance | 1 excluded or defective raw order | 2,971 | Preserves full audit trail (`8` timestamp defects + `2,963` non-delivered orders) |
