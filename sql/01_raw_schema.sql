-- =============================================================================
-- 01_raw_schema.sql
-- Purpose : Create the raw landing schema and all 9 Olist source tables in PostgreSQL.
-- Layer   : Bronze / Raw (exact mirror of source CSV schemas for safe COPY loading)
-- Dataset : Brazilian E-Commerce Public Dataset by Olist (1,550,851 total raw rows)
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS raw;

-- 1. Customers (99,441 rows)
-- Note: customer_id is unique per order; customer_unique_id identifies the actual person.
DROP TABLE IF EXISTS raw.customers CASCADE;
CREATE TABLE raw.customers (
    customer_id              VARCHAR(50) PRIMARY KEY,
    customer_unique_id       VARCHAR(50) NOT NULL,
    customer_zip_code_prefix VARCHAR(10),
    customer_city            VARCHAR(100),
    customer_state           CHAR(2)
);

-- 2. Geolocation (1,000,163 rows; contains 261,831 exact duplicates across 19,015 zip prefixes)
DROP TABLE IF EXISTS raw.geolocation CASCADE;
CREATE TABLE raw.geolocation (
    geolocation_zip_code_prefix VARCHAR(10),
    geolocation_lat             DOUBLE PRECISION,
    geolocation_lng             DOUBLE PRECISION,
    geolocation_city            VARCHAR(100),
    geolocation_state           CHAR(2)
);

-- 3. Orders (99,441 rows)
DROP TABLE IF EXISTS raw.orders CASCADE;
CREATE TABLE raw.orders (
    order_id                      VARCHAR(50) PRIMARY KEY,
    customer_id                   VARCHAR(50) NOT NULL,
    order_status                  VARCHAR(30) NOT NULL,
    order_purchase_timestamp      TIMESTAMP,
    order_approved_at             TIMESTAMP,
    order_delivered_carrier_date  TIMESTAMP,
    order_delivered_customer_date TIMESTAMP,
    order_estimated_delivery_date TIMESTAMP
);

-- 4. Products (32,951 rows)
-- Note: Source CSV spells 'lenght' instead of 'length'; preserved here for raw ingestion
-- and corrected in mart.dim_products.
DROP TABLE IF EXISTS raw.products CASCADE;
CREATE TABLE raw.products (
    product_id                 VARCHAR(50) PRIMARY KEY,
    product_category_name      VARCHAR(100),
    product_name_lenght        INTEGER,
    product_description_lenght INTEGER,
    product_photos_qty         INTEGER,
    product_weight_g           NUMERIC(12, 2),
    product_length_cm          NUMERIC(12, 2),
    product_height_cm          NUMERIC(12, 2),
    product_width_cm           NUMERIC(12, 2)
);

-- 5. Sellers (3,095 rows)
DROP TABLE IF EXISTS raw.sellers CASCADE;
CREATE TABLE raw.sellers (
    seller_id              VARCHAR(50) PRIMARY KEY,
    seller_zip_code_prefix VARCHAR(10),
    seller_city            VARCHAR(100),
    seller_state           CHAR(2)
);

-- 6. Product Category Name Translation (71 rows)
DROP TABLE IF EXISTS raw.category_translation CASCADE;
CREATE TABLE raw.category_translation (
    product_category_name         VARCHAR(100) PRIMARY KEY,
    product_category_name_english VARCHAR(100) NOT NULL
);

-- 7. Order Items (112,650 rows)
DROP TABLE IF EXISTS raw.order_items CASCADE;
CREATE TABLE raw.order_items (
    order_id            VARCHAR(50) NOT NULL,
    order_item_id       INTEGER     NOT NULL,
    product_id          VARCHAR(50) NOT NULL,
    seller_id           VARCHAR(50) NOT NULL,
    shipping_limit_date TIMESTAMP,
    price               NUMERIC(12, 2),
    freight_value       NUMERIC(12, 2),
    PRIMARY KEY (order_id, order_item_id)
);

-- 8. Order Payments (103,886 rows)
DROP TABLE IF EXISTS raw.order_payments CASCADE;
CREATE TABLE raw.order_payments (
    order_id             VARCHAR(50) NOT NULL,
    payment_sequential   INTEGER     NOT NULL,
    payment_type         VARCHAR(30),
    payment_installments INTEGER,
    payment_value        NUMERIC(12, 2),
    PRIMARY KEY (order_id, payment_sequential)
);

-- 9. Order Reviews (99,224 rows)
-- Note: No PRIMARY KEY constraint on raw load because raw data contains 814 duplicate
-- review_ids (shared across orders) and 551 orders with multiple reviews.
-- Audited in 02_data_quality_audit.sql and deduplicated in 03_clean_and_star_schema.sql.
DROP TABLE IF EXISTS raw.order_reviews CASCADE;
CREATE TABLE raw.order_reviews (
    review_id               VARCHAR(50),
    order_id                VARCHAR(50),
    review_score            SMALLINT,
    review_comment_title    TEXT,
    review_comment_message  TEXT,
    review_creation_date    TIMESTAMP,
    review_answer_timestamp TIMESTAMP
);

-- =============================================================================
-- CSV LOADING TEMPLATE (Run via psql from the directory containing raw CSVs)
-- =============================================================================
/*
\copy raw.customers            FROM 'olist_customers_dataset.csv'           WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
\copy raw.geolocation          FROM 'olist_geolocation_dataset.csv'         WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
\copy raw.orders               FROM 'olist_orders_dataset.csv'              WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
\copy raw.products             FROM 'olist_products_dataset.csv'            WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
\copy raw.sellers              FROM 'olist_sellers_dataset.csv'             WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
\copy raw.category_translation FROM 'product_category_name_translation.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
\copy raw.order_items          FROM 'olist_order_items_dataset.csv'         WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
\copy raw.order_payments       FROM 'olist_order_payments_dataset.csv'      WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
\copy raw.order_reviews        FROM 'olist_order_reviews_dataset.csv'       WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
*/
