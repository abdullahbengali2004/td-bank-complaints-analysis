-- 01_explore.sql
-- Step 2: load the raw data into DuckDB and take a first look.
-- Run from the project root:  python3 scripts/run_sql.py sql/01_explore.sql
-- Each query has a "-- Q" label and a "-- Found:" note on what we saw.


------------------------------------------------------------
-- LOAD
------------------------------------------------------------

-- Load the full CFPB CSV into a table, untouched.
-- all_varchar = true reads every column as text, so nothing gets
-- converted or lost by accident. We set proper types later in 02_clean.sql.
-- normalize_names = true turns headers like "Timely response?" into
-- simple names like timely_response, so we don't need quotes in SQL.
CREATE OR REPLACE TABLE complaints_raw AS
SELECT *
FROM read_csv('data/raw/complaints.csv', header = true, all_varchar = true, normalize_names = true);

-- Load the FDIC deposits file the same way.
CREATE OR REPLACE TABLE fdic_raw AS
SELECT *
FROM read_csv('data/raw/fdic_deposits.csv', header = true, all_varchar = true);


------------------------------------------------------------
-- SIZE AND COLUMNS
------------------------------------------------------------

-- Q1: How many rows are in each raw table?
SELECT 'complaints_raw' AS table_name, COUNT(*) AS n_rows FROM complaints_raw
UNION ALL
SELECT 'fdic_raw', COUNT(*) FROM fdic_raw;
-- Found: 19,225,276 complaints (matches the API total and the line count) and 217 FDIC rows (7 charters x 31 quarters).

-- Q2: What columns does the complaints table have?
SELECT column_name, data_type
FROM information_schema.columns
WHERE table_name = 'complaints_raw';
-- Found: 15 columns, all text for now. No narrative column, as expected after the August 2026 change.


------------------------------------------------------------
-- DATES
------------------------------------------------------------

-- Q3: What is the date range? Dates are text like '2023-05-14',
-- and that format sorts correctly, so MIN and MAX work on text.
SELECT MIN(date_received) AS first_date,
       MAX(date_received) AS last_date,
       SUM(CASE WHEN date_received IS NULL THEN 1 ELSE 0 END) AS missing_dates
FROM complaints_raw;
-- Found: Dec 1, 2011 to Nov 17, 2026. No missing dates. 2026 is a partial year (to Nov 17).

-- Q4: How many complaints per year (all companies)?
-- LEFT(date, 4) takes the first 4 characters, which is the year.
SELECT LEFT(date_received, 4) AS year, COUNT(*) AS n_complaints
FROM complaints_raw
GROUP BY year
ORDER BY year;
-- Found: Complaints rose from 277,239 (2019) to 5,442,922 (2025), almost all from credit reporting companies.
-- So total CFPB volume is not a fair baseline for banks. We compare banks to each other, not to the whole database.


------------------------------------------------------------
-- FINDING OUR BANKS
------------------------------------------------------------

-- Q5: Which company names match our banks, including names from
-- before mergers? ILIKE is a case-insensitive LIKE, and % means
-- "anything here". We search broadly first, then pick the right
-- names by hand (and confirm them with Abdullah).
SELECT company,
       COUNT(*) AS n_complaints,
       MIN(LEFT(date_received, 4)) AS first_year,
       MAX(LEFT(date_received, 4)) AS last_year
FROM complaints_raw
WHERE company ILIKE '%TD BANK%'
   OR company ILIKE '%BMO%'
   OR company ILIKE '%HARRIS BANK%'
   OR company ILIKE '%BANK OF THE WEST%'
   OR company ILIKE '%PNC%'
   OR company ILIKE '%TRUIST%'
   OR company ILIKE '%SUNTRUST%'
   OR company ILIKE '%BB&T%'
   OR company ILIKE '%BRANCH BANKING%'
   OR company ILIKE '%CITIZENS FINANCIAL%'
   OR company ILIKE '%CITIZENS BANK%'
   OR company ILIKE '%M&T%'
   OR company ILIKE '%MANUFACTURERS AND TRADERS%'
   OR company ILIKE '%PEOPLE''S UNITED%'
   OR company ILIKE '%PEOPLES UNITED%'
   -- added in Step 4, after the AI found it had missed these two mergers:
   OR company ILIKE '%BBVA%'
   OR company ILIKE '%INVESTORS BANK%'
GROUP BY company
ORDER BY n_complaints DESC;
-- Found: Our six names, plus 4 older names from mergers: SunTrust and BB&T (became Truist in Dec 2019),
-- Bank of the West (bought by BMO in 2023) and People's United (bought by M&T in 2022). Only one TD name.
-- "PEOPLES UNITED BANK" (no apostrophe) has just 1 complaint from 2017, so it doesn't matter for 2019 onward.
-- Added in Step 4: BBVA FINANCIAL CORPORATION (bought by PNC in 2021) and INVESTORS BANK (bought by Citizens in 2022).
-- The first version of this search missed them. They were caught when checking big deposit jumps in 04_validation.sql.

-- Q6: For the six names confirmed in Step 0, how many complaints per
-- year? This shows whether each bank has data for every year from 2019.
SELECT company,
       SUM(CASE WHEN LEFT(date_received, 4) = '2019' THEN 1 ELSE 0 END) AS y2019,
       SUM(CASE WHEN LEFT(date_received, 4) = '2020' THEN 1 ELSE 0 END) AS y2020,
       SUM(CASE WHEN LEFT(date_received, 4) = '2021' THEN 1 ELSE 0 END) AS y2021,
       SUM(CASE WHEN LEFT(date_received, 4) = '2022' THEN 1 ELSE 0 END) AS y2022,
       SUM(CASE WHEN LEFT(date_received, 4) = '2023' THEN 1 ELSE 0 END) AS y2023,
       SUM(CASE WHEN LEFT(date_received, 4) = '2024' THEN 1 ELSE 0 END) AS y2024,
       SUM(CASE WHEN LEFT(date_received, 4) = '2025' THEN 1 ELSE 0 END) AS y2025,
       SUM(CASE WHEN LEFT(date_received, 4) = '2026' THEN 1 ELSE 0 END) AS y2026_ytd
FROM complaints_raw
WHERE company IN ('TD BANK US HOLDING COMPANY', 'BMO BANK NATIONAL ASSOCIATION',
                  'PNC Bank N.A.', 'TRUIST FINANCIAL CORPORATION',
                  'CITIZENS FINANCIAL GROUP, INC.', 'M&T BANK CORPORATION')
GROUP BY company
ORDER BY company;
-- Found: Every bank has data every year, except Truist has only 1 complaint in 2019 because 2019 complaints
-- are under SunTrust (1,272) and BB&T (740). BMO jumps from 369 (2022) to 1,026 (2023), the year it took over Bank of the West.
-- PNC has a spike in 2020 (4,086, vs 1,506 in 2019 and 2,238 in 2021). TD rises every year except 2022.


------------------------------------------------------------
-- PRODUCTS AND ISSUES (our six banks, 2019 onward)
------------------------------------------------------------

-- Q7: Which products do our banks get complaints about?
-- first_year and last_year show if a product name was renamed over time.
SELECT product,
       COUNT(*) AS n_complaints,
       MIN(LEFT(date_received, 4)) AS first_year,
       MAX(LEFT(date_received, 4)) AS last_year
FROM complaints_raw
WHERE company IN ('TD BANK US HOLDING COMPANY', 'BMO BANK NATIONAL ASSOCIATION',
                  'PNC Bank N.A.', 'TRUIST FINANCIAL CORPORATION',
                  'CITIZENS FINANCIAL GROUP, INC.', 'M&T BANK CORPORATION')
  AND date_received >= '2019-01-01'
GROUP BY product
ORDER BY n_complaints DESC;
-- Found: Checking/savings is the biggest product (41,563). The CFPB renamed some products in 2023, for example
-- "Credit card or prepaid card" became "Credit card" and "Prepaid card". We must merge old and new names in 02_clean.sql
-- or trends will show fake drops and jumps in 2023.

-- Q8: How many different issues and sub-issues are there for our banks?
SELECT COUNT(DISTINCT issue) AS n_issues,
       COUNT(DISTINCT subissue) AS n_subissues,
       COUNT(DISTINCT product || ' / ' || issue) AS n_product_issue_pairs
FROM complaints_raw
WHERE company IN ('TD BANK US HOLDING COMPANY', 'BMO BANK NATIONAL ASSOCIATION',
                  'PNC Bank N.A.', 'TRUIST FINANCIAL CORPORATION',
                  'CITIZENS FINANCIAL GROUP, INC.', 'M&T BANK CORPORATION')
  AND date_received >= '2019-01-01';
-- Found: 89 issues, 206 sub-issues, 186 product/issue pairs. Too many for a chart, so we will group to the top 10 issues.

-- Q9: Top 15 issues for TD since 2019 (a first look, not the final analysis).
SELECT issue, COUNT(*) AS n_complaints
FROM complaints_raw
WHERE company = 'TD BANK US HOLDING COMPANY'
  AND date_received >= '2019-01-01'
GROUP BY issue
ORDER BY n_complaints DESC
LIMIT 15;
-- Found: TD's top issues are "Incorrect information on your report" (4,751) and "Managing an account" (4,629).
-- Credit reporting issues rank high, which means complaints about the info TD sends to credit bureaus.


------------------------------------------------------------
-- OTHER FIELDS WE WILL USE
------------------------------------------------------------

-- Q10: What values does "company response to consumer" have?
-- We need this for the relief rate (monetary / non-monetary relief).
SELECT company_response_to_consumer, COUNT(*) AS n_complaints
FROM complaints_raw
WHERE company IN ('TD BANK US HOLDING COMPANY', 'BMO BANK NATIONAL ASSOCIATION',
                  'PNC Bank N.A.', 'TRUIST FINANCIAL CORPORATION',
                  'CITIZENS FINANCIAL GROUP, INC.', 'M&T BANK CORPORATION')
  AND date_received >= '2019-01-01'
GROUP BY company_response_to_consumer
ORDER BY n_complaints DESC;
-- Found: 4 values: explanation (81,625), monetary relief (11,099), non-monetary relief (8,579), in progress (996).
-- "In progress" complaints have no outcome yet, so we should leave them out when calculating the relief rate.

-- Q11: What values do "timely response", "submitted via" and "tags" have?
SELECT 'timely_response' AS field, timely_response AS value, COUNT(*) AS n_complaints
FROM complaints_raw
WHERE company IN ('TD BANK US HOLDING COMPANY', 'BMO BANK NATIONAL ASSOCIATION',
                  'PNC Bank N.A.', 'TRUIST FINANCIAL CORPORATION',
                  'CITIZENS FINANCIAL GROUP, INC.', 'M&T BANK CORPORATION')
  AND date_received >= '2019-01-01'
GROUP BY timely_response
UNION ALL
SELECT 'submitted_via', submitted_via, COUNT(*)
FROM complaints_raw
WHERE company IN ('TD BANK US HOLDING COMPANY', 'BMO BANK NATIONAL ASSOCIATION',
                  'PNC Bank N.A.', 'TRUIST FINANCIAL CORPORATION',
                  'CITIZENS FINANCIAL GROUP, INC.', 'M&T BANK CORPORATION')
  AND date_received >= '2019-01-01'
GROUP BY submitted_via
UNION ALL
SELECT 'tags', tags, COUNT(*)
FROM complaints_raw
WHERE company IN ('TD BANK US HOLDING COMPANY', 'BMO BANK NATIONAL ASSOCIATION',
                  'PNC Bank N.A.', 'TRUIST FINANCIAL CORPORATION',
                  'CITIZENS FINANCIAL GROUP, INC.', 'M&T BANK CORPORATION')
  AND date_received >= '2019-01-01'
GROUP BY tags
ORDER BY field, n_complaints DESC;
-- Found: Timely response is almost always Yes (102,042 vs 257 No). Most complaints come via Web (85,357).
-- Tags are blank for 86,086 rows; blank just means no tag, not missing data.

-- Q12: Top 15 states for TD complaints since 2019, plus how many have no state.
SELECT COALESCE(state, '(missing)') AS state, COUNT(*) AS n_complaints
FROM complaints_raw
WHERE company = 'TD BANK US HOLDING COMPANY'
  AND date_received >= '2019-01-01'
GROUP BY state
ORDER BY n_complaints DESC, state  -- state breaks ties (IL and GA both have 851)
LIMIT 15;
-- Found: NY (4,844), FL (3,780), CA (2,853) and NJ (2,792) lead. CA and TX are outside TD's East Coast branch area,
-- possibly from TD Bank USA's store credit cards. Worth checking by product in the analysis.


------------------------------------------------------------
-- MISSING VALUES
------------------------------------------------------------

-- Q13: How many blanks (NULLs) in each column, for our six banks since 2019?
-- COUNT(*) counts all rows; COUNT(column) only counts rows where it is not blank.
-- So COUNT(*) - COUNT(column) = number of blanks.
SELECT COUNT(*)                                                  AS total_rows,
       COUNT(*) - COUNT(product)                                 AS no_product,
       COUNT(*) - COUNT(subproduct)                              AS no_subproduct,
       COUNT(*) - COUNT(issue)                                   AS no_issue,
       COUNT(*) - COUNT(subissue)                                AS no_subissue,
       COUNT(*) - COUNT(state)                                   AS no_state,
       COUNT(*) - COUNT(zip_code)                                AS no_zip,
       COUNT(*) - COUNT(tags)                                    AS no_tags,
       COUNT(*) - COUNT(company_response_to_consumer)            AS no_response,
       COUNT(*) - COUNT(timely_response)                         AS no_timely,
       COUNT(*) - COUNT(complaint_id)                            AS no_id
FROM complaints_raw
WHERE company IN ('TD BANK US HOLDING COMPANY', 'BMO BANK NATIONAL ASSOCIATION',
                  'PNC Bank N.A.', 'TRUIST FINANCIAL CORPORATION',
                  'CITIZENS FINANCIAL GROUP, INC.', 'M&T BANK CORPORATION')
  AND date_received >= '2019-01-01';
-- Found: 102,299 rows for our six names since 2019. No blanks in product, issue, response, timely or ID.
-- 14,099 blank sub-issues (some issues have none), 1,334 blank states (we'll label them "Unknown"), 11 blank sub-products.


------------------------------------------------------------
-- FDIC DEPOSITS
------------------------------------------------------------

-- Q14: Year-end deposits per bank, in billions of dollars.
-- report_date ending in '1231' = December 31. TD's two charters are
-- added together here with SUM (the decision from Step 0).
-- deposits are in thousands, so divide by 1,000,000 to get billions.
SELECT bank,
       LEFT(report_date, 4) AS year,
       COUNT(*) AS n_charters,
       ROUND(SUM(CAST(deposits_thousands AS BIGINT)) / 1000000, 1) AS deposits_billions
FROM fdic_raw
WHERE report_date LIKE '%1231'
GROUP BY bank, year
ORDER BY bank, year;
-- Found: Every bank has a year-end value for 2018 to 2025; TD has 2 charters added. Deposits jump when banks merge:
-- Truist 168.5 -> 347.5 (2019), M&T 133.7 -> 166.0 (2022), BMO 142.0 -> 206.6 (2023). No 2026 year-end yet (latest is June 2026).
