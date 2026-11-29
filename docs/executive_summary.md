# Executive Summary — Olist E-Commerce Analytics & Data Quality Governance

**Role Context:** Marketplace Operations & Commercial Analytics · **Stack:** PostgreSQL (DQ + Kimball Star Schema) · Power BI  
**Dataset Scope:** 9 relational tables (`1,550,851` raw rows) → **`96,470` clean delivered orders** (`110,189` items, **R$ 15.42M GMV**)

---

## 1. Business Objective
Evaluate commercial growth, logistics SLA reliability, customer retention, and seller concentration across Brazil's Olist marketplace while establishing an auditable **PostgreSQL Data Quality (DQ) governance layer** to guarantee executive KPI accuracy.

---

## 2. Headline Metrics & Data Governance Impact
| KPI | Verified Value | Governance / Analytical Benchmark |
|---|---:|---|
| **Delivered GMV** | **R$ 15.42M** | R$ 13.22M product + R$ 2.20M freight (`14.26%` freight share); AOV **R$ 159.83** |
| **OTIF Delivery Rate** | **91.89%** | Avg `10.9 days` on-time vs. `31.5 days` late (**2.9× slower**) |
| **Customer Satisfaction** | **4.16 / 5.00 ★** | `4.29 ★` on-time vs. `2.57 ★` late (`59.2%` 5-star; `12.8%` 1–2 star) |
| **Repeat Customer Rate** | **3.00%** | `2,801` repeat buyers out of `93,350` delivered unique customers (`3.12%` all raw orders) |
| **Data Quality Audit** | **18 SQL Checks** | Audited **6 DQ dimensions**; quarantined `8` timestamp-null delivered orders, deduplicated `551` multi-review orders, collapsed `261,831` geo duplicates, and isolated `5` truncated boundary months |

---

## 3. Four High-Impact Business Findings
1. **The 4-Day Delivery SLA Cliff**: Customer dissatisfaction (1–2★ reviews) rises mildly from **9.22%** (on-time, `4.29 ★`) to **19.12%** (1–3 days late, `3.77 ★`), then surges past a steep cliff to **61.31%** (4–7 days late, `2.32 ★`) and **78.44%** (8+ days late, `1.73 ★`).
2. **São Paulo Supply Concentration Drives Interstate Bottlenecks**: **Top 10% of sellers (297)** generate **66.29% of GMV**, and **São Paulo sellers** produce **64.57% of GMV** (`9` of Top 10 sellers). As a result, **63.82%** of items ship interstate—taking **15.0 days** (`9.00%` late) vs. **7.9 days** (`5.98%` late) intrastate. Northeast states experience **14%–24% late rates** (`AL 23.9%`, `MA 19.7%`, `BA 14.0%`) and **Rio de Janeiro** (`#2` market) suffers **13.47% late**.
3. **Acquisition-Heavy Growth with Peak-Load Vulnerability**: Over the 20 complete operational months (`2017-01`–`2018-08`), monthly GMV grew **7.7×** and peaked during Black Friday (`Nov 2017: R$ 1.15M`), yet carrier capacity fractured during peaks (`Nov 2017: 14.3% late`; `Feb–Mar 2018: 16.0%–21.4% late`).
4. **97% One-Time Buyer Base & Credit Installment Reliance**: Only **3.00%** of delivered buyers return for a second order. Meanwhile, **credit cards** drive **78.46%** of payment value at **3.50× average installments**, underscoring price sensitivity and financing reliance.

---

## 4. Prioritized Action Plan
1. **[P0] Pre-Cliff Delay Intervention (Day 2 Trigger)**: Escalate delayed shipments and trigger proactive customer alerts/vouchers before orders cross 3 days late—targeting the `19% → 61%` dissatisfaction cliff.
2. **[P1] Regional Fulfillment Decentralization**: Pilot regional cross-dock hubs for Rio de Janeiro and Northeast corridors (`BA/PE/CE`) and incentivize local merchant onboarding in top categories (`health_beauty`, `watches_gifts`, `bed_bath_table`).
3. **[P2] Post-Delivery Retention Lifecycle**: Launch automated 30-day second-order incentives exclusively for on-time 4–5★ customers; moving repeat rate from `3.0% → 5.0%` adds **~1,870 incremental orders (~R$ 300K GMV)** at minimal acquisition cost.
4. **[P3] Seller SLA & Catalog Governance**: Audit top-volume, lower-rated `bed_bath_table` (`3.92 ★`) sellers and enforce mandatory category/weight fields at listing creation (`DQ-07`/`DQ-08`).
