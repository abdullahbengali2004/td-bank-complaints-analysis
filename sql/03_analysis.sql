-- 03_analysis.sql
-- Step 5: the core analysis.
-- Uses the clean tables from 02_clean.sql: complaints_clean and deposits.
-- Run from the project root:  python3 scripts/run_sql.py sql/03_analysis.sql
--
-- Two rules used all through this file:
-- 1) Full years only (2019 to 2025) for anything compared across years.
--    2026 is a partial year (to Nov 17) and has no year-end deposits yet.
-- 2) 2025 is the "latest full year" for snapshot numbers.


------------------------------------------------------------
-- TASK 1: Complaints per year per bank, and year-over-year change (LAG)
------------------------------------------------------------

-- Q1: Complaints per bank per year, with last year's count and the % change.
-- Step 1 (the CTE "yearly"): count complaints per bank per year.
-- Step 2: LAG() looks back one row within the same bank (PARTITION BY bank),
--         going in year order (ORDER BY year), to get last year's count.
-- 100.0 (not 100) makes sure SQL keeps the decimals.
WITH yearly AS (
    SELECT bank, year, COUNT(*) AS n_complaints
    FROM complaints_clean
    WHERE year BETWEEN 2019 AND 2025
    GROUP BY bank, year
)
SELECT bank,
       year,
       n_complaints,
       LAG(n_complaints) OVER (PARTITION BY bank ORDER BY year) AS prev_complaints,
       ROUND(100.0 * (n_complaints - LAG(n_complaints) OVER (PARTITION BY bank ORDER BY year))
             / LAG(n_complaints) OVER (PARTITION BY bank ORDER BY year), 1) AS yoy_change_pct
FROM yearly
ORDER BY bank, year;
-- Found: TD's complaints rose every year except 2022, from 1,881 (2019) to 5,594 (2025), and +38.4% in 2025 alone.
-- Truist (+29.3%), PNC (+26.5%) and M&T (+26.3%) also rose in 2025, so part of it is industry-wide.
-- Big one-off jumps: BMO 2023 (+202.2%, Bank of the West joined), PNC 2020 (+171.3%, a spike that faded by 2022).


------------------------------------------------------------
-- TASK 2: Complaints per $1 billion in deposits, per bank per year
------------------------------------------------------------

-- Q2: The fair comparison. Divide each bank's complaints by its deposits (in $ billions).
-- The JOIN matches each bank-year of complaints with the same bank-year of deposits.
-- RANK() orders the banks within each year: 1 = most complaints per $1B.
WITH yearly AS (
    SELECT bank, year, COUNT(*) AS n_complaints
    FROM complaints_clean
    WHERE year BETWEEN 2019 AND 2025
    GROUP BY bank, year
)
SELECT y.bank,
       y.year,
       y.n_complaints,
       ROUND(d.deposits_billions, 1)                          AS deposits_billions,
       ROUND(y.n_complaints / d.deposits_billions, 2)         AS complaints_per_1b,
       RANK() OVER (PARTITION BY y.year
                    ORDER BY y.n_complaints / d.deposits_billions DESC) AS rank_in_year
FROM yearly AS y
JOIN deposits AS d
    ON y.bank = d.bank AND y.year = d.year
ORDER BY y.year, rank_in_year;
-- Found: In 2025 TD has the most complaints per $1B of all 6 banks: 17.91, vs 12.54 for Truist (2nd) and 6.23 for BMO (lowest).
-- TD was 2nd every year from 2019 to 2023 and 1st in 2024 and 2025. Part of the rise is TD's deposits falling
-- (396.7B in 2021 to 312.3B in 2025) while complaints went up, so both sides of the ratio moved against TD.

-- Q3: TD vs the peer group each year.
-- Peer rate = all 5 peers' complaints added up / all 5 peers' deposits added up.
-- (This "pooled" rate weights big banks more, like one combined peer bank.
-- A simple average of the 5 rates would let tiny BMO count as much as huge PNC.)
-- td_vs_peers = TD's rate / peer rate. 1.50 means TD gets 50% more complaints per $1B.
WITH yearly AS (
    SELECT bank, year, COUNT(*) AS n_complaints
    FROM complaints_clean
    WHERE year BETWEEN 2019 AND 2025
    GROUP BY bank, year
),
with_deposits AS (
    SELECT y.bank, y.year, y.n_complaints, d.deposits_billions
    FROM yearly AS y
    JOIN deposits AS d ON y.bank = d.bank AND y.year = d.year
)
SELECT year,
       ROUND(SUM(CASE WHEN bank = 'TD' THEN n_complaints ELSE 0 END)
             / SUM(CASE WHEN bank = 'TD' THEN deposits_billions ELSE 0 END), 2)  AS td_per_1b,
       ROUND(SUM(CASE WHEN bank <> 'TD' THEN n_complaints ELSE 0 END)
             / SUM(CASE WHEN bank <> 'TD' THEN deposits_billions ELSE 0 END), 2) AS peers_per_1b,
       ROUND((SUM(CASE WHEN bank = 'TD' THEN n_complaints ELSE 0 END)
              / SUM(CASE WHEN bank = 'TD' THEN deposits_billions ELSE 0 END))
           / (SUM(CASE WHEN bank <> 'TD' THEN n_complaints ELSE 0 END)
              / SUM(CASE WHEN bank <> 'TD' THEN deposits_billions ELSE 0 END)), 2) AS td_vs_peers
FROM with_deposits
GROUP BY year
ORDER BY year;
-- Found: TD's rate was about equal to peers in 2020 (1.0x) but grew to 1.99x the peer rate in 2025
-- (17.91 vs 8.99 complaints per $1B). The gap widened every year from 2022 to 2025 (1.31x, 1.45x, 1.62x, 1.99x).


------------------------------------------------------------
-- TASK 3: TD's top products and issues, and their share of TD's total
------------------------------------------------------------

-- Q4: TD complaints by product: 2019 vs 2025, and each product's share of TD's 2025 total.
-- SUM(...) OVER () adds up the whole column, so each row can be divided by the total.
WITH td_products AS (
    SELECT product,
           SUM(CASE WHEN year = 2019 THEN 1 ELSE 0 END) AS n_2019,
           SUM(CASE WHEN year = 2025 THEN 1 ELSE 0 END) AS n_2025
    FROM complaints_clean
    WHERE bank = 'TD'
    GROUP BY product
)
SELECT product,
       n_2019,
       n_2025,
       ROUND(100.0 * n_2025 / SUM(n_2025) OVER (), 1) AS share_2025_pct,
       n_2025 - n_2019                                AS change_2019_to_2025
FROM td_products
ORDER BY n_2025 DESC;
-- Found: In 2025, credit reporting is TD's biggest product (1,834 complaints, 32.8%), then checking/savings (1,290, 23.1%),
-- credit card (1,191, 21.3%) and debt collection (762, 13.6%). Credit reporting grew the most since 2019 (+1,537).
-- Together these four are 90.8% of TD's 2025 complaints.

-- Q5: TD's top 10 product + issue pairs in 2025, with share of TD's 2025 total.
-- We use product AND issue together, because the same issue (like "Incorrect information
-- on your report") can mean different things for a credit card vs a mortgage.
-- n_2024 shows if each one is growing.
WITH td_issues AS (
    SELECT product,
           issue,
           SUM(CASE WHEN year = 2024 THEN 1 ELSE 0 END) AS n_2024,
           SUM(CASE WHEN year = 2025 THEN 1 ELSE 0 END) AS n_2025
    FROM complaints_clean
    WHERE bank = 'TD'
    GROUP BY product, issue
)
SELECT product,
       issue,
       n_2024,
       n_2025,
       ROUND(100.0 * n_2025 / SUM(n_2025) OVER (), 1) AS share_2025_pct
FROM td_issues
ORDER BY n_2025 DESC
LIMIT 10;
-- Found: #1 is credit reporting "Incorrect information on your report" (972, 17.4% of TD's 2025 total, up from 566 in 2024).
-- #2 is checking "Managing an account" (724, 12.9%). Debt collection "Took or threatened to take negative or legal action"
-- jumped from 38 to 305 (see Q10). The top 10 make up 69.9% of TD's 2025 complaints.


------------------------------------------------------------
-- TASK 4: Rank banks within each product (RANK ... PARTITION BY product)
------------------------------------------------------------

-- Q6: For 2025, complaints per $1B for each bank in each product, ranked within the product.
-- PARTITION BY product restarts the ranking for each product, so we see who is
-- worst (rank 1) for checking accounts, for credit cards, and so on.
-- Only products with at least 100 complaints across all 6 banks in 2025, so ranks mean something.
WITH by_product AS (
    SELECT c.product, c.bank, COUNT(*) AS n_complaints, d.deposits_billions
    FROM complaints_clean AS c
    JOIN deposits AS d ON c.bank = d.bank AND c.year = d.year
    WHERE c.year = 2025
    GROUP BY c.product, c.bank, d.deposits_billions
),
big_products AS (
    SELECT product FROM by_product GROUP BY product HAVING SUM(n_complaints) >= 100
)
SELECT b.product,
       b.bank,
       b.n_complaints,
       ROUND(b.n_complaints / b.deposits_billions, 2) AS complaints_per_1b,
       RANK() OVER (PARTITION BY b.product
                    ORDER BY b.n_complaints / b.deposits_billions DESC) AS rank_in_product
FROM by_product AS b
JOIN big_products AS p ON b.product = p.product
ORDER BY b.product, rank_in_product;
-- Found: Per $1B, TD ranks 1st (worst) in 2025 for credit reporting (5.87 vs 3.71 next), credit card (3.81 vs 0.92 next),
-- debt collection (2.44 vs 0.95 next) and money transfer (0.53, near-tie with PNC). TD is mid-pack for checking (3rd)
-- and near the bottom for mortgages (5th) and personal loans (6th). TD's gap is about credit products, not branches.
-- Caveat: TD issues store cards (like Target's) that most peers don't, so its card book is bigger relative to deposits.


------------------------------------------------------------
-- TASK 5: Timely response rate and relief rate by bank
------------------------------------------------------------

-- Q7: For each bank in 2025, and for 2019 to 2025 combined:
--   timely_rate = % of complaints answered on time
--   relief_rate = % of closed complaints that ended with money back (monetary)
--                 or another fix (non-monetary), instead of just an explanation.
-- "In progress" complaints are left out of the relief rate, since they have no outcome yet.
-- Step 1 (flags): turn each complaint into 1/0 flags with CASE WHEN, so we can add them up.
-- Step 2 (rates_2025): add up the flags for 2025 and divide to get each rate.
-- Step 3 (rates_all): the same relief rate for 2019 to 2025 combined.
WITH flags AS (
    SELECT bank,
           year,
           CASE WHEN timely_response = 'Yes' THEN 1 ELSE 0 END                            AS is_timely,
           CASE WHEN company_response = 'Closed with monetary relief' THEN 1 ELSE 0 END     AS is_monetary,
           CASE WHEN company_response = 'Closed with non-monetary relief' THEN 1 ELSE 0 END AS is_non_monetary,
           CASE WHEN company_response <> 'In progress' THEN 1 ELSE 0 END                  AS is_closed
    FROM complaints_clean
    WHERE year BETWEEN 2019 AND 2025
),
rates_2025 AS (
    SELECT bank,
           COUNT(*)                                                              AS n_2025,
           ROUND(100.0 * SUM(is_timely) / COUNT(*), 1)                           AS timely_rate_2025,
           ROUND(100.0 * SUM(is_monetary) / SUM(is_closed), 1)                   AS monetary_rate_2025,
           ROUND(100.0 * SUM(is_non_monetary) / SUM(is_closed), 1)               AS non_monetary_rate_2025,
           ROUND(100.0 * (SUM(is_monetary) + SUM(is_non_monetary)) / SUM(is_closed), 1) AS relief_rate_2025
    FROM flags
    WHERE year = 2025
    GROUP BY bank
),
rates_all AS (
    SELECT bank,
           ROUND(100.0 * (SUM(is_monetary) + SUM(is_non_monetary)) / SUM(is_closed), 1) AS relief_rate_2019_2025
    FROM flags
    GROUP BY bank
)
SELECT r.bank,
       r.n_2025,
       r.timely_rate_2025,
       r.monetary_rate_2025,
       r.non_monetary_rate_2025,
       r.relief_rate_2025,
       a.relief_rate_2019_2025
FROM rates_2025 AS r
JOIN rates_all AS a ON r.bank = a.bank
ORDER BY r.relief_rate_2025 DESC;
-- Found: All banks answer on time almost always (99.9 to 100%), so timeliness doesn't separate them.
-- TD's relief rate is high: 27.5% in 2025 (2nd after BMO's 27.8%) and 34.5% across 2019 to 2025 (the highest).
-- So TD fixes a lot of complaints once filed; the problem is how many come in. Caveat: banks code responses
-- differently (Citizens reports 0.0% non-monetary relief), so compare relief rates with care.


------------------------------------------------------------
-- TASK 6: TD complaints by state
------------------------------------------------------------

-- Q8: TD's top 15 states for 2019 to 2025, with share of TD's total,
-- and how much of each state's complaints are about credit cards.
-- The credit card column helps explain states far from TD's East Coast branches.
SELECT state,
       COUNT(*)                                                     AS n_complaints,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)           AS share_pct,
       ROUND(100.0 * SUM(CASE WHEN product = 'Credit card' THEN 1 ELSE 0 END) / COUNT(*), 1) AS credit_card_pct
FROM complaints_clean
WHERE bank = 'TD' AND year BETWEEN 2019 AND 2025
GROUP BY state
ORDER BY n_complaints DESC
LIMIT 15;
-- Found: NY (3,978, 16.6%), FL (3,069, 12.8%), NJ (2,294, 9.6%) and CA (2,282, 9.5%) lead, 2019 to 2025.
-- CA, TX and IL are in the top 10 even though TD's branches are on the East Coast (see Q9).


------------------------------------------------------------
-- FOLLOW-UP CHECKS (added after reading the results above)
------------------------------------------------------------

-- Q9: Why does TD get so many complaints from states with no TD branches (like CA)?
-- Compare TD's product mix in CA (no branches) with NY and FL (many branches), 2019 to 2025.
-- Each column is the % of that state's TD complaints in each product.
-- Step 1 (td): only TD complaints from 2019 to 2025.
-- Step 2 (state_totals): how many TD complaints each state has in total.
-- Step 3: count each product per state with CASE WHEN, and divide by that state's total.
WITH td AS (
    SELECT product, state
    FROM complaints_clean
    WHERE bank = 'TD' AND year BETWEEN 2019 AND 2025
),
state_totals AS (
    SELECT SUM(CASE WHEN state = 'CA' THEN 1 ELSE 0 END) AS ca_total,
           SUM(CASE WHEN state = 'NY' THEN 1 ELSE 0 END) AS ny_total,
           SUM(CASE WHEN state = 'FL' THEN 1 ELSE 0 END) AS fl_total
    FROM td
)
SELECT td.product,
       ROUND(100.0 * SUM(CASE WHEN td.state = 'CA' THEN 1 ELSE 0 END) / s.ca_total, 1) AS ca_pct,
       ROUND(100.0 * SUM(CASE WHEN td.state = 'NY' THEN 1 ELSE 0 END) / s.ny_total, 1) AS ny_pct,
       ROUND(100.0 * SUM(CASE WHEN td.state = 'FL' THEN 1 ELSE 0 END) / s.fl_total, 1) AS fl_pct
FROM td
CROSS JOIN state_totals AS s
GROUP BY td.product, s.ca_total, s.ny_total, s.fl_total
ORDER BY ca_pct DESC
LIMIT 6;
-- Found: In CA, only 3.8% of TD complaints are about checking/savings, vs 44.4% in NY and 35.6% in FL.
-- CA complaints are mostly credit reporting (44.4%), credit card (28.3%) and debt collection (17.1%).
-- So complaints outside the branch area come from TD's credit products (likely its store cards), not branches.

-- Q10: Is TD's jump in debt collection "negative or legal action" complaints steady or a spike?
-- Count per month from Jan 2024 to the latest month.
-- Note: we group by year_month (a real date), not "month", because complaints_clean
-- already has a column called month (1 to 12). GROUP BY month would merge every January together.
SELECT strftime(year_month, '%Y-%m') AS month_label,
       COUNT(*) AS n_complaints,
       SUM(CASE WHEN subissue = 'Threatened or suggested your credit would be damaged' THEN 1 ELSE 0 END) AS n_credit_threat_subissue
FROM complaints_clean
WHERE bank = 'TD'
  AND issue = 'Took or threatened to take negative or legal action'
  AND year >= 2024
GROUP BY year_month
ORDER BY year_month;
-- Found: A wave, not steady growth. 1 to 8 a month in 2024, then rising from mid-2025 to a peak of 101 in Dec 2025,
-- then 3 to 14 a month since July 2026. Almost all are one sub-issue: "Threatened or suggested your credit would be damaged".
-- TD should check its own records for a collections process change or letter campaign in mid-2025.

-- Q11: Why a pooled peer rate? Compare it with a simple average of the 5 peer rates, for 2025.
-- Pooled = all peers' complaints / all peers' deposits (each bank weighted by its size).
-- Simple average = average of the 5 banks' own rates (tiny BMO counts as much as huge PNC).
WITH peers_2025 AS (
    SELECT c.bank, COUNT(*) AS n_complaints, d.deposits_billions
    FROM complaints_clean AS c
    JOIN deposits AS d ON c.bank = d.bank AND c.year = d.year
    WHERE c.year = 2025 AND c.bank <> 'TD'
    GROUP BY c.bank, d.deposits_billions
)
SELECT ROUND(SUM(n_complaints) / SUM(deposits_billions), 2)  AS pooled_rate,
       ROUND(AVG(n_complaints / deposits_billions), 2)        AS simple_average_rate
FROM peers_2025;
-- Found: pooled 8.99 vs simple average 8.67. We use pooled, so each peer counts in proportion to its size.
