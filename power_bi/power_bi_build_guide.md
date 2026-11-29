# Power BI Dashboard Build Guide & DAX Specification

This guide lets you connect **Power BI Desktop** directly to the PostgreSQL `mart` schema and build a clean, recruiter-ready **4-page Executive Dashboard** (`power_bi/olist_dashboard.pbix`).

---

## 1. Data Model Setup (Star Schema)

1. In Power BI Desktop: **Get Data → PostgreSQL database** → connect to your local database and import:
   - **Facts**: `mart.fact_orders`, `mart.fact_order_items`, `mart.fact_order_payments`
   - **Dimensions**: `mart.dim_date`, `mart.dim_customers`, `mart.dim_products`, `mart.dim_sellers`, `mart.dim_geolocation`
   - **Governance (optional tooltip/info)**: `dq.audit_results`
2. Configure **single-direction (`1:*`) relationships** in Model View:
   - `dim_date[date_key]` → `fact_orders[purchase_date_key]` (Active)
   - `dim_date[date_key]` → `fact_order_items[purchase_date_key]` (Active)
   - `dim_date[date_key]` → `fact_order_payments[purchase_date_key]` (Active)
   - `dim_customers[customer_id]` → `fact_orders[customer_id]` (Active)
   - `dim_customers[customer_id]` → `fact_order_items[customer_id]` (Active)
   - `dim_customers[customer_id]` → `fact_order_payments[customer_id]` (Active)
   - `dim_products[product_id]` → `fact_order_items[product_id]` (Active)
   - `dim_sellers[seller_id]` → `fact_order_items[seller_id]` (Active)
3. Mark `mart.dim_date` as the **Date Table** (`full_date`) and sort `year_month` chronologically.
4. Create a dedicated `_Measures` table (**Enter Data → blank table**) to keep all DAX measures cleanly organized.

---

## 2. Core DAX Measures Library

### Sales & Revenue Measures
```dax
Total GMV (BRL) =
SUM ( fact_orders[order_gmv] )

Product Revenue (BRL) =
SUM ( fact_orders[product_revenue] )

Freight Revenue (BRL) =
SUM ( fact_orders[freight_revenue] )

Freight Share % =
DIVIDE ( [Freight Revenue (BRL)], [Total GMV (BRL)] )

Delivered Orders =
COUNTROWS ( fact_orders )

Average Order Value (AOV) =
DIVIDE ( [Total GMV (BRL)], [Delivered Orders] )

GMV MoM Growth % =
VAR CurrentGMV = [Total GMV (BRL)]
VAR PrevMonthGMV =
    CALCULATE ( [Total GMV (BRL)], DATEADD ( dim_date[full_date], -1, MONTH ) )
RETURN
    DIVIDE ( CurrentGMV - PrevMonthGMV, PrevMonthGMV )
```

### Operations & Delivery SLA Measures
```dax
OTIF Rate % =
DIVIDE (
    CALCULATE ( COUNTROWS ( fact_orders ), fact_orders[is_late] = FALSE () ),
    [Delivered Orders]
)

Late Delivery Rate % =
1 - [OTIF Rate %]

Avg Delivery Days =
AVERAGE ( fact_orders[delivery_days] )

Avg Review Score =
AVERAGE ( fact_orders[review_score] )

Severe Dissatisfaction (1-2★) % =
VAR ReviewedOrders =
    CALCULATE ( COUNTROWS ( fact_orders ), NOT ISBLANK ( fact_orders[review_score] ) )
VAR LowStarOrders =
    CALCULATE ( COUNTROWS ( fact_orders ), fact_orders[is_low_review] = TRUE () )
RETURN
    DIVIDE ( LowStarOrders, ReviewedOrders )

Interstate Item Share % =
DIVIDE (
    CALCULATE ( COUNTROWS ( fact_order_items ), fact_order_items[is_interstate] = TRUE () ),
    COUNTROWS ( fact_order_items )
)
```

### Customer Retention & Payments Measures
```dax
Unique Customers =
CALCULATE (
    DISTINCTCOUNT ( dim_customers[customer_unique_id] ),
    CROSSFILTER ( fact_orders[customer_id], dim_customers[customer_id], BOTH )
)

Repeat Customers =
CALCULATE (
    DISTINCTCOUNT ( dim_customers[customer_unique_id] ),
    dim_customers[is_repeat_customer] = TRUE (),
    CROSSFILTER ( fact_orders[customer_id], dim_customers[customer_id], BOTH )
)

Repeat Customer Rate % =
DIVIDE ( [Repeat Customers], [Unique Customers] )

Avg Credit Card Installments =
CALCULATE (
    AVERAGE ( fact_order_payments[payment_installments] ),
    fact_order_payments[payment_type] = "credit_card"
)
```

---

## 3. 4-Page Executive Dashboard Blueprint

Use a consistent **16:9 canvas (`1280 × 720`)** and an executive color palette:
- **Primary Navy**: `#0F2942` (Headers, primary bars)
- **Accent Teal**: `#0D9488` (Positive KPIs, On-Time SLA)
- **Warm Amber**: `#D97706` (Warning / 1–3 Days Late)
- **Alert Coral**: `#DC2626` (Late > 4 Days / High-Risk SLA)
- **Neutral Canvas**: `#F8FAFC` background with crisp white `#FFFFFF` visual cards (`8px` corner radius).

### Page 1: Executive Overview
- **Top KPI Row (5 Cards)**: Total GMV (`R$ 15.42M`), Delivered Orders (`96,470`), AOV (`R$ 159.83`), OTIF Rate (`91.89%`), Avg Review Score (`4.16 ★`).
- **Main Visual (Left 65%)**: Combo Chart — Monthly GMV (bars) & Orders (line) across the 20 full operational months (`dim_date[is_full_operational_month] = TRUE`), annotated with the Nov 2017 Black Friday peak (`R$ 1.15M`).
- **Right 35%**: Horizontal Bar Chart — Top 8 Product Categories by GMV (`health_beauty` #1 at `R$ 1.41M`).
- **Bottom Strip**: Interactive Slicers (`Year-Quarter`, `Customer Region`, `SLA Bucket`) + a compact **Data Quality Badge** (`18/18 DQ Rules Audited · 96,470 Clean Orders`).

### Page 2: Sales, Categories & Sellers
- **Left Half**: Category Pareto Table / Combo Chart (GMV, GMV Share %, Avg Review Score — highlight `bed_bath_table` having #3 GMV but lowest top-10 review at `3.92 ★`).
- **Right Half**: Seller Concentration Donut / Stacked Bar (**Top 10% Sellers = 66.29% of GMV**; **São Paulo Sellers = 64.57% of GMV**) + Top 10 Sellers Table.

### Page 3: Operations & Delivery SLA
- **Hero Visual (Top Left)**: **The 4-Day SLA Cliff** — Clustered Bar & Line Chart across `sla_bucket` (`On-Time / Early`, `1-3 Days Late`, `4-7 Days Late`, `8+ Days Late`), plotting **Severe Dissatisfaction (1–2★ %)** jumping from `9.22%` → `19.12%` → `61.31%` → `78.44%` and Avg Review dropping from `4.29★` → `1.73★`.
- **Top Right**: Monthly Late Delivery Rate Trend (highlighting Nov 2017 `14.31%` and Feb–Mar 2018 `15.99%–21.36%` carrier disruption spikes).
- **Bottom Left**: Brazil Filled Map / State Bar Chart of Late Rate % & Avg Delivery Days (Northeast states AL `23.93%`, MA `19.67%`, PI `15.97%` vs. SP `5.89%`).
- **Bottom Right**: Intrastate (`7.9 days`, `5.98% late`) vs. Interstate (`15.0 days`, `9.00% late`) Comparison Card.

### Page 4: Customers & Payments
- **Top Left**: One-Time (`97.00%`) vs. Repeat (`3.00%` delivered / `3.12%` all orders) Customer Donut + Repeat Customer GMV & Avg LTV comparison.
- **Top Right**: Payment Method Breakdown (Credit Card `78.46%` of payment value at `3.50x` avg installments; Boleto `17.96%`).
- **Bottom**: Credit Card Installment Tier vs. Average Ticket Size Bar Chart (demonstrating how installment financing unlocks higher-ticket orders).

---

## 4. Capturing Recruiter-Ready Screenshots

After saving `power_bi/olist_dashboard.pbix`, export each page as a crisp **1920×1080 PNG** and place them in `assets/screenshots/`:
- `assets/screenshots/01_executive_overview.png`
- `assets/screenshots/02_sales_and_sellers.png`
- `assets/screenshots/03_operations_sla.png`
- `assets/screenshots/04_customers_payments.png`

Once added, embed them directly in `README.md` under the **Power BI 4-Page Executive Dashboard** section for immediate recruiter visibility.
