# What Are TD's US Customers Complaining About?

An analysis of 19.2 million US consumer complaints to find where TD Bank US should focus to reduce complaints, and how it compares with similar banks once you adjust for size.

[![TD complaints dashboard (click to open the interactive version on Tableau Public)](images/dashboard.png)](https://public.tableau.com/app/profile/abdullah.bengali/viz/TDBankUSCustomerComplaintsvsPeers/Dashboard2)

## Why I did this

I'm moving into data analytics because I like turning messy information into clear answers that someone can actually act on. For my first project, I wanted to start with a simpler question: benchmarking where the pain points are, rather than trying to solve a whole problem outright. Something I was curious about was how banks deal with customer service issues. That led me to TD, whose US bank shows up in the CFPB's public complaint database. I used that data to compare TD with similar banks, find where complaints happen most, and point out the areas TD could focus on first.

## The short answer

In 2025, TD received 17.91 complaints per $1 billion in deposits. Its peers combined received 8.99, so TD's rate was about double, and the highest of the 6 banks I looked at. Most of the gap comes from credit products (credit reports, credit cards and debt collection), not from branches or checking accounts. TD actually handles complaints well once they come in, so the real opportunity is reducing how many come in.

If I were on TD's customer experience team, I would look at these first:
1. **Credit reporting accuracy.** "Incorrect information on your report" was TD's #1 issue in 2025, with 972 complaints (up from 566 in 2024).
2. **Credit cards, especially store cards.** TD had 3.81 card complaints per $1B of deposits. The next highest bank had 0.92.
3. **Debt collection.** Complaints that collectors threatened to damage people's credit rose sharply in late 2025, peaked at 101 in December 2025, then dropped off in mid-2026. Finding out what changed would help stop it happening again.

Complaints aren't proof that a bank did anything wrong (more on this in [Limitations](#limitations)), but they do show where customers are having a bad experience.

## The questions I wanted to answer

1. How does TD compare with similar banks once you adjust for size?
2. Which products and issues drive TD's complaints?
3. How well does TD respond to complaints?
4. Where do TD's complaints come from?
5. Is anything changing quickly that TD should look at now?

## Data and tools

- **[CFPB Consumer Complaint Database](https://www.consumerfinance.gov/data-research/consumer-complaints/).** Every complaint sent to the US Consumer Financial Protection Bureau: product, issue, state, the company's response and more. 19,225,276 rows (5.8 GB), downloaded on 2026-11-18. The CFPB stopped publishing the written complaint stories in 2026, so I used the Issue and Sub-issue fields instead.
- **[FDIC BankFind](https://banks.data.fdic.gov/).** Each bank's year-end deposits, which I used to adjust for size.
- **Banks:** TD Bank US, plus BMO (US), PNC, Truist, Citizens and M&T, which are all similar regional banks. Years 2019 to 2025.
- **Tools:**
  - **DuckDB** to run SQL directly on the 5.8 GB file
  - **DBeaver** to look at the tables and run queries
  - **Python** to download the data
  - **Tableau Public** for the dashboard
  - **Git** for version control

## The analysis

All queries are in [`sql/03_analysis.sql`](sql/03_analysis.sql). Below are the main ones, some shortened to fit.

### 1. How does TD compare once you adjust for size?

Bigger banks have more customers, so they get more complaints. Comparing raw counts would make big banks look bad just for being big. So I divided each bank's complaints by its deposits in billions of dollars.

```sql
WITH yearly AS (
    SELECT bank, year, COUNT(*) AS n_complaints
    FROM complaints_clean
    WHERE year BETWEEN 2019 AND 2025
    GROUP BY bank, year
)
SELECT y.bank,
       y.year,
       ROUND(y.n_complaints / d.deposits_billions, 2) AS complaints_per_1b,
       RANK() OVER (PARTITION BY y.year
                    ORDER BY y.n_complaints / d.deposits_billions DESC) AS rank_in_year
FROM yearly AS y
JOIN deposits AS d
    ON y.bank = d.bank AND y.year = d.year
ORDER BY y.year, rank_in_year;
```

![Complaints per $1B by bank](images/bar_per_1b.png)

| | 2019 | 2020 | 2021 | 2022 | 2023 | 2024 | 2025 |
|---|---|---|---|---|---|---|---|
| TD, complaints per $1B | 6.54 | 6.50 | 8.26 | 8.99 | 10.30 | 12.38 | 17.91 |
| Peers combined | 5.46 | 6.52 | 5.98 | 6.84 | 7.12 | 7.67 | 8.99 |
| TD vs peers | 1.20x | 1.00x | 1.38x | 1.31x | 1.45x | 1.62x | 1.99x |

- TD was about level with its peers in 2020, but the gap grew every year from 2022 to 2025.
- Both sides of the ratio moved against TD. From 2021 to 2025, its complaints rose from 3,276 to 5,594 while its deposits fell from $396.7B to $312.3B.
- Truist (12.54) and Citizens (10.83) were next. BMO was the lowest at 6.23.

### 2. What is driving TD's complaints?

In 2025, four products made up 90.8% of TD's complaints: credit reporting (32.8%), checking and savings (23.1%), credit cards (21.3%) and debt collection (13.6%). To see which of these are actually unusual for a bank of TD's size, I ranked the 6 banks within each product. `PARTITION BY product` restarts the ranking for each product.

```sql
SELECT b.product,
       b.bank,
       ROUND(b.n_complaints / b.deposits_billions, 2) AS complaints_per_1b,
       RANK() OVER (PARTITION BY b.product
                    ORDER BY b.n_complaints / b.deposits_billions DESC) AS rank_in_product
FROM by_product AS b
JOIN big_products AS p ON b.product = p.product
ORDER BY b.product, rank_in_product;
```

| Product (2025) | TD per $1B | TD's rank of 6 | Next highest bank |
|---|---|---|---|
| Credit reporting | 5.87 | 1st | 3.71 (Truist) |
| Credit card | 3.81 | 1st | 0.92 (BMO) |
| Debt collection | 2.44 | 1st | 0.95 (Truist) |
| Checking or savings | 4.13 | 3rd | |
| Mortgage | 0.32 | 5th | |

![TD's top issues](images/top_issues.png)

- TD ranks worst in all three credit products, but it's in the middle for checking accounts and near the bottom for mortgages. So the problem looks like TD's credit business, not its branches.
- One reason may be that TD issues store credit cards for other retailers, which most of these peers don't. That gives TD a lot of card customers that its deposits don't capture.
- The top single issue was credit reporting "Incorrect information on your report" (972 complaints, 17.4% of TD's total).

### 3. How well does TD respond?

The CFPB records whether a bank responded on time, and how each complaint ended. "Relief" means the customer got money back or another fix, rather than just an explanation. I used `CASE WHEN` to mark each complaint with a 1 or 0, then added them up to get the rates. Complaints still "In progress" are left out, since they don't have an outcome yet.

```sql
WITH flags AS (
    SELECT bank,
           year,
           CASE WHEN company_response = 'Closed with monetary relief' THEN 1 ELSE 0 END     AS is_monetary,
           CASE WHEN company_response = 'Closed with non-monetary relief' THEN 1 ELSE 0 END AS is_non_monetary,
           CASE WHEN company_response <> 'In progress' THEN 1 ELSE 0 END                  AS is_closed
    FROM complaints_clean
    WHERE year BETWEEN 2019 AND 2025
)
SELECT bank,
       ROUND(100.0 * (SUM(is_monetary) + SUM(is_non_monetary)) / SUM(is_closed), 1) AS relief_rate_2025
FROM flags
WHERE year = 2025
GROUP BY bank
ORDER BY relief_rate_2025 DESC;
```

| Bank | On time 2025 | Relief 2025 | Relief 2019 to 2025 |
|---|---|---|---|
| BMO | 100.0% | 27.8% | 27.0% |
| **TD** | 100.0% | 27.5% | 34.5% |
| Citizens | 100.0% | 17.2% | 15.4% |
| M&T | 100.0% | 14.4% | 21.6% |
| Truist | 99.9% | 9.0% | 11.2% |
| PNC | 100.0% | 6.3% | 11.2% |

- Every bank responds on time almost all the time, so that doesn't separate them.
- TD gives relief more often than most, and had the highest rate across 2019 to 2025.
- TD seems to fix a lot of complaints once they're filed. The issue is how many get filed in the first place.

### 4. Where do the complaints come from?

![TD complaints by state](images/map.png)

New York, Florida and New Jersey had the most TD complaints from 2019 to 2025, which makes sense because that's where TD's branches are. But California came 4th (2,282 complaints) even though TD has no branches there. So I compared what Californians complain about with New Yorkers. First I counted each state's total TD complaints, then I divided each product's count by that total.

```sql
WITH td AS (
    SELECT product, state
    FROM complaints_clean
    WHERE bank = 'TD' AND year BETWEEN 2019 AND 2025
),
state_totals AS (
    SELECT SUM(CASE WHEN state = 'CA' THEN 1 ELSE 0 END) AS ca_total,
           SUM(CASE WHEN state = 'NY' THEN 1 ELSE 0 END) AS ny_total
    FROM td
)
SELECT td.product,
       ROUND(100.0 * SUM(CASE WHEN td.state = 'CA' THEN 1 ELSE 0 END) / s.ca_total, 1) AS ca_pct,
       ROUND(100.0 * SUM(CASE WHEN td.state = 'NY' THEN 1 ELSE 0 END) / s.ny_total, 1) AS ny_pct
FROM td
CROSS JOIN state_totals AS s
GROUP BY td.product, s.ca_total, s.ny_total
ORDER BY ca_pct DESC;
```

| Product | California | New York |
|---|---|---|
| Credit reporting | 44.4% | 17.9% |
| Credit card | 28.3% | 21.0% |
| Debt collection | 17.1% | 5.1% |
| Checking or savings | 3.8% | 44.4% |

Only 3.8% of California complaints are about bank accounts. Almost 90% are about credit products, which fits with store card customers who never visit a TD branch.

### 5. Is anything changing quickly?

Debt collection complaints about collectors who "took or threatened to take negative or legal action" went from 38 in 2024 to 305 in 2025. I counted them by month to see whether this was steady growth or a one-time spike.

```sql
SELECT strftime(year_month, '%Y-%m') AS month_label,
       COUNT(*) AS n_complaints
FROM complaints_clean
WHERE bank = 'TD'
  AND issue = 'Took or threatened to take negative or legal action'
  AND year >= 2024
GROUP BY year_month
ORDER BY year_month;
```

![TD complaints by product over time](images/trend.png)

The chart shows all of TD's complaints by product each quarter. The orange debt collection line shows the same wave.

- It was a wave. There were 1 to 8 complaints a month in 2024, then numbers rose from mid-2025 to a peak of 101 in December 2025. They stayed at 33 to 59 a month until June 2026, then dropped to 3 to 14 a month from July 2026.
- Almost all of them were about the same thing: being told their credit would be damaged.
- A pattern like this usually points to a specific change, like a new collection letter or process. TD would need its own records to find out.

## Decisions I had to make

- **Bank mergers.** Several banks bought other banks during these years: SunTrust and BB&T became Truist, Bank of the West joined BMO, People's United joined M&T, BBVA USA joined PNC, and Investors joined Citizens. I counted the bought bank's complaints under the buyer starting from the first year the buyer's deposits included it. That way the complaints and the deposits always cover the same bank.
- **Pooled peer rate.** For "peers combined", I added up all 5 peers' complaints and divided by all 5 peers' deposits (8.99), instead of averaging their 5 rates (8.67). Otherwise BMO would count as much as PNC, which is more than twice its size.
- **Deposits as the size measure.** Number of customers would be better, but banks don't publish it. Deposits are public for every bank and every year.
- **Checking my work.** Before the analysis I ran validation checks in [`sql/04_validation.sql`](sql/04_validation.sql):
  - The row counts add up at each filtering step (19,225,276 down to 105,626).
  - There are no duplicate complaint IDs.
  - Every bank-year has deposits.
  - 8 of 8 counts I checked against the CFPB's own website matched exactly.

## Limitations

- **Complaints are not proof of wrongdoing.** Consumers report them themselves, and the CFPB doesn't verify them. A complaint shows someone had a bad experience, not that the bank broke a rule.
- **US only.** This covers TD's US business (TD Bank, N.A. and TD Bank USA, N.A.), not TD in Canada.
- **Deposits undercount credit customers.** Credit cards aren't deposit products, so TD's store card business probably makes its rate look higher than it would by customer count.
- **Banks record their responses differently.** For example, Citizens reports 0.0% non-monetary relief, so compare relief rates carefully.
- **HSBC branches.** Citizens bought 80 HSBC branches in 2022, but those complaints can't be separated from HSBC's, so they're not included.
- **The data changes daily.** A newer download may give slightly different numbers.

## How I used AI

I worked through the SQL with Claude Code. I decided which questions to answer and what data I needed, and Claude drafted the queries and Python scripts. I ran queries myself in DBeaver, checked the results, and asked for changes when something looked wrong or more complicated than it needed to be. For example, I had all the queries rewritten with `CASE WHEN`, which I find easier to read and which works in most databases. I also used Claude to teach me the SQL I hadn't used before (CTEs, `LAG()`, `RANK()` and `CASE WHEN` counting), so I could understand and explain each query instead of just copying it. Checking every step is how I caught mistakes, like the first company search missing banks that had merged into Truist and BMO, which made Truist show only 1 complaint in 2019.

## What I learned

This was my first full project using SQL, and my first time working with a dataset this big (19.2 million rows), so it was a huge learning curve. I had to learn new tools along the way: DuckDB to run SQL on a file too big for Excel, DBeaver to look at the tables and run queries myself, and Tableau to turn the results into an actual dashboard instead of just tables. I also picked up a lot of SQL I hadn't used before, like CTEs, `LAG()` and `RANK() OVER (PARTITION BY ...)`, and learned when to use each one to get exactly the data I needed. The biggest lesson was that raw numbers can be misleading. TD and Truist had similar complaint counts in 2025, but once I adjusted for size, TD's rate was much higher.

Going forward, I want to get more comfortable with other tools used for projects like this, especially BigQuery, which I first used in a course. I'm looking forward to using it in future projects.

## How to run it

You need Python 3 with `duckdb` installed. From the project folder:

```bash
python3 scripts/download_complaints.py      # CFPB file, about 370 MB zipped
python3 scripts/get_fdic_deposits.py        # FDIC deposits
python3 scripts/run_sql.py sql/01_explore.sql
python3 scripts/run_sql.py sql/02_clean.sql
python3 scripts/run_sql.py sql/04_validation.sql
python3 scripts/run_sql.py sql/03_analysis.sql
python3 scripts/run_sql.py sql/05_export.sql    # writes the dashboard CSVs to data/clean/
python3 scripts/spot_check_cfpb.py           # optional: compares a few counts with the CFPB website
```

| Folder | What's in it |
|---|---|
| `scripts/` | Python scripts to download data, run SQL files and spot-check against the CFPB website |
| `sql/` | Explore, clean, validate, analyze and export (run in the order shown above) |
| `data/clean/` | The 4 CSVs the dashboard uses |
| `images/` | Dashboard and chart screenshots |
