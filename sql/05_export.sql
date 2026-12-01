-- 05_export.sql
-- Step 6: write dashboard-ready CSVs to data/clean/, one per dashboard visual.
-- Run after 02_clean.sql:  python3 scripts/run_sql.py sql/05_export.sql
--
-- Design choices:
-- - "Long" format (one row per bank / year / product etc.), which is what Tableau
--   works best with. Bank, year and product are columns wherever they make
--   sense, so the dashboard filters work on every visual.
-- - Rates use full years only (2019 to 2025), because 2026 is partial and has no
--   year-end deposits. The monthly trend runs to Oct 2026 (the last full month).
-- - Percentages are stored as numbers like 27.5 (meaning 27.5%).
-- - COPY (query) TO 'file' writes a query's result straight to a CSV file.


------------------------------------------------------------
-- 1. KPI CARDS + 2. BAR CHART: one row per bank per year
------------------------------------------------------------
-- Used by: KPI cards (complaints, rate vs peers, timely rate, relief rate)
-- and the bar chart of complaints per $1B by bank.
-- peers_per_1b = the other 5 banks pooled: (all 6 banks' complaints - this bank's)
-- / (all 6 banks' deposits - this bank's). SUM(...) OVER (PARTITION BY year)
-- gives the all-bank total for that year on every row.
COPY (
    WITH yearly AS (
        SELECT bank,
               year,
               COUNT(*)                                                         AS n_complaints,
               SUM(CASE WHEN timely_response = 'Yes' THEN 1 ELSE 0 END)                  AS n_timely,
               SUM(CASE WHEN company_response <> 'In progress' THEN 1 ELSE 0 END)        AS n_closed,
               SUM(CASE WHEN company_response IN ('Closed with monetary relief',
                                                  'Closed with non-monetary relief') THEN 1 ELSE 0 END) AS n_relief
        FROM complaints_clean
        WHERE year BETWEEN 2019 AND 2025
        GROUP BY bank, year
    ),
    joined AS (
        SELECT y.*, d.deposits_billions
        FROM yearly AS y
        JOIN deposits AS d ON y.bank = d.bank AND y.year = d.year
    )
    SELECT bank,
           year,
           n_complaints,
           ROUND(deposits_billions, 2)                                   AS deposits_billions,
           ROUND(n_complaints / deposits_billions, 3)                    AS complaints_per_1b,
           ROUND((SUM(n_complaints) OVER (PARTITION BY year) - n_complaints)
               / (SUM(deposits_billions) OVER (PARTITION BY year) - deposits_billions), 3) AS peers_per_1b,
           RANK() OVER (PARTITION BY year ORDER BY n_complaints / deposits_billions DESC) AS rank_per_1b,
           ROUND(100.0 * n_timely / n_complaints, 1)                     AS timely_rate_pct,
           ROUND(100.0 * n_relief / n_closed, 1)                         AS relief_rate_pct,
           CASE WHEN bank = 'TD' THEN 'TD' ELSE 'Peer' END               AS bank_group
    FROM joined
    ORDER BY year, bank
) TO 'data/clean/01_bank_year_kpis.csv' (HEADER);


------------------------------------------------------------
-- 3. TREND LINE: complaints per month per bank per product
------------------------------------------------------------
-- Used by: TD trend line by product (filter bank = TD), with year and product filters.
-- Jan 2019 to Oct 2026. November 2026 is left out because it's only partly in the data.
COPY (
    SELECT bank,
           year,
           CAST(year_month AS DATE) AS year_month,  -- DATE_TRUNC gives a timestamp; Tableau only needs the date
           product,
           COUNT(*) AS n_complaints
    FROM complaints_clean
    WHERE year_month <= DATE '2026-10-01'
    GROUP BY bank, year, year_month, product
    ORDER BY bank, year_month, product
) TO 'data/clean/02_monthly_trend_by_product.csv' (HEADER);


------------------------------------------------------------
-- 4. ISSUE BREAKDOWN: complaints per bank per year per product + issue
------------------------------------------------------------
-- Used by: top 10 issues chart (Tableau's Top N filter picks the top 10
-- after the bank / year / product filters are applied).
-- share_of_bank_year_pct = this issue's share of that bank's complaints that year.
COPY (
    SELECT bank,
           year,
           product,
           issue,
           COUNT(*) AS n_complaints,
           ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY bank, year), 2) AS share_of_bank_year_pct
    FROM complaints_clean
    WHERE year BETWEEN 2019 AND 2025
    GROUP BY bank, year, product, issue
    ORDER BY bank, year, n_complaints DESC, product, issue  -- product and issue break ties, so every run gives the same row order
) TO 'data/clean/03_issues_by_bank_year.csv' (HEADER);


------------------------------------------------------------
-- 5. STATE MAP: complaints per bank per year per state per product
------------------------------------------------------------
-- Used by: US state map. "Unknown" state rows are kept so totals still add up,
-- but they won't appear on the map.
COPY (
    SELECT bank,
           year,
           state,
           product,
           COUNT(*) AS n_complaints
    FROM complaints_clean
    WHERE year BETWEEN 2019 AND 2025
    GROUP BY bank, year, state, product
    ORDER BY bank, year, state, product
) TO 'data/clean/04_state_by_bank_year.csv' (HEADER);


------------------------------------------------------------
-- CHECK THE FILES: read each CSV back and compare totals with complaints_clean
------------------------------------------------------------

-- Q1: Each file's total complaints should equal complaints_clean for the same period.
SELECT '01_bank_year_kpis' AS file,
       (SELECT SUM(n_complaints) FROM read_csv('data/clean/01_bank_year_kpis.csv')) AS file_total,
       (SELECT COUNT(*) FROM complaints_clean WHERE year BETWEEN 2019 AND 2025)   AS expected,
       'complaints 2019-2025' AS period
UNION ALL
SELECT '02_monthly_trend_by_product',
       (SELECT SUM(n_complaints) FROM read_csv('data/clean/02_monthly_trend_by_product.csv')),
       (SELECT COUNT(*) FROM complaints_clean WHERE year_month <= DATE '2026-10-01'),
       'complaints Jan 2019 - Oct 2026'
UNION ALL
SELECT '03_issues_by_bank_year',
       (SELECT SUM(n_complaints) FROM read_csv('data/clean/03_issues_by_bank_year.csv')),
       (SELECT COUNT(*) FROM complaints_clean WHERE year BETWEEN 2019 AND 2025),
       'complaints 2019-2025'
UNION ALL
SELECT '04_state_by_bank_year',
       (SELECT SUM(n_complaints) FROM read_csv('data/clean/04_state_by_bank_year.csv')),
       (SELECT COUNT(*) FROM complaints_clean WHERE year BETWEEN 2019 AND 2025),
       'complaints 2019-2025';
-- Found: PASS for all 4 files. 87,414 complaints for 2019 to 2025 in files 01, 03 and 04, and 105,395 for
-- Jan 2019 to Oct 2026 in file 02 (105,626 minus the 231 from the partial November 2026).

-- Q2: Row counts per file, and the TD 2025 row from the KPI file (should match 03_analysis.sql).
SELECT 'rows in 01' AS item, COUNT(*)::VARCHAR AS value FROM read_csv('data/clean/01_bank_year_kpis.csv')
UNION ALL SELECT 'rows in 02', COUNT(*)::VARCHAR FROM read_csv('data/clean/02_monthly_trend_by_product.csv')
UNION ALL SELECT 'rows in 03', COUNT(*)::VARCHAR FROM read_csv('data/clean/03_issues_by_bank_year.csv')
UNION ALL SELECT 'rows in 04', COUNT(*)::VARCHAR FROM read_csv('data/clean/04_state_by_bank_year.csv')
UNION ALL
SELECT 'TD 2025: per_1b / peers_per_1b / timely / relief',
       complaints_per_1b || ' / ' || peers_per_1b || ' / ' || timely_rate_pct || ' / ' || relief_rate_pct
FROM read_csv('data/clean/01_bank_year_kpis.csv')
WHERE bank = 'TD' AND year = 2025;
-- Found: 42 / 4,673 / 2,871 / 8,990 rows. TD 2025 = 17.914 per $1B vs 8.99 for peers, 100.0% timely, 27.5% relief,
-- the same as 03_analysis.sql (Q3 and Q7).
