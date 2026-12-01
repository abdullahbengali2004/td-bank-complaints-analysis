-- 04_validation.sql
-- Step 4: sanity checks on the clean tables.
-- Run after 01_explore.sql and 02_clean.sql:
--   python3 scripts/run_sql.py sql/04_validation.sql
-- Most checks print a "result" column that says PASS or FAIL,
-- so problems are easy to spot. Spot-checks against the CFPB website
-- are in scripts/spot_check_cfpb.py.


------------------------------------------------------------
-- V1: ROW COUNTS FROM RAW TO CLEAN (a "funnel")
------------------------------------------------------------
-- Each row shows how many complaints are left after one more filter.
-- The last two rows must match: what we expect vs what is in complaints_clean.
-- Expected = our 12 company names, 2019 onward, minus bought banks'
-- complaints from before their from_year.

-- Q1: Row count funnel
WITH our_names AS (
    SELECT r.*, b.from_year
    FROM complaints_raw AS r
    JOIN bank_lookup AS b ON r.company = b.company
)
SELECT '1. all complaints in the raw file' AS step, COUNT(*) AS n_rows FROM complaints_raw
UNION ALL
SELECT '2. our 12 company names, any year', COUNT(*) FROM our_names
UNION ALL
SELECT '3. ...received 2019 or later', COUNT(*) FROM our_names WHERE date_received >= '2019-01-01'
UNION ALL
SELECT '4. ...minus bought banks before from_year (expected)', COUNT(*)
FROM our_names
WHERE date_received >= '2019-01-01'
  AND CAST(LEFT(date_received, 4) AS INTEGER) >= from_year
UNION ALL
SELECT '5. rows in complaints_clean (actual)', COUNT(*) FROM complaints_clean
ORDER BY step;
-- Found: 19,225,276 raw -> 157,532 for our 12 names -> 108,811 from 2019 -> 105,626 after the merger rule.
-- Expected (105,626) = actual (105,626). PASS. The merger rule removed 3,185 rows (bought banks before they were bought).


------------------------------------------------------------
-- V2: DUPLICATES
------------------------------------------------------------

-- Q2: No complaint ID should appear twice (in clean, and in the whole raw file).
SELECT 'complaints_clean' AS table_name,
       COUNT(*) AS n_rows,
       COUNT(DISTINCT complaint_id) AS n_unique_ids,
       CASE WHEN COUNT(*) = COUNT(DISTINCT complaint_id) THEN 'PASS' ELSE 'FAIL' END AS result
FROM complaints_clean
UNION ALL
SELECT 'complaints_raw', COUNT(*), COUNT(DISTINCT complaint_id),
       CASE WHEN COUNT(*) = COUNT(DISTINCT complaint_id) THEN 'PASS' ELSE 'FAIL' END
FROM complaints_raw;
-- Found: PASS for both. No duplicate complaint IDs in the clean table or in all 19.2 million raw rows.

-- Q3: deposits should have exactly one row per bank per year.
SELECT COUNT(*) AS n_rows,
       COUNT(DISTINCT bank || '-' || year) AS n_unique_bank_years,
       CASE WHEN COUNT(*) = COUNT(DISTINCT bank || '-' || year) THEN 'PASS' ELSE 'FAIL' END AS result
FROM deposits;
-- Found: PASS. 42 rows, 42 unique bank-years.


------------------------------------------------------------
-- V3: DO COMPLAINTS AND DEPOSITS LINE UP?
------------------------------------------------------------

-- Q4: Every bank-year in complaints_clean (2019 to 2025) must have a deposits row.
-- LEFT JOIN keeps every complaint bank-year; if no deposits row matches,
-- the deposits columns come back blank (NULL), which means a problem.
WITH complaint_bank_years AS (
    SELECT DISTINCT bank, year
    FROM complaints_clean
    WHERE year BETWEEN 2019 AND 2025
)
SELECT COUNT(*) AS n_bank_years,
       SUM(CASE WHEN d.bank IS NULL THEN 1 ELSE 0 END) AS n_missing_deposits,
       CASE WHEN SUM(CASE WHEN d.bank IS NULL THEN 1 ELSE 0 END) = 0 AND COUNT(*) = 42
            THEN 'PASS' ELSE 'FAIL' END AS result
FROM complaint_bank_years AS c
LEFT JOIN deposits AS d
    ON c.bank = d.bank AND c.year = d.year;
-- Found: PASS. All 42 bank-years (6 banks x 2019 to 2025) have a deposits row. None missing.

-- Q5: And the other way: every bank in deposits must have complaints.
SELECT d.bank,
       COUNT(DISTINCT d.year) AS deposit_years,
       (SELECT COUNT(*) FROM complaints_clean AS c WHERE c.bank = d.bank) AS n_complaints,
       CASE WHEN (SELECT COUNT(*) FROM complaints_clean AS c WHERE c.bank = d.bank) > 0
            THEN 'PASS' ELSE 'FAIL' END AS result
FROM deposits AS d
GROUP BY d.bank
ORDER BY d.bank;
-- Found: PASS. All 6 banks have 7 years of deposits and complaints in complaints_clean.

-- Q6: TD should have 2 charters in every year, every other bank 1.
SELECT bank, MIN(n_charters) AS min_charters, MAX(n_charters) AS max_charters,
       CASE WHEN (bank = 'TD' AND MIN(n_charters) = 2 AND MAX(n_charters) = 2)
              OR (bank <> 'TD' AND MIN(n_charters) = 1 AND MAX(n_charters) = 1)
            THEN 'PASS' ELSE 'FAIL' END AS result
FROM deposits
GROUP BY bank
ORDER BY bank;
-- Found: PASS. TD has 2 charters every year, every other bank has 1.


------------------------------------------------------------
-- V4: VALUES LOOK RIGHT
------------------------------------------------------------

-- Q7: No blanks in the columns the analysis depends on, and dates in range.
SELECT COUNT(*) AS n_rows,
       COUNT(*) - COUNT(complaint_id)     AS blank_id,
       COUNT(*) - COUNT(date_received)    AS blank_date,
       COUNT(*) - COUNT(bank)             AS blank_bank,
       COUNT(*) - COUNT(product)          AS blank_product,
       COUNT(*) - COUNT(issue)            AS blank_issue,
       COUNT(*) - COUNT(company_response) AS blank_response,
       COUNT(*) - COUNT(timely_response)  AS blank_timely,
       MIN(date_received) AS first_date,
       MAX(date_received) AS last_date,
       CASE WHEN COUNT(*) = COUNT(complaint_id) AND COUNT(*) = COUNT(date_received)
             AND COUNT(*) = COUNT(bank) AND COUNT(*) = COUNT(product)
             AND COUNT(*) = COUNT(issue) AND COUNT(*) = COUNT(company_response)
             AND COUNT(*) = COUNT(timely_response)
             AND MIN(date_received) >= DATE '2019-01-01'
            THEN 'PASS' ELSE 'FAIL' END AS result
FROM complaints_clean;
-- Found: PASS. 0 blanks in key columns. Dates run 2019-01-01 to 2026-11-16.

-- Q8: Deposits should be positive and not jump wildly from one year to the next.
-- LAG(x) looks at the previous row's value (here, last year's deposits for the same bank).
-- We flag any change bigger than 40% so we can check it has a real reason (like a merger).
WITH d AS (
    SELECT bank, year, deposits_billions,
           LAG(deposits_billions) OVER (PARTITION BY bank ORDER BY year) AS prev_billions
    FROM deposits
)
SELECT bank, year,
       ROUND(prev_billions, 1)     AS prev_billions,
       ROUND(deposits_billions, 1) AS deposits_billions,
       ROUND(100 * (deposits_billions - prev_billions) / prev_billions, 1) AS pct_change,
       CASE WHEN deposits_billions <= 0 THEN 'FAIL'
            WHEN ABS(deposits_billions - prev_billions) / prev_billions > 0.40 THEN 'CHECK'
            ELSE 'PASS' END AS result
FROM d
WHERE prev_billions IS NOT NULL
  AND (deposits_billions <= 0 OR ABS(deposits_billions - prev_billions) / prev_billions > 0.20)
ORDER BY bank, year;
-- Found: One CHECK: BMO 2023 +45.5%, explained by buying Bank of the West (Feb 2023). Other 20%+ jumps:
-- TD +31.0% and PNC +28.6% in 2020 (pandemic deposit surge across US banks), PNC 2021 +21.8% (bought BBVA USA, June 2021,
-- now included: this check is how we noticed BBVA was missing, see AI_LOG.md),
-- M&T 2020 +25.6% and 2022 +24.1% (bought People's United). No zero or negative deposits.


------------------------------------------------------------
-- V5: DID THE RENAMING WORK AS PLANNED?
------------------------------------------------------------

-- Q9: Every (original product -> clean product) pair that changed, with counts.
-- This should only show the renames we planned in 02_clean.sql.
SELECT product_original, product, COUNT(*) AS n_rows
FROM complaints_clean
WHERE product <> product_original
GROUP BY product_original, product
ORDER BY product_original, n_rows DESC;
-- Found: Only the 5 planned renames. 5,184 + 129 credit/prepaid card, 7,184 + 29 credit reporting/repair, 1,205 payday loan.

-- Q10: Only one issue name should have been changed.
SELECT issue_original, issue, COUNT(*) AS n_rows
FROM complaints_clean
WHERE issue <> issue_original
GROUP BY issue_original, issue;
-- Found: Only the one planned issue rename, 1,784 rows.

-- Q11: Renaming must not add or lose rows: totals before and after should match.
SELECT (SELECT COUNT(*) FROM complaints_clean) AS total_rows,
       (SELECT SUM(n) FROM (SELECT COUNT(*) AS n FROM complaints_clean GROUP BY product))          AS sum_by_clean_product,
       (SELECT SUM(n) FROM (SELECT COUNT(*) AS n FROM complaints_clean GROUP BY product_original)) AS sum_by_original_product,
       CASE WHEN (SELECT COUNT(*) FROM complaints_clean)
               = (SELECT SUM(n) FROM (SELECT COUNT(*) AS n FROM complaints_clean GROUP BY product))
            THEN 'PASS' ELSE 'FAIL' END AS result;
-- Found: PASS. 105,626 rows before and after renaming. Nothing added or lost.


------------------------------------------------------------
-- V6: NUMBERS TO SPOT-CHECK AGAINST THE CFPB WEBSITE
------------------------------------------------------------
-- scripts/spot_check_cfpb.py asks the CFPB website for the same counts.

-- Q12: Our counts for the spot-check cases.
SELECT 'TD 2019'                      AS spot_check, COUNT(*) AS our_count FROM complaints_clean WHERE bank = 'TD' AND year = 2019
UNION ALL
SELECT 'TD 2025',                     COUNT(*) FROM complaints_clean WHERE bank = 'TD' AND year = 2025
UNION ALL
SELECT 'TD 2025, NY only',            COUNT(*) FROM complaints_clean WHERE bank = 'TD' AND year = 2025 AND state = 'NY'
UNION ALL
SELECT 'TD 2025, monetary relief',    COUNT(*) FROM complaints_clean WHERE bank = 'TD' AND year = 2025 AND company_response = 'Closed with monetary relief'
UNION ALL
SELECT 'PNC 2020 (spike year)',       COUNT(*) FROM complaints_clean WHERE bank = 'PNC' AND year = 2020
UNION ALL
SELECT 'PNC 2021 (with BBVA)',        COUNT(*) FROM complaints_clean WHERE bank = 'PNC' AND year = 2021
UNION ALL
SELECT 'Truist 2019 (with SunTrust and BB&T)', COUNT(*) FROM complaints_clean WHERE bank = 'Truist' AND year = 2019
UNION ALL
SELECT 'BMO 2023 (with Bank of the West)',     COUNT(*) FROM complaints_clean WHERE bank = 'BMO' AND year = 2023;
-- Found: All 8 counts match the CFPB website's API exactly (checked 2026-11-18, see AI_LOG.md).
