-- 02_clean.sql
-- Step 3: build the two clean tables the analysis uses.
--   complaints_clean : one row per complaint, our 6 banks, 2019 onward
--   deposits         : one row per bank per year, year-end total deposits
-- Run after 01_explore.sql (which loads the raw tables):
--   python3 scripts/run_sql.py sql/02_clean.sql


------------------------------------------------------------
-- 1. BANK NAME LOOKUP
------------------------------------------------------------
-- Maps each CFPB company name to our short bank name.
-- from_year = first year we count that company's complaints.
-- For banks that were bought, from_year is the first year the buyer's
-- year-end deposits include them (decision logged in AI_LOG.md, Step 2):
--   SunTrust + BB&T -> Truist from 2019 (merged Dec 2019)
--   People's United -> M&T from 2022 (merged April 2022)
--   Bank of the West -> BMO from 2023 (bought Feb 2023)
--   BBVA USA -> PNC from 2021 (bought June 2021)          [added in Step 4]
--   Investors Bank -> Citizens from 2022 (bought April 2022) [added in Step 4]
-- Names were found by searching the data (01_explore.sql, Q5), not guessed.
-- Not included: the 80 HSBC branches Citizens bought in 2022. HSBC kept
-- running in the US under the same name, so its complaints can't be split.
CREATE OR REPLACE TABLE bank_lookup AS
SELECT * FROM (VALUES
    ('TD BANK US HOLDING COMPANY',                  'TD',       2019),
    ('BMO BANK NATIONAL ASSOCIATION',               'BMO',      2019),
    ('BANK OF THE WEST',                            'BMO',      2023),
    ('PNC Bank N.A.',                               'PNC',      2019),
    ('BBVA FINANCIAL CORPORATION',                  'PNC',      2021),
    ('INVESTORS BANK',                              'Citizens', 2022),
    ('TRUIST FINANCIAL CORPORATION',                'Truist',   2019),
    ('SUNTRUST BANKS, INC.',                        'Truist',   2019),
    ('BB&T CORPORATION',                            'Truist',   2019),
    ('CITIZENS FINANCIAL GROUP, INC.',              'Citizens', 2019),
    ('M&T BANK CORPORATION',                        'M&T',      2019),
    ('PEOPLE''S UNITED BANK, NATIONAL ASSOCIATION', 'M&T',      2022)
) AS t(company, bank, from_year);


------------------------------------------------------------
-- 2. COMPLAINTS_CLEAN
------------------------------------------------------------
-- What this does, step by step:
-- a) JOIN keeps only complaints from companies in bank_lookup, and adds the short bank name.
-- b) WHERE keeps 2019 onward, and for bought banks only from their from_year.
-- c) CAST turns text into proper types (numbers, dates).
-- d) CASE fixes product and issue names the CFPB renamed in Aug 2023, so old and
--    new complaints land in the same group. The original names are kept too.
-- e) Blank states become 'Unknown' so they still show up in counts.
CREATE OR REPLACE TABLE complaints_clean AS
SELECT
    CAST(r.complaint_id AS BIGINT)                         AS complaint_id,
    CAST(r.date_received AS DATE)                          AS date_received,
    YEAR(CAST(r.date_received AS DATE))                    AS year,
    MONTH(CAST(r.date_received AS DATE))                   AS month,
    -- first day of the month, handy for monthly trend charts in Tableau
    DATE_TRUNC('month', CAST(r.date_received AS DATE))     AS year_month,
    b.bank,
    r.company                                              AS company_original,

    -- Standard product names (the newer CFPB names).
    -- The old "Credit card or prepaid card" is split using the sub-product.
    -- Old "Credit repair services" moved to "Debt or credit management" in 2023.
    CASE
        WHEN r.product = 'Credit card or prepaid card'
             AND r.subproduct IN ('General-purpose credit card or charge card', 'Store credit card')
            THEN 'Credit card'
        WHEN r.product = 'Credit card or prepaid card'
            THEN 'Prepaid card'
        WHEN r.product = 'Credit reporting, credit repair services, or other personal consumer reports'
             AND r.subproduct = 'Credit repair services'
            THEN 'Debt or credit management'
        WHEN r.product = 'Credit reporting, credit repair services, or other personal consumer reports'
            THEN 'Credit reporting or other personal consumer reports'
        WHEN r.product = 'Payday loan, title loan, or personal loan'
            THEN 'Payday loan, title loan, personal loan, or advance loan'
        ELSE r.product
    END                                                    AS product,
    r.product                                              AS product_original,
    r.subproduct,

    -- The one issue the CFPB renamed in Aug 2023 (found by comparing issue names before and after)
    CASE
        WHEN r.issue = 'Problem with a credit reporting company''s investigation into an existing problem'
            THEN 'Problem with a company''s investigation into an existing problem'
        ELSE r.issue
    END                                                    AS issue,
    r.issue                                                AS issue_original,
    r.subissue,

    COALESCE(r.state, 'Unknown')                           AS state,
    r.submitted_via,
    r.company_response_to_consumer                         AS company_response,
    r.timely_response,
    r.tags
FROM complaints_raw AS r
JOIN bank_lookup AS b
    ON r.company = b.company
WHERE CAST(r.date_received AS DATE) >= DATE '2019-01-01'
  AND YEAR(CAST(r.date_received AS DATE)) >= b.from_year;


------------------------------------------------------------
-- 3. DEPOSITS
------------------------------------------------------------
-- One row per bank per year, using the December 31 report.
-- TD's two charters are added together with SUM (decision from Step 0).
-- Units: FDIC reports thousands of dollars. Dividing by 1,000,000 gives billions.
-- Only 2019 to 2025: 2026 has no year-end report yet (latest is June 30, 2026).
CREATE OR REPLACE TABLE deposits AS
SELECT
    bank,
    CAST(LEFT(report_date, 4) AS INTEGER)                  AS year,
    COUNT(*)                                               AS n_charters,
    SUM(CAST(deposits_thousands AS BIGINT))                AS deposits_thousands,
    SUM(CAST(deposits_thousands AS BIGINT)) / 1000000.0    AS deposits_billions
FROM fdic_raw
WHERE report_date LIKE '%1231'
  AND CAST(LEFT(report_date, 4) AS INTEGER) BETWEEN 2019 AND 2025
GROUP BY bank, year;


------------------------------------------------------------
-- QUICK LOOK (full checks are in 04_validation.sql)
------------------------------------------------------------

-- Q1: Rows per bank per year in complaints_clean.
SELECT bank,
       SUM(CASE WHEN year = 2019 THEN 1 ELSE 0 END) AS y2019,
       SUM(CASE WHEN year = 2020 THEN 1 ELSE 0 END) AS y2020,
       SUM(CASE WHEN year = 2021 THEN 1 ELSE 0 END) AS y2021,
       SUM(CASE WHEN year = 2022 THEN 1 ELSE 0 END) AS y2022,
       SUM(CASE WHEN year = 2023 THEN 1 ELSE 0 END) AS y2023,
       SUM(CASE WHEN year = 2024 THEN 1 ELSE 0 END) AS y2024,
       SUM(CASE WHEN year = 2025 THEN 1 ELSE 0 END) AS y2025,
       SUM(CASE WHEN year = 2026 THEN 1 ELSE 0 END) AS y2026_ytd,
       COUNT(*) AS total
FROM complaints_clean
GROUP BY bank
ORDER BY bank;
-- Found: 105,626 rows. Merged banks add in only from their from_year: Truist 2019 = 1 + 1,272 (SunTrust) + 740 (BB&T) = 2,013,
-- M&T 2022 = 736 + 46 (People's United) = 782, BMO 2023 = 1,026 + 89 (Bank of the West) = 1,115,
-- PNC 2021 = 2,238 + 934 (BBVA) = 3,172, Citizens 2022 = 1,826 + 4 (Investors Bank) = 1,830. TD has the most complaints (29,294).

-- Q2: Products after standardizing (should be no old 2019-2023 names left).
SELECT product, COUNT(*) AS n_complaints, MIN(year) AS first_year, MAX(year) AS last_year
FROM complaints_clean
GROUP BY product
ORDER BY n_complaints DESC;
-- Found: 11 products, every one now runs 2019 to 2026, so no fake breaks in 2023. Old names are gone.

-- Q3: The deposits table.
SELECT bank, year, n_charters, ROUND(deposits_billions, 1) AS deposits_billions
FROM deposits
ORDER BY bank, year;
-- Found: 42 rows = 6 banks x 7 years. TD has 2 charters each year, the rest have 1. Same values as 01_explore.sql Q14.
