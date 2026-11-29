-- =============================================================================
-- 02_data_quality_audit.sql
-- Purpose : Production-style 6-dimension Data Quality (DQ) audit suite in PostgreSQL.
-- Dimensions Audited:
--   1. Uniqueness & Grain
--   2. Completeness
--   3. Referential Integrity & Coverage
--   4. Validity & Domain Rules
--   5. Business Logic Consistency
--   6. Timeliness & Temporal Boundary Coverage
-- Outputs :
--   - dq.audit_results     : Structured scorecard table (PASS / WARN / FAIL + remediation)
--   - dq.quarantine_orders : Isolated defective/non-analytical orders with explicit reason codes
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS dq;

DROP TABLE IF EXISTS dq.audit_results;
CREATE TABLE dq.audit_results (
    check_id         VARCHAR(12) PRIMARY KEY,
    dimension        VARCHAR(35) NOT NULL,
    table_name       VARCHAR(45) NOT NULL,
    check_name       VARCHAR(120) NOT NULL,
    severity         VARCHAR(10) NOT NULL,  -- CRITICAL | HIGH | MEDIUM | INFO
    failed_rows      BIGINT      NOT NULL,
    total_rows       BIGINT      NOT NULL,
    pass_rate_pct    NUMERIC(6, 2) GENERATED ALWAYS AS (
        CASE WHEN total_rows = 0 THEN 100.00
             ELSE ROUND(((total_rows - failed_rows)::NUMERIC / total_rows) * 100, 2)
        END
    ) STORED,
    status           VARCHAR(10) NOT NULL,  -- PASS | WARN | FAIL
    remediation_rule TEXT        NOT NULL,
    audited_at       TIMESTAMP   DEFAULT CURRENT_TIMESTAMP
);

-- =============================================================================
-- 1. UNIQUENESS & GRAIN CHECKS
-- =============================================================================

-- DQ-01: Duplicate order_id in raw.orders (Expected: 0)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-01', 'Uniqueness & Grain', 'raw.orders',
    'Duplicate primary key (order_id)',
    'CRITICAL',
    COUNT(*) - COUNT(DISTINCT order_id),
    COUNT(*),
    CASE WHEN COUNT(*) - COUNT(DISTINCT order_id) = 0 THEN 'PASS' ELSE 'FAIL' END,
    'Primary key verified clean; no deduplication needed.'
FROM raw.orders;

-- DQ-02: Duplicate order_id in raw.order_reviews (Observed: 551 extra rows)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-02', 'Uniqueness & Grain', 'raw.order_reviews',
    'Multiple reviews per order_id (fan-out risk if joined directly)',
    'HIGH',
    COUNT(*) - COUNT(DISTINCT order_id),
    COUNT(*),
    CASE WHEN COUNT(*) - COUNT(DISTINCT order_id) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Deduplicate to 1 latest review per order_id via ROW_NUMBER() in mart.fact_orders to prevent GMV inflation.'
FROM raw.order_reviews;

-- DQ-03: Duplicate review_id in raw.order_reviews (Observed: 814 extra rows)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-03', 'Uniqueness & Grain', 'raw.order_reviews',
    'Duplicate review_id shared across multiple orders',
    'MEDIUM',
    COUNT(*) - COUNT(DISTINCT review_id),
    COUNT(*),
    CASE WHEN COUNT(*) - COUNT(DISTINCT review_id) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Do not use review_id as PK; key review lookup strictly by deduplicated order_id.'
FROM raw.order_reviews;

-- DQ-04: Exact duplicate rows in raw.geolocation (Observed: 261,831 exact dupes; 1,000,163 -> 19,015 zips)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
WITH geo_stats AS (
    SELECT
        COUNT(*) AS total_cnt,
        COUNT(*) - COUNT(DISTINCT (geolocation_zip_code_prefix, geolocation_lat, geolocation_lng, geolocation_city, geolocation_state)) AS exact_dups
    FROM raw.geolocation
)
SELECT
    'DQ-04', 'Uniqueness & Grain', 'raw.geolocation',
    'Exact duplicate rows & many-to-many zip_code_prefix fan-out',
    'HIGH',
    exact_dups,
    total_cnt,
    CASE WHEN exact_dups = 0 THEN 'PASS' ELSE 'WARN' END,
    'Aggregate raw.geolocation to 1 centroid (AVG lat/lng) per zip_code_prefix (19,015 rows) in mart.dim_geolocation.'
FROM geo_stats;

-- =============================================================================
-- 2. COMPLETENESS CHECKS
-- =============================================================================

-- DQ-05: Delivered orders missing order_delivered_customer_date (Observed: 8)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-05', 'Completeness', 'raw.orders',
    'Delivered orders with NULL order_delivered_customer_date',
    'CRITICAL',
    COUNT(*) FILTER (WHERE order_delivered_customer_date IS NULL),
    COUNT(*),
    CASE WHEN COUNT(*) FILTER (WHERE order_delivered_customer_date IS NULL) = 0 THEN 'PASS' ELSE 'FAIL' END,
    'Quarantine these 8 orders in dq.quarantine_orders; exclude from mart.fact_orders SLA & delivery metrics.'
FROM raw.orders
WHERE order_status = 'delivered';

-- DQ-06: Delivered orders missing order_approved_at or carrier_date (Observed: 14 / 2)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-06', 'Completeness', 'raw.orders',
    'Delivered orders missing order_approved_at or carrier handoff date',
    'MEDIUM',
    COUNT(*) FILTER (WHERE order_approved_at IS NULL OR order_delivered_carrier_date IS NULL),
    COUNT(*),
    CASE WHEN COUNT(*) FILTER (WHERE order_approved_at IS NULL OR order_delivered_carrier_date IS NULL) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Retain in revenue/delivery KPIs (purchase & delivered dates exist); flag intermediate milestone gaps.'
FROM raw.orders
WHERE order_status = 'delivered';

-- DQ-07: Products missing product_category_name (Observed: 610)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-07', 'Completeness', 'raw.products',
    'Products with NULL product_category_name',
    'MEDIUM',
    COUNT(*) FILTER (WHERE product_category_name IS NULL OR TRIM(product_category_name) = ''),
    COUNT(*),
    CASE WHEN COUNT(*) FILTER (WHERE product_category_name IS NULL OR TRIM(product_category_name) = '') = 0 THEN 'PASS' ELSE 'WARN' END,
    'Impute NULL category as ''uncategorized'' in mart.dim_products so GMV reconciles 100% across categories.'
FROM raw.products;

-- DQ-08: Products missing weight/dimensions or zero weight (Observed: 6 total: 2 NULL + 4 zero)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-08', 'Completeness', 'raw.products',
    'Products with NULL dimensions or weight_g <= 0',
    'MEDIUM',
    COUNT(*) FILTER (WHERE product_weight_g IS NULL OR product_weight_g <= 0 OR product_length_cm IS NULL),
    COUNT(*),
    CASE WHEN COUNT(*) FILTER (WHERE product_weight_g IS NULL OR product_weight_g <= 0 OR product_length_cm IS NULL) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Set invalid zero weights to NULL in mart.dim_products to avoid distorting freight-per-kg metrics.'
FROM raw.products;

-- =============================================================================
-- 3. REFERENTIAL INTEGRITY & COVERAGE CHECKS
-- =============================================================================

-- DQ-09: Orphan foreign keys across all 6 core relational links (Expected: 0)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
WITH fk_orphans AS (
    SELECT COUNT(*) AS cnt FROM raw.orders o LEFT JOIN raw.customers c ON o.customer_id = c.customer_id WHERE c.customer_id IS NULL
    UNION ALL
    SELECT COUNT(*) FROM raw.order_items i LEFT JOIN raw.orders o ON i.order_id = o.order_id WHERE o.order_id IS NULL
    UNION ALL
    SELECT COUNT(*) FROM raw.order_items i LEFT JOIN raw.products p ON i.product_id = p.product_id WHERE p.product_id IS NULL
    UNION ALL
    SELECT COUNT(*) FROM raw.order_items i LEFT JOIN raw.sellers s ON i.seller_id = s.seller_id WHERE s.seller_id IS NULL
    UNION ALL
    SELECT COUNT(*) FROM raw.order_payments p LEFT JOIN raw.orders o ON p.order_id = o.order_id WHERE o.order_id IS NULL
    UNION ALL
    SELECT COUNT(*) FROM raw.order_reviews r LEFT JOIN raw.orders o ON r.order_id = o.order_id WHERE o.order_id IS NULL
)
SELECT
    'DQ-09', 'Referential Integrity', 'all_core_tables',
    'Orphan foreign key records across 6 relational joins',
    'CRITICAL',
    SUM(cnt),
    (SELECT COUNT(*) FROM raw.orders) + (SELECT COUNT(*) FROM raw.order_items) + (SELECT COUNT(*) FROM raw.order_payments) + (SELECT COUNT(*) FROM raw.order_reviews),
    CASE WHEN SUM(cnt) = 0 THEN 'PASS' ELSE 'FAIL' END,
    'All 6 foreign-key relationships are 100% intact; safe for Star Schema joins.'
FROM fk_orphans;

-- DQ-10: Orders without line items (Observed: 775 total, 0 delivered)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
WITH missing_items AS (
    SELECT o.order_id, o.order_status
    FROM raw.orders o
    LEFT JOIN (SELECT DISTINCT order_id FROM raw.order_items) i ON o.order_id = i.order_id
    WHERE i.order_id IS NULL
)
SELECT
    'DQ-10', 'Referential Integrity', 'raw.orders -> order_items',
    'Orders with zero associated line items (all non-delivered)',
    'INFO',
    COUNT(*),
    (SELECT COUNT(*) FROM raw.orders),
    CASE WHEN COUNT(*) FILTER (WHERE order_status = 'delivered') = 0 THEN 'PASS' ELSE 'FAIL' END,
    'All 775 item-less orders are canceled/unavailable/created (0 delivered affected); excluded by delivered scope.'
FROM missing_items;

-- DQ-11: Orders without payment records (Observed: 1)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-11', 'Referential Integrity', 'raw.orders -> order_payments',
    'Orders missing a corresponding payment record',
    'MEDIUM',
    COUNT(*),
    (SELECT COUNT(*) FROM raw.orders),
    CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Left-join payment rollups in mart.fact_orders and base GMV on order_items (price + freight).'
FROM raw.orders o
LEFT JOIN (SELECT DISTINCT order_id FROM raw.order_payments) p ON o.order_id = p.order_id
WHERE p.order_id IS NULL;

-- DQ-12: Portuguese product categories missing English translation (Observed: 13 products / 2 categories)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-12', 'Referential Integrity', 'raw.products -> category_translation',
    'Products with non-null Portuguese category missing English translation',
    'MEDIUM',
    COUNT(*),
    (SELECT COUNT(*) FROM raw.products WHERE product_category_name IS NOT NULL),
    CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Patch missing mappings in mart.dim_products: pc_gamer -> pc_gamer; portateis_cozinha... -> portable_kitchen_food_preparers.'
FROM raw.products p
LEFT JOIN raw.category_translation t ON p.product_category_name = t.product_category_name
WHERE p.product_category_name IS NOT NULL
  AND t.product_category_name IS NULL;

-- =============================================================================
-- 4. VALIDITY & DOMAIN CHECKS
-- =============================================================================

-- DQ-13: Invalid/undefined payment records (Observed: 3 not_defined, 9 value<=0, 2 installments=0)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-13', 'Validity & Domain', 'raw.order_payments',
    'Payments with type=''not_defined'', payment_value <= 0, or installments = 0',
    'MEDIUM',
    COUNT(*) FILTER (WHERE payment_type = 'not_defined' OR payment_value <= 0 OR payment_installments <= 0),
    COUNT(*),
    CASE WHEN COUNT(*) FILTER (WHERE payment_type = 'not_defined' OR payment_value <= 0 OR payment_installments <= 0) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Exclude not_defined/zero-value payment lines in mart.fact_order_payments; coerce 0 installments to 1 for non-credit rows.'
FROM raw.order_payments;

-- DQ-14: Invalid item price, negative freight, or out-of-range review score (Expected: 0)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
WITH domain_errs AS (
    SELECT COUNT(*) AS cnt FROM raw.order_items WHERE price <= 0 OR freight_value < 0
    UNION ALL
    SELECT COUNT(*) FROM raw.order_reviews WHERE review_score NOT BETWEEN 1 AND 5
)
SELECT
    'DQ-14', 'Validity & Domain', 'order_items & order_reviews',
    'Item price <= 0, freight < 0, or review_score outside [1..5]',
    'CRITICAL',
    SUM(cnt),
    (SELECT COUNT(*) FROM raw.order_items) + (SELECT COUNT(*) FROM raw.order_reviews),
    CASE WHEN SUM(cnt) = 0 THEN 'PASS' ELSE 'FAIL' END,
    'All monetary line items and review scores conform strictly to valid business domains.'
FROM domain_errs;

-- DQ-15: Geolocation coordinates outside Brazil bounding box (Observed: 42)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-15', 'Validity & Domain', 'raw.geolocation',
    'Coordinates outside Brazil geographic bounds (lat [-34, 6], lng [-74, -34])',
    'MEDIUM',
    COUNT(*) FILTER (WHERE geolocation_lat NOT BETWEEN -34.0 AND 6.0 OR geolocation_lng NOT BETWEEN -74.0 AND -34.0),
    COUNT(*),
    CASE WHEN COUNT(*) FILTER (WHERE geolocation_lat NOT BETWEEN -34.0 AND 6.0 OR geolocation_lng NOT BETWEEN -74.0 AND -34.0) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Filter out-of-bounds coordinates before computing zip centroids in mart.dim_geolocation to prevent map distortion.'
FROM raw.geolocation;

-- =============================================================================
-- 5. BUSINESS LOGIC CONSISTENCY CHECKS
-- =============================================================================

-- DQ-16: Timestamp sequence anomalies in order lifecycle (Observed: 1,359 carrier<approved; 23 delivered<carrier)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
SELECT
    'DQ-16', 'Business Consistency', 'raw.orders',
    'Illogical timestamp sequence (carrier < approved OR delivered < carrier OR delivered < purchase)',
    'HIGH',
    COUNT(*) FILTER (
        WHERE (order_delivered_carrier_date < order_approved_at)
           OR (order_delivered_customer_date < order_delivered_carrier_date)
           OR (order_delivered_customer_date < order_purchase_timestamp)
    ),
    COUNT(*),
    CASE WHEN COUNT(*) FILTER (WHERE order_delivered_customer_date < order_purchase_timestamp) > 0 THEN 'FAIL' ELSE 'WARN' END,
    '0 orders have delivered < purchase (overall lead time is safe). Flag 1,382 intermediate scan-order anomalies via has_sequence_anomaly in mart.fact_orders.'
FROM raw.orders;

-- DQ-17: Payment total vs. Item (price + freight) reconciliation gap > R$1.00 (Observed: 249)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
WITH item_totals AS (
    SELECT order_id, SUM(price + freight_value) AS item_gmv
    FROM raw.order_items
    GROUP BY order_id
),
pay_totals AS (
    SELECT order_id, SUM(payment_value) AS total_paid
    FROM raw.order_payments
    GROUP BY order_id
),
joined AS (
    SELECT i.order_id, ABS(p.total_paid - i.item_gmv) AS abs_diff
    FROM item_totals i
    INNER JOIN pay_totals p ON i.order_id = p.order_id
)
SELECT
    'DQ-17', 'Business Consistency', 'order_payments vs order_items',
    'Orders where |SUM(payment_value) - SUM(price + freight)| > R$1.00',
    'MEDIUM',
    COUNT(*) FILTER (WHERE abs_diff > 1.00),
    COUNT(*),
    CASE WHEN COUNT(*) FILTER (WHERE abs_diff > 1.00) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Standardize GMV KPI on order_items (price + freight) and treat payment_value as cash-collected tender (voucher/installment rounding variance).'
FROM joined;

-- =============================================================================
-- 6. TIMELINESS & TEMPORAL COVERAGE CHECK
-- =============================================================================

-- DQ-18: Severely truncated boundary months (< 500 orders/month) (Observed: 5 months / 349 orders)
INSERT INTO dq.audit_results (check_id, dimension, table_name, check_name, severity, failed_rows, total_rows, status, remediation_rule)
WITH monthly_vol AS (
    SELECT TO_CHAR(order_purchase_timestamp, 'YYYY-MM') AS ym, COUNT(*) AS order_cnt
    FROM raw.orders
    GROUP BY 1
)
SELECT
    'DQ-18', 'Timeliness & Coverage', 'raw.orders',
    'Truncated boundary months with < 500 orders (2016-09/10/12 & 2018-09/10)',
    'HIGH',
    COALESCE(SUM(order_cnt) FILTER (WHERE order_cnt < 500), 0),
    SUM(order_cnt),
    CASE WHEN COUNT(*) FILTER (WHERE order_cnt < 500) = 0 THEN 'PASS' ELSE 'WARN' END,
    'Flag is_full_operational_month = TRUE for 2017-01..2018-08 (20 complete months) in mart.dim_date to prevent fake MoM cliff artifacts.'
FROM monthly_vol;

-- =============================================================================
-- QUARANTINE TABLE: Isolate excluded/defective orders with transparent audit trail
-- =============================================================================
DROP TABLE IF EXISTS dq.quarantine_orders;
CREATE TABLE dq.quarantine_orders AS
SELECT
    order_id,
    customer_id,
    order_status,
    order_purchase_timestamp,
    order_delivered_customer_date,
    CASE
        WHEN order_status = 'delivered' AND order_delivered_customer_date IS NULL
            THEN 'DEFECT_DELIVERED_MISSING_TIMESTAMP'
        WHEN order_status <> 'delivered'
            THEN 'SCOPE_NON_DELIVERED_STATUS_' || UPPER(order_status)
    END AS quarantine_reason
FROM raw.orders
WHERE order_status <> 'delivered'
   OR order_delivered_customer_date IS NULL;

-- =============================================================================
-- EXECUTIVE DQ SCORECARD OUTPUT QUERY
-- =============================================================================
SELECT
    check_id,
    dimension,
    table_name,
    check_name,
    severity,
    failed_rows,
    total_rows,
    pass_rate_pct,
    status,
    remediation_rule
FROM dq.audit_results
ORDER BY check_id;
