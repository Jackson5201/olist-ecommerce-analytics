-- =============================================================================
-- 04_business_insights.sql
-- Purpose : Executive analytical queries across 4 core business pillars aligned
--           1-to-1 with the 4-page Power BI Dashboard.
-- SQL Techniques: CTEs, Window Functions (LAG, SUM OVER, DENSE_RANK, NTILE),
--                 Conditional Aggregations (FILTER), Pareto Cumulative Shares.
-- =============================================================================

-- =============================================================================
-- PILLAR 1: EXECUTIVE OVERVIEW & SALES / REVENUE PERFORMANCE
-- =============================================================================

-- 1.1 Executive Headline KPI Snapshot (Clean Delivered Orders)
SELECT
    COUNT(*)                                                               AS delivered_orders,
    SUM(item_count)                                                        AS total_items_sold,
    ROUND(SUM(order_gmv), 2)                                               AS total_gmv_brl,
    ROUND(SUM(product_revenue), 2)                                         AS total_product_rev_brl,
    ROUND(SUM(freight_revenue), 2)                                         AS total_freight_rev_brl,
    ROUND(SUM(freight_revenue) / NULLIF(SUM(order_gmv), 0) * 100, 2)       AS freight_share_pct,
    ROUND(AVG(order_gmv), 2)                                               AS avg_order_value_brl,
    ROUND(AVG(review_score), 2)                                            AS avg_review_score,
    ROUND(AVG(CASE WHEN NOT is_late THEN 1.0 ELSE 0.0 END) * 100, 2)       AS otif_rate_pct,
    ROUND(AVG(delivery_days), 1)                                           AS avg_delivery_days
FROM mart.fact_orders;

-- 1.2 Monthly Revenue, Order Volume, MoM Growth & 3-Month Rolling GMV
-- Uses mart.dim_date.is_full_operational_month to exclude truncated edge months (DQ-18)
WITH monthly_metrics AS (
    SELECT
        d.year_month,
        COUNT(*)                                                         AS orders,
        ROUND(SUM(f.order_gmv), 2)                                       AS gmv_brl,
        ROUND(AVG(f.order_gmv), 2)                                       AS aov_brl,
        ROUND(AVG(CASE WHEN f.is_late THEN 1.0 ELSE 0.0 END) * 100, 2)   AS late_rate_pct
    FROM mart.fact_orders f
    INNER JOIN mart.dim_date d ON f.purchase_date_key = d.date_key
    WHERE d.is_full_operational_month = TRUE
    GROUP BY d.year_month
)
SELECT
    year_month,
    orders,
    gmv_brl,
    aov_brl,
    late_rate_pct,
    ROUND(
        (gmv_brl - LAG(gmv_brl) OVER (ORDER BY year_month))
        / NULLIF(LAG(gmv_brl) OVER (ORDER BY year_month), 0) * 100, 2
    ) AS mom_gmv_growth_pct,
    ROUND(
        AVG(gmv_brl) OVER (ORDER BY year_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2
    ) AS rolling_3m_avg_gmv
FROM monthly_metrics
ORDER BY year_month;

-- 1.3 Top 10 Product Categories with Pareto Cumulative GMV Share
WITH category_perf AS (
    SELECT
        p.category_name_en,
        COUNT(DISTINCT i.order_id) AS orders,
        COUNT(*)                   AS items_sold,
        ROUND(SUM(i.price), 2)     AS product_rev_brl,
        ROUND(SUM(i.item_gmv), 2)  AS gmv_brl,
        ROUND(AVG(i.review_score), 2) AS avg_review_score
    FROM mart.fact_order_items i
    INNER JOIN mart.dim_products p ON i.product_id = p.product_id
    GROUP BY p.category_name_en
),
ranked_categories AS (
    SELECT
        *,
        DENSE_RANK() OVER (ORDER BY gmv_brl DESC) AS rev_rank,
        ROUND(gmv_brl / SUM(gmv_brl) OVER () * 100, 2) AS gmv_share_pct,
        ROUND(SUM(gmv_brl) OVER (ORDER BY gmv_brl DESC) / SUM(gmv_brl) OVER () * 100, 2) AS cumulative_gmv_pct
    FROM category_perf
)
SELECT
    rev_rank,
    category_name_en,
    orders,
    items_sold,
    gmv_brl,
    gmv_share_pct,
    cumulative_gmv_pct,
    avg_review_score
FROM ranked_categories
WHERE rev_rank <= 10
ORDER BY rev_rank;

-- =============================================================================
-- PILLAR 2: OPERATIONS, DELIVERY SLA & CUSTOMER SATISFACTION IMPACT
-- =============================================================================

-- 2.1 On-Time vs. Late Delivery Headline Impact
SELECT
    CASE WHEN is_late THEN 'Late Delivery' ELSE 'On-Time / Early' END AS delivery_status,
    COUNT(*)                                                          AS orders,
    ROUND(COUNT(*)::NUMERIC / SUM(COUNT(*)) OVER () * 100, 2)         AS order_share_pct,
    ROUND(AVG(delivery_days), 1)                                      AS avg_delivery_days,
    ROUND(AVG(review_score), 2)                                       AS avg_review_score,
    ROUND(
        COUNT(*) FILTER (WHERE review_score <= 2)::NUMERIC
        / NULLIF(COUNT(review_score), 0) * 100, 2
    )                                                                 AS severe_dissatisfaction_pct
FROM mart.fact_orders
GROUP BY 1
ORDER BY 1 DESC;

-- 2.2 Granular 4-Tier SLA Delay Bucket Analysis (Reveals the 4-Day SLA Cliff)
SELECT
    sla_bucket,
    COUNT(*)                                                  AS orders,
    ROUND(COUNT(*)::NUMERIC / SUM(COUNT(*)) OVER () * 100, 2) AS order_share_pct,
    COUNT(review_score)                                       AS reviewed_orders,
    ROUND(AVG(review_score), 2)                               AS avg_review_score,
    ROUND(
        COUNT(*) FILTER (WHERE review_score <= 2)::NUMERIC
        / NULLIF(COUNT(review_score), 0) * 100, 2
    )                                                         AS low_star_1_2_pct
FROM mart.fact_orders
GROUP BY sla_bucket
ORDER BY CASE sla_bucket
    WHEN 'On-Time / Early' THEN 1
    WHEN '1-3 Days Late'   THEN 2
    WHEN '4-7 Days Late'   THEN 3
    ELSE 4
END;

-- 2.3 Intrastate vs. Interstate Fulfillment Comparison
SELECT
    CASE WHEN is_interstate THEN 'Interstate Shipping' ELSE 'Intrastate Shipping' END AS route_type,
    COUNT(*)                                                                          AS line_items,
    ROUND(COUNT(*)::NUMERIC / SUM(COUNT(*)) OVER () * 100, 2)                         AS item_share_pct,
    ROUND(AVG(delivery_days), 1)                                                      AS avg_delivery_days,
    ROUND(AVG(CASE WHEN is_late THEN 1.0 ELSE 0.0 END) * 100, 2)                      AS late_rate_pct,
    ROUND(AVG(freight_share_pct), 2)                                                  AS avg_freight_share_pct
FROM mart.fact_order_items
GROUP BY 1
ORDER BY 1;

-- =============================================================================
-- PILLAR 3: CUSTOMERS, RETENTION & PAYMENT BEHAVIOR
-- =============================================================================

-- 3.1 Repeat vs. One-Time Customer Breakdown (Keyed on customer_unique_id)
WITH customer_rollup AS (
    SELECT
        c.customer_unique_id,
        COUNT(f.order_id) AS delivered_orders,
        SUM(f.order_gmv)  AS customer_ltv_brl
    FROM mart.fact_orders f
    INNER JOIN mart.dim_customers c ON f.customer_id = c.customer_id
    GROUP BY c.customer_unique_id
)
SELECT
    CASE WHEN delivered_orders = 1 THEN 'One-Time Buyer' ELSE 'Repeat Customer (2+ Orders)' END AS customer_segment,
    COUNT(*)                                                                                    AS unique_customers,
    ROUND(COUNT(*)::NUMERIC / SUM(COUNT(*)) OVER () * 100, 2)                                   AS customer_share_pct,
    SUM(delivered_orders)                                                                       AS total_orders,
    ROUND(SUM(customer_ltv_brl), 2)                                                             AS total_gmv_brl,
    ROUND(SUM(customer_ltv_brl) / SUM(SUM(customer_ltv_brl)) OVER () * 100, 2)                  AS gmv_share_pct,
    ROUND(AVG(customer_ltv_brl), 2)                                                             AS avg_ltv_brl
FROM customer_rollup
GROUP BY 1
ORDER BY unique_customers DESC;

-- 3.2 Payment Method Distribution & Average Installments
SELECT
    payment_type,
    COUNT(*)                                                               AS transactions,
    ROUND(COUNT(*)::NUMERIC / SUM(COUNT(*)) OVER () * 100, 2)              AS txn_share_pct,
    ROUND(SUM(payment_value), 2)                                           AS total_payment_brl,
    ROUND(SUM(payment_value) / SUM(SUM(payment_value)) OVER () * 100, 2)   AS value_share_pct,
    ROUND(AVG(payment_value), 2)                                           AS avg_payment_brl,
    ROUND(AVG(payment_installments), 2)                                    AS avg_installments
FROM mart.fact_order_payments
GROUP BY payment_type
ORDER BY total_payment_brl DESC;

-- 3.3 Credit Card Installment Tiers vs. Average Ticket Size
SELECT
    CASE
        WHEN payment_installments = 1           THEN '1x (Full Payment)'
        WHEN payment_installments BETWEEN 2 AND 3 THEN '2-3x Installments'
        WHEN payment_installments BETWEEN 4 AND 6 THEN '4-6x Installments'
        WHEN payment_installments BETWEEN 7 AND 10 THEN '7-10x Installments'
        ELSE '11+ Installments'
    END AS installment_tier,
    COUNT(*)                      AS transactions,
    ROUND(AVG(payment_value), 2)  AS avg_ticket_brl,
    ROUND(SUM(payment_value), 2)  AS total_value_brl
FROM mart.fact_order_payments
WHERE payment_type = 'credit_card'
GROUP BY 1
ORDER BY MIN(payment_installments);

-- =============================================================================
-- PILLAR 4: GEOGRAPHY & SELLER CONCENTRATION (PARETO ANALYSIS)
-- =============================================================================

-- 4.1 Top 10 Customer States by GMV & SLA Health
SELECT
    c.customer_state,
    c.customer_region,
    COUNT(*)                                                            AS orders,
    ROUND(SUM(f.order_gmv), 2)                                          AS gmv_brl,
    ROUND(SUM(f.order_gmv) / SUM(SUM(f.order_gmv)) OVER () * 100, 2)    AS gmv_share_pct,
    ROUND(AVG(f.delivery_days), 1)                                      AS avg_delivery_days,
    ROUND(AVG(CASE WHEN f.is_late THEN 1.0 ELSE 0.0 END) * 100, 2)      AS late_rate_pct,
    ROUND(AVG(f.review_score), 2)                                       AS avg_review_score
FROM mart.fact_orders f
INNER JOIN mart.dim_customers c ON f.customer_id = c.customer_id
GROUP BY c.customer_state, c.customer_region
ORDER BY gmv_brl DESC
LIMIT 10;

-- 4.2 Highest-Risk SLA States (Minimum 300 Delivered Orders)
SELECT
    c.customer_state,
    c.customer_region,
    COUNT(*)                                                               AS orders,
    ROUND(AVG(CASE WHEN f.is_late THEN 1.0 ELSE 0.0 END) * 100, 2)         AS late_rate_pct,
    ROUND(AVG(f.delivery_days), 1)                                         AS avg_delivery_days,
    ROUND(SUM(f.freight_revenue) / NULLIF(SUM(f.order_gmv), 0) * 100, 2)   AS freight_share_pct,
    ROUND(AVG(f.review_score), 2)                                          AS avg_review_score
FROM mart.fact_orders f
INNER JOIN mart.dim_customers c ON f.customer_id = c.customer_id
GROUP BY c.customer_state, c.customer_region
HAVING COUNT(*) >= 300
ORDER BY late_rate_pct DESC
LIMIT 6;

-- 4.3 Seller Pareto Concentration (Top 10% Decile vs. Rest of Marketplace)
WITH seller_gmv AS (
    SELECT
        s.seller_id,
        s.seller_state,
        COUNT(DISTINCT i.order_id) AS orders,
        SUM(i.item_gmv)            AS seller_gmv_brl
    FROM mart.fact_order_items i
    INNER JOIN mart.dim_sellers s ON i.seller_id = s.seller_id
    GROUP BY s.seller_id, s.seller_state
),
seller_deciles AS (
    SELECT
        *,
        NTILE(10) OVER (ORDER BY seller_gmv_brl DESC) AS revenue_decile
    FROM seller_gmv
)
SELECT
    CASE WHEN revenue_decile = 1 THEN 'Top 10% Sellers (Decile 1)' ELSE 'Remaining 90% Sellers (Deciles 2-10)' END AS seller_tier,
    COUNT(*)                                                                                                      AS active_sellers,
    ROUND(SUM(seller_gmv_brl), 2)                                                                                 AS total_gmv_brl,
    ROUND(SUM(seller_gmv_brl) / SUM(SUM(seller_gmv_brl)) OVER () * 100, 2)                                        AS gmv_share_pct,
    COUNT(*) FILTER (WHERE seller_state = 'SP')                                                                   AS sellers_in_sp
FROM seller_deciles
GROUP BY 1
ORDER BY total_gmv_brl DESC;

-- 4.4 Top 10 Revenue-Generating Sellers Leaderboard
SELECT
    DENSE_RANK() OVER (ORDER BY SUM(i.item_gmv) DESC) AS seller_rank,
    s.seller_id,
    s.seller_city,
    s.seller_state,
    COUNT(DISTINCT i.order_id)                        AS orders,
    COUNT(*)                                          AS items_sold,
    ROUND(SUM(i.item_gmv), 2)                         AS gmv_brl,
    ROUND(AVG(i.review_score), 2)                     AS avg_review_score,
    ROUND(AVG(CASE WHEN i.is_late THEN 1.0 ELSE 0.0 END) * 100, 2) AS late_rate_pct
FROM mart.fact_order_items i
INNER JOIN mart.dim_sellers s ON i.seller_id = s.seller_id
GROUP BY s.seller_id, s.seller_city, s.seller_state
ORDER BY seller_rank
LIMIT 10;
