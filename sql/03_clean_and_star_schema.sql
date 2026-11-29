-- =============================================================================
-- 03_clean_and_star_schema.sql
-- Purpose : Apply all documented DQ remediation rules and build a Kimball Star Schema
--           in the `mart` schema optimized for direct Power BI import.
-- Scope   : Analytical facts cover 96,470 clean delivered orders (110,189 line items),
--           excluding 2,963 non-delivered orders and 8 defective delivered orders
--           quarantined in dq.quarantine_orders.
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS mart;

-- =============================================================================
-- DIMENSION 1: mart.dim_date
-- =============================================================================
DROP TABLE IF EXISTS mart.dim_date CASCADE;
CREATE TABLE mart.dim_date AS
WITH date_spine AS (
    SELECT generate_series('2016-09-01'::DATE, '2018-12-31'::DATE, INTERVAL '1 day')::DATE AS full_date
)
SELECT
    TO_CHAR(full_date, 'YYYYMMDD')::INTEGER AS date_key,
    full_date,
    EXTRACT(YEAR    FROM full_date)::SMALLINT AS year,
    EXTRACT(QUARTER FROM full_date)::SMALLINT AS quarter,
    'Q' || EXTRACT(QUARTER FROM full_date)::TEXT || ' ' || EXTRACT(YEAR FROM full_date)::TEXT AS year_quarter,
    EXTRACT(MONTH   FROM full_date)::SMALLINT AS month_num,
    TRIM(TO_CHAR(full_date, 'Month'))         AS month_name,
    TO_CHAR(full_date, 'YYYY-MM')             AS year_month,
    EXTRACT(ISODOW  FROM full_date)::SMALLINT AS day_of_week_num,
    TRIM(TO_CHAR(full_date, 'Day'))           AS day_of_week_name,
    (EXTRACT(ISODOW FROM full_date) IN (6, 7)) AS is_weekend,
    (full_date BETWEEN '2017-01-01'::DATE AND '2018-08-31'::DATE) AS is_full_operational_month
FROM date_spine;

ALTER TABLE mart.dim_date ADD PRIMARY KEY (date_key);

-- =============================================================================
-- DIMENSION 2: mart.dim_geolocation (DQ-04 & DQ-15 remediated: 1M -> 19,015 zips)
-- =============================================================================
DROP TABLE IF EXISTS mart.dim_geolocation CASCADE;
CREATE TABLE mart.dim_geolocation AS
WITH valid_geo AS (
    SELECT
        geolocation_zip_code_prefix AS zip_code_prefix,
        geolocation_lat,
        geolocation_lng,
        LOWER(TRIM(geolocation_city))  AS city,
        UPPER(TRIM(geolocation_state)) AS state
    FROM raw.geolocation
    WHERE geolocation_lat BETWEEN -34.0 AND 6.0
      AND geolocation_lng BETWEEN -74.0 AND -34.0
)
SELECT
    zip_code_prefix,
    ROUND(AVG(geolocation_lat)::NUMERIC, 6)::DOUBLE PRECISION AS latitude,
    ROUND(AVG(geolocation_lng)::NUMERIC, 6)::DOUBLE PRECISION AS longitude,
    MODE() WITHIN GROUP (ORDER BY city)  AS city,
    MODE() WITHIN GROUP (ORDER BY state) AS state
FROM valid_geo
GROUP BY zip_code_prefix;

ALTER TABLE mart.dim_geolocation ADD PRIMARY KEY (zip_code_prefix);

-- =============================================================================
-- DIMENSION 3: mart.dim_customers (with unique-person retention attributes)
-- =============================================================================
DROP TABLE IF EXISTS mart.dim_customers CASCADE;
CREATE TABLE mart.dim_customers AS
WITH delivered_order_counts AS (
    SELECT
        c.customer_unique_id,
        COUNT(o.order_id) AS delivered_order_count,
        MIN(o.order_purchase_timestamp) AS first_delivered_purchase_ts
    FROM raw.orders o
    INNER JOIN raw.customers c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
    GROUP BY c.customer_unique_id
)
SELECT
    c.customer_id,
    c.customer_unique_id,
    c.customer_zip_code_prefix AS zip_code_prefix,
    INITCAP(TRIM(c.customer_city))  AS customer_city,
    UPPER(TRIM(c.customer_state))   AS customer_state,
    CASE UPPER(TRIM(c.customer_state))
        WHEN 'SP' THEN 'Southeast' WHEN 'RJ' THEN 'Southeast' WHEN 'MG' THEN 'Southeast' WHEN 'ES' THEN 'Southeast'
        WHEN 'PR' THEN 'South'     WHEN 'SC' THEN 'South'     WHEN 'RS' THEN 'South'
        WHEN 'BA' THEN 'Northeast' WHEN 'PE' THEN 'Northeast' WHEN 'CE' THEN 'Northeast' WHEN 'MA' THEN 'Northeast'
        WHEN 'PB' THEN 'Northeast' WHEN 'RN' THEN 'Northeast' WHEN 'AL' THEN 'Northeast' WHEN 'PI' THEN 'Northeast' WHEN 'SE' THEN 'Northeast'
        WHEN 'DF' THEN 'Center-West' WHEN 'GO' THEN 'Center-West' WHEN 'MT' THEN 'Center-West' WHEN 'MS' THEN 'Center-West'
        ELSE 'North'
    END AS customer_region,
    COALESCE(d.delivered_order_count, 0) AS lifetime_delivered_orders,
    (COALESCE(d.delivered_order_count, 0) >= 2) AS is_repeat_customer,
    d.first_delivered_purchase_ts
FROM raw.customers c
LEFT JOIN delivered_order_counts d ON c.customer_unique_id = d.customer_unique_id;

ALTER TABLE mart.dim_customers ADD PRIMARY KEY (customer_id);
CREATE INDEX idx_dim_customers_unique_id ON mart.dim_customers (customer_unique_id);
CREATE INDEX idx_dim_customers_state     ON mart.dim_customers (customer_state);

-- =============================================================================
-- DIMENSION 4: mart.dim_products (DQ-07, DQ-08, DQ-12 & spelling typos fixed)
-- =============================================================================
DROP TABLE IF EXISTS mart.dim_products CASCADE;
CREATE TABLE mart.dim_products AS
SELECT
    p.product_id,
    COALESCE(NULLIF(TRIM(p.product_category_name), ''), 'uncategorized') AS category_name_pt,
    CASE
        WHEN NULLIF(TRIM(p.product_category_name), '') IS NULL THEN 'uncategorized'
        WHEN t.product_category_name_english IS NOT NULL       THEN t.product_category_name_english
        WHEN p.product_category_name = 'pc_gamer'              THEN 'pc_gamer'
        WHEN p.product_category_name = 'portateis_cozinha_e_preparadores_de_alimentos'
             THEN 'portable_kitchen_food_preparers'
        ELSE p.product_category_name
    END AS category_name_en,
    p.product_name_lenght        AS product_name_length,
    p.product_description_lenght AS product_description_length,
    p.product_photos_qty,
    NULLIF(p.product_weight_g, 0) AS product_weight_g,
    p.product_length_cm,
    p.product_height_cm,
    p.product_width_cm,
    (p.product_length_cm * p.product_height_cm * p.product_width_cm) AS product_volume_cm3
FROM raw.products p
LEFT JOIN raw.category_translation t
       ON p.product_category_name = t.product_category_name;

ALTER TABLE mart.dim_products ADD PRIMARY KEY (product_id);
CREATE INDEX idx_dim_products_cat_en ON mart.dim_products (category_name_en);

-- =============================================================================
-- DIMENSION 5: mart.dim_sellers
-- =============================================================================
DROP TABLE IF EXISTS mart.dim_sellers CASCADE;
CREATE TABLE mart.dim_sellers AS
SELECT
    seller_id,
    seller_zip_code_prefix AS zip_code_prefix,
    INITCAP(TRIM(seller_city))  AS seller_city,
    UPPER(TRIM(seller_state))   AS seller_state,
    CASE UPPER(TRIM(seller_state))
        WHEN 'SP' THEN 'Southeast' WHEN 'RJ' THEN 'Southeast' WHEN 'MG' THEN 'Southeast' WHEN 'ES' THEN 'Southeast'
        WHEN 'PR' THEN 'South'     WHEN 'SC' THEN 'South'     WHEN 'RS' THEN 'South'
        WHEN 'BA' THEN 'Northeast' WHEN 'PE' THEN 'Northeast' WHEN 'CE' THEN 'Northeast' WHEN 'MA' THEN 'Northeast'
        WHEN 'PB' THEN 'Northeast' WHEN 'RN' THEN 'Northeast' WHEN 'AL' THEN 'Northeast' WHEN 'PI' THEN 'Northeast' WHEN 'SE' THEN 'Northeast'
        WHEN 'DF' THEN 'Center-West' WHEN 'GO' THEN 'Center-West' WHEN 'MT' THEN 'Center-West' WHEN 'MS' THEN 'Center-West'
        ELSE 'North'
    END AS seller_region
FROM raw.sellers;

ALTER TABLE mart.dim_sellers ADD PRIMARY KEY (seller_id);
CREATE INDEX idx_dim_sellers_state ON mart.dim_sellers (seller_state);

-- =============================================================================
-- FACT 1: mart.fact_orders (Grain: 1 row per clean delivered order = 96,470 rows)
-- =============================================================================
DROP TABLE IF EXISTS mart.fact_orders CASCADE;
CREATE TABLE mart.fact_orders AS
WITH dedup_reviews AS (
    -- DQ-02 remediation: retain latest review per order_id to prevent fan-out
    SELECT
        order_id,
        review_score,
        review_creation_date,
        ROW_NUMBER() OVER (
            PARTITION BY order_id
            ORDER BY review_answer_timestamp DESC NULLS LAST,
                     review_creation_date DESC NULLS LAST,
                     review_id DESC
        ) AS rn
    FROM raw.order_reviews
),
item_rollup AS (
    SELECT
        order_id,
        COUNT(*)                 AS item_count,
        COUNT(DISTINCT seller_id) AS seller_count,
        SUM(price)               AS product_revenue,
        SUM(freight_value)       AS freight_revenue,
        SUM(price + freight_value) AS order_gmv
    FROM raw.order_items
    GROUP BY order_id
),
payment_rollup AS (
    SELECT
        order_id,
        SUM(payment_value) AS total_payment_value,
        MAX(payment_installments) AS max_installments,
        (ARRAY_AGG(payment_type ORDER BY payment_value DESC, payment_sequential ASC))[1] AS primary_payment_type
    FROM raw.order_payments
    WHERE payment_type <> 'not_defined'
    GROUP BY order_id
)
SELECT
    o.order_id,
    o.customer_id,
    TO_CHAR(o.order_purchase_timestamp, 'YYYYMMDD')::INTEGER AS purchase_date_key,
    o.order_purchase_timestamp,
    o.order_approved_at,
    o.order_delivered_carrier_date,
    o.order_delivered_customer_date,
    o.order_estimated_delivery_date,
    -- Revenue & Basket Metrics
    i.item_count,
    i.seller_count,
    ROUND(i.product_revenue, 2) AS product_revenue,
    ROUND(i.freight_revenue, 2) AS freight_revenue,
    ROUND(i.order_gmv, 2)       AS order_gmv,
    ROUND(COALESCE(p.total_payment_value, 0), 2) AS total_payment_value,
    p.primary_payment_type,
    COALESCE(p.max_installments, 1) AS max_installments,
    -- Logistics & SLA Metrics
    ROUND((EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_purchase_timestamp)) / 86400.0)::NUMERIC, 2) AS delivery_days,
    ROUND((EXTRACT(EPOCH FROM (o.order_estimated_delivery_date - o.order_purchase_timestamp)) / 86400.0)::NUMERIC, 2) AS estimated_days,
    ROUND((EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_estimated_delivery_date)) / 86400.0)::NUMERIC, 2) AS delay_days,
    (o.order_delivered_customer_date > o.order_estimated_delivery_date) AS is_late,
    CASE
        WHEN o.order_delivered_customer_date <= o.order_estimated_delivery_date THEN 'On-Time / Early'
        WHEN (EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_estimated_delivery_date)) / 86400.0) <= 3 THEN '1-3 Days Late'
        WHEN (EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_estimated_delivery_date)) / 86400.0) <= 7 THEN '4-7 Days Late'
        ELSE '8+ Days Late'
    END AS sla_bucket,
    -- Customer Experience Metrics
    r.review_score,
    CASE WHEN r.review_score IS NOT NULL THEN (r.review_score <= 2) ELSE NULL END AS is_low_review,
    -- DQ Lineage Flag (DQ-16)
    (
        (o.order_delivered_carrier_date < o.order_approved_at)
        OR (o.order_delivered_customer_date < o.order_delivered_carrier_date)
    ) AS has_sequence_anomaly
FROM raw.orders o
INNER JOIN item_rollup i   ON o.order_id = i.order_id
LEFT  JOIN payment_rollup p ON o.order_id = p.order_id
LEFT  JOIN dedup_reviews r  ON o.order_id = r.order_id AND r.rn = 1
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL;

ALTER TABLE mart.fact_orders ADD PRIMARY KEY (order_id);
CREATE INDEX idx_fact_orders_date     ON mart.fact_orders (purchase_date_key);
CREATE INDEX idx_fact_orders_customer ON mart.fact_orders (customer_id);
CREATE INDEX idx_fact_orders_sla      ON mart.fact_orders (sla_bucket);

-- =============================================================================
-- FACT 2: mart.fact_order_items (Grain: 1 row per delivered line item = 110,189 rows)
-- =============================================================================
DROP TABLE IF EXISTS mart.fact_order_items CASCADE;
CREATE TABLE mart.fact_order_items AS
SELECT
    i.order_id,
    i.order_item_id,
    f.purchase_date_key,
    f.customer_id,
    i.product_id,
    i.seller_id,
    i.shipping_limit_date,
    ROUND(i.price, 2)         AS price,
    ROUND(i.freight_value, 2) AS freight_value,
    ROUND(i.price + i.freight_value, 2) AS item_gmv,
    ROUND((i.freight_value / NULLIF(i.price + i.freight_value, 0)) * 100, 2) AS freight_share_pct,
    (c.customer_state <> s.seller_state) AS is_interstate,
    f.delivery_days,
    f.is_late,
    f.sla_bucket,
    f.review_score
FROM raw.order_items i
INNER JOIN mart.fact_orders   f ON i.order_id    = f.order_id
INNER JOIN mart.dim_customers c ON f.customer_id = c.customer_id
INNER JOIN mart.dim_sellers   s ON i.seller_id   = s.seller_id;

ALTER TABLE mart.fact_order_items ADD PRIMARY KEY (order_id, order_item_id);
CREATE INDEX idx_fact_items_date    ON mart.fact_order_items (purchase_date_key);
CREATE INDEX idx_fact_items_product ON mart.fact_order_items (product_id);
CREATE INDEX idx_fact_items_seller  ON mart.fact_order_items (seller_id);

-- =============================================================================
-- FACT 3: mart.fact_order_payments (Grain: 1 row per valid payment line on delivered orders)
-- =============================================================================
DROP TABLE IF EXISTS mart.fact_order_payments CASCADE;
CREATE TABLE mart.fact_order_payments AS
SELECT
    p.order_id,
    p.payment_sequential,
    f.purchase_date_key,
    f.customer_id,
    p.payment_type,
    GREATEST(p.payment_installments, 1) AS payment_installments,
    ROUND(p.payment_value, 2)           AS payment_value
FROM raw.order_payments p
INNER JOIN mart.fact_orders f ON p.order_id = f.order_id
WHERE p.payment_type <> 'not_defined'
  AND p.payment_value > 0;

ALTER TABLE mart.fact_order_payments ADD PRIMARY KEY (order_id, payment_sequential);
CREATE INDEX idx_fact_payments_type ON mart.fact_order_payments (payment_type);
