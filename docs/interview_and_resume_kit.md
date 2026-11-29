# Resume Bullet Points & Interview Preparation Kit (English)

Use these ATS-friendly bullet points on your resume / LinkedIn profile and the STAR stories below during **HR screening** and **Hiring Manager / Technical SQL interviews**.

---

## 1. Resume Project Header & Bullet Points

### Option A — Data Analyst Focus (Balanced SQL + Data Quality + Business Impact)
**Olist E-Commerce Analytics & Data Quality Governance** | *PostgreSQL, Power BI* | `[GitHub Repository]`
- Engineered an end-to-end **PostgreSQL** analytics warehouse across **1.55M raw rows (9 tables)**, implementing an **18-rule, 6-dimension SQL Data Quality Audit** (`dq.audit_results` & `dq.quarantine_orders`) that caught `8` delivered timestamp defects, prevented `551` multi-review fan-out traps, and collapsed `261.8K` geolocation duplicates into `19K` zip centroids.
- Designed a **Kimball Star Schema** (`3` Fact, `5` Dimension tables) covering **96,470 clean delivered orders (R$ 15.42M GMV)** and authored advanced SQL analytics (CTEs, window functions, Pareto deciles) to evaluate revenue growth, delivery SLAs, customer retention, and seller concentration.
- Uncovered a **4-Day Delivery SLA Cliff** where 1–2★ dissatisfaction jumps from **9.2%** (on-time, `4.29 ★`) and **19.1%** (1–3 days late) to **61.3%** (4–7 days late, `2.32 ★`), and identified **64.6% São Paulo seller GMV concentration** driving **2× slower interstate shipping** (`15.0d` vs. `7.9d`).
- Delivered a **4-page Power BI executive dashboard** (16 DAX measures) and 1-page executive brief translating findings into prioritized logistics, regional fulfillment, and retention recommendations targeting **~R$ 300K** in incremental repeat GMV.

### Option B — BI Analyst Focus (Concise, 3 Bullets)
- Modeled a clean **PostgreSQL Kimball Star Schema** from 9 raw e-commerce tables (`1.55M` rows) with an **18-check SQL Data Quality framework**, eliminating join fan-out and truncated boundary-month artifacts prior to BI reporting.
- Built a **4-page Power BI Executive Dashboard** with **16 custom DAX measures** tracking **R$ 15.42M GMV**, **91.89% OTIF**, **3.00% repeat customer rate**, and regional delivery bottlenecks across 27 Brazilian states.
- Surfaced actionable operational levers—including a **4-Day SLA dissatisfaction cliff (`19.1% → 61.3%` 1–2★)** and **Top 10% seller Pareto concentration (`66.3%` GMV)**—packaged in a structured GitHub portfolio and 1-page executive brief.

---

## 2. 30-Second Elevator Pitch (For HR & Recruiter Screens)

> *"I built an end-to-end e-commerce analytics project in PostgreSQL and Power BI on 1.55 million raw rows across 9 relational tables. What makes it different from standard portfolio projects is that before building any dashboards, I implemented a 6-dimension SQL Data Quality audit layer—catching real join fan-out traps, missing delivery timestamps, and truncated boundary months—and modeled a clean Kimball Star Schema for Power BI. The analysis uncovered a sharp 4-day delivery delay cliff where bad reviews triple from 19% to 61%, and showed how 65% seller concentration in São Paulo drives double the shipping time for interstate customers. Everything is structured with ER diagrams, a Data Quality Scorecard, and a 1-page executive brief so non-technical stakeholders can grasp the impact in 30 seconds."*

---

## 3. STAR Interview Stories (Hiring Manager & Technical Rounds)

### Story 1: Data Quality & Preventing Silent Metric Inflation
- **Situation**: Raw marketplace data from 9 relational tables (`1.55M` rows) looked clean at first glance, but connecting Power BI directly risked silently inflating GMV and distorting trends.
- **Task**: Audit data reliability systematically before publishing executive KPIs.
- **Action**: Built `02_data_quality_audit.sql` covering 6 dimensions (Uniqueness, Completeness, Referential Integrity, Validity, Consistency, Timeliness). Discovered **551 orders with multiple reviews** (which would double-count GMV on a naive join), **261,831 exact geolocation duplicates**, **8 delivered orders with NULL delivery dates**, **13 untranslated products**, and **5 truncated boundary months** (`<500` orders) that would create a fake `-99%` MoM drop. Quarantined defects into `dq.quarantine_orders` instead of silently deleting rows.
- **Result**: Established a transparent `dq.audit_results` scorecard and clean `96,470`-order `mart.fact_orders` table that reconciled 100% between PostgreSQL and Power BI.

### Story 2: Turning a Generic Finding into an Operational Lever (The 4-Day SLA Cliff)
- **Situation**: Basic reporting showed late deliveries had lower reviews (`2.57 ★` vs `4.29 ★`), which is obvious and not immediately actionable for operations teams.
- **Task**: Quantify *when* customer patience actually breaks so logistics teams know where to intervene.
- **Action**: Engineered continuous delay buckets in `mart.fact_orders` (`On-Time`, `1–3d Late`, `4–7d Late`, `8+d Late`) and compared 1–2★ severe dissatisfaction rates across 95,824 reviewed orders.
- **Result**: Discovered a dramatic non-linear cliff after Day 3—dissatisfaction moves moderately from `9.2%` to `19.1%` at 1–3 days late, then jumps to **`61.3%`** at 4–7 days late. Recommended a **Day-2 proactive carrier escalation & customer alert trigger** rather than trying to zero out all minor 1-day delays.

### Story 3: Designing a Star Schema for Power BI Performance
- **Situation**: The raw Olist schema is normalized across 9 operational tables, including order-level vs. person-level customer keys (`customer_id` vs. `customer_unique_id`) and many-to-many zip codes.
- **Task**: Model the warehouse so Power BI slicers filter accurately without bidirectional relationship ambiguity.
- **Action**: Built a 3-Fact (`fact_orders`, `fact_order_items`, `fact_order_payments`), 5-Dimension (`dim_date`, `dim_customers`, `dim_products`, `dim_sellers`, `dim_geolocation`) Star Schema with explicit grain documentation, pre-computed repeat customer flags on `customer_unique_id`, and `is_full_operational_month` in `dim_date`.
- **Result**: Clean single-direction `1:*` relationships in Power BI, unambiguous DAX measures, and zero fan-out errors.

---

## 4. Likely Technical Follow-Up Questions & Crisp Answers

1. **Why did you standardize GMV on `order_items (price + freight)` instead of `order_payments`?**
   - Our consistency audit (`DQ-17`) caught `249` orders where `|SUM(payment_value) - SUM(price + freight)| > R$ 1.00` (due to vouchers, multi-order payment splits, or rounding) plus `1` order missing a payment row (`DQ-11`). Anchoring GMV on `order_items` ensures exact reconciliation across product categories and sellers, while `fact_order_payments` cleanly tracks tender mix and installments.
2. **Why is your repeat customer rate `3.00%` when some other Olist notebooks cite `3.12%`?**
   - `3.12%` includes canceled/unavailable raw orders. Scoping strictly to **clean delivered orders** (`93,350` unique delivered buyers, `2,801` repeat) yields **3.00%**—and we explicitly document both definitions so stakeholders never see conflicting numbers.
3. **Why didn't you delete the `1,382` orders with intermediate timestamp sequence anomalies (`carrier_date < approved_at`)?**
   - `DQ-16` verified that **0 orders** had `delivered_customer_date < purchase_timestamp`, meaning end-to-end delivery lead time and GMV remain valid. Rather than discarding `1.4%` of real revenue, we preserved the orders and added a boolean lineage flag (`has_sequence_anomaly`) so logistics teams can filter them when auditing warehouse-to-carrier handoff times.
