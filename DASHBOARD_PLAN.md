# Dashboard plan (Tableau Public)

A one-page dashboard that answers: **where should TD's US customer experience team focus first, and how does TD compare with similar banks?**

All numbers on the dashboard come from the 4 CSVs in `data/clean/`, made by `sql/05_export.sql`.

## Layout

Size: **Fixed, 1200 x 900** (Dashboard > Size). A fixed size looks the same for everyone on Tableau Public.

```
+---------------------------------------------------------------------------+
| TITLE: TD Bank US: where complaints come from and how TD compares         |
| Subtitle: the headline finding in one sentence      [Bank] [Year] [Product]|
+------------------+------------------+------------------+------------------+
| KPI 1            | KPI 2            | KPI 3            | KPI 4            |
| TD complaints    | Complaints per   | Timely response  | Relief rate      |
| (2025)           | $1B vs peers     | rate             |                  |
+------------------+------------------+------------------+------------------+
| BAR CHART                           | TREND LINE                          |
| Complaints per $1B deposits,        | TD complaints per month,            |
| by bank                             | by product                          |
|                                     |                                     |
+-------------------------------------+-------------------------------------+
| TOP 10 ISSUES                       | STATE MAP                           |
| (product: issue)                    | Complaints by state                 |
|                                     |                                     |
+-------------------------------------+-------------------------------------+
| Footnote: sources, units, and "complaints are not proof of wrongdoing"    |
+---------------------------------------------------------------------------+
```

Reading order goes top to bottom: the headline, then the 4 key numbers, then "how TD compares" (left) next to "how it changed" (right), then "what" (issues) next to "where" (map).

## Data sources

Connect each CSV as its own data source (Data > New Data Source > Text file):

| Data source | File | Used by |
|---|---|---|
| KPIs | `01_bank_year_kpis.csv` | KPI cards, bar chart |
| Trend | `02_monthly_trend_by_product.csv` | Trend line |
| Issues | `03_issues_by_bank_year.csv` | Top 10 issues |
| States | `04_state_by_bank_year.csv` | Map |

After connecting, check each field's type:
- `year` should be a **discrete dimension** (blue). Right-click > Convert to Discrete if needed.
- `year_month` should be a **date**.
- `state` should be **Geographic Role > State/Province**.

## The 4 KPI cards

Each card is its own sheet using the **KPIs** data source, showing one big number with a short label. Add filters **bank = TD** and **year = 2025** on each card sheet. (Leave them connected to the dashboard's year filter if you want the cards to change with it; see "Filters" below.)

| Card | What to show | How |
|---|---|---|
| 1. TD complaints (2025) | `SUM(n_complaints)` | Drag to Text. Format with a thousands comma. Expected: 5,594 |
| 2. Complaints per $1B vs peers | TD's rate, with peers underneath | Text: `SUM(complaints_per_1b)`, then a second line with `SUM(peers_per_1b)`. Optional calculated field `TD vs peers = SUM([complaints_per_1b]) / SUM([peers_per_1b])` shown as "2.0x peers". Expected: 17.91 vs 8.99 (1.99x) |
| 3. Timely response rate | `SUM(timely_rate_pct)` | Show as "100.0%". Add a small note: "all 6 banks are 99.9 to 100%" so nobody reads too much into it |
| 4. Relief rate | `SUM(relief_rate_pct)` | Show as "27.5%". Note: "2nd highest of 6 banks" |

Why `SUM` is OK here: with one bank and one year selected there is only one row, so SUM just shows that row's value. If the year filter allows several years at once, these cards would add rates together, which is wrong. So make the year filter **single value** (see "Filters").

Expected values above are from `03_analysis.sql`, so you can check your cards are right.

## Bar chart: complaints per $1B deposits, by bank

- Data source: **KPIs**
- Rows: `bank`. Columns: `SUM(complaints_per_1b)`.
- Sort descending (biggest at the top).
- Color: drag `bank_group` to Color. Make **TD a strong color** and **Peer grey**, so TD stands out without a legend.
- Labels: turn on mark labels, 1 decimal.
- Reference line: Analytics pane > Reference Line > `AVG(peers_per_1b)` for TD's row, or simply add a text note "peer rate: 8.99". (The simplest option is fine.)
- Title that states the finding: **"TD gets about 2x the complaints per $1B of its peers (2025)"**
- Tooltip: bank, year, complaints, deposits ($B), complaints per $1B, rank.

## Trend line: TD complaints per month, by product

- Data source: **Trend**
- Filter: `bank` = TD (or connect to the dashboard bank filter).
- Columns: `year_month` as a continuous **MONTH** (green). Rows: `SUM(n_complaints)`.
- Color: product. There are 11 products, which is too many lines. Make a calculated field:

```
// Product group: keep TD's 4 biggest products, put the rest in "Other"
IF [product] IN ("Credit reporting or other personal consumer reports",
                 "Checking or savings account",
                 "Credit card",
                 "Debt collection")
THEN [product]
ELSE "Other"
END
```

- Put `Product group` on Color. Give "Other" a light grey.
- Optional: rename long product names with aliases (right-click > Edit Aliases), e.g. "Credit reporting" instead of the full CFPB name.
- Title: **"TD's growth since 2023 is mostly credit reporting and debt collection"**
- Annotation (right-click a point > Annotate > Point): mark the Dec 2025 debt collection point with "Debt collection wave: peaked Dec 2025, faded by mid-2026". On this chart the point is **147** (all debt collection issues). The 101 in `03_analysis.sql` Q10 is just the one issue that drove the wave, so don't mix the two numbers up.
- Why this title is fair: from 2023 to 2025, TD's complaints rose by 2,150. Credit reporting (+789) and debt collection (+565) are 1,354 of that, or 63%.

## Top 10 issues

- Data source: **Issues**
- Make a calculated field so the same issue in different products stays separate:

```
// Issue label: product and issue together
[product] + ": " + [issue]
```

- Rows: `Issue label`. Columns: `SUM(n_complaints)`. Sort descending.
- Filter: `Issue label` > Top tab > **Top 10 by SUM(n_complaints)**. Then right-click the bank, year and product filters on this sheet and choose **Add to Context**. This makes Tableau apply those filters first and then pick the top 10. (Without context, Top 10 is picked from all banks and years.)
- Labels: show `SUM(n_complaints)`. Optional: add a quick table calculation "Percent of Total" as a second label.
- Title: **"TD's top issues: wrong info on credit reports and account management"**

## State map

- Data source: **States**
- Double-click `state` to make a map. Change the mark type to **Map** (filled map).
- Color: `SUM(n_complaints)`, single-color sequential palette.
- Filter out `state` = Unknown and anything that isn't a US state (military codes like AE/AP, territories) if Tableau flags them as unknown locations (bottom right of the map).
- Tooltip: state, complaints, and the share that are credit products. Optional calculated field:

```
// Share of complaints about credit products
SUM(IF [product] IN ("Credit reporting or other personal consumer reports",
                     "Credit card", "Debt collection")
    THEN [n_complaints] END)
/ SUM([n_complaints])
```

- Title: **"Complaints follow TD's East Coast branches, plus credit customers nationwide"**
- Caption or footnote: "In California, where TD has no branches, only 3.8% of TD complaints are about checking accounts" (from `03_analysis.sql` Q9).

## Filters

Put 3 filters at the top right of the dashboard: **Bank**, **Year**, **Product**.

- **Bank:** single value dropdown, default **TD**.
- **Year:** single value dropdown, default **2025**. The trend line should ignore this filter (it shows all months on purpose). On the trend sheet, remove the year filter or don't apply it to that sheet.
- **Product:** multiple values dropdown, default All. It applies to the trend, issues and map. The KPI file has no product column, so the KPI cards and bar chart don't change with it. Add a small note under the filter: "Product filter applies to the trend, issues and map."

**Making one filter control sheets from different data sources:** because the field names match across the CSVs (`bank`, `year`, `product`), Tableau can link them.
1. Data > Edit Blend Relationships. Check that `bank`, `year` and `product` are linked between the data sources (Tableau usually links matching names automatically).
2. On the filter, click the arrow > Apply to Worksheets > **All Using Related Data Sources**.

If this gets fiddly, a simpler fallback is fine: keep the bank filter fixed to TD on the TD-only sheets, and only make Year and Product interactive.

## Colors and style

- One strong color for TD, grey for everything else. No rainbow charts.
- Titles say the finding, not just the topic ("TD gets about 2x..." instead of "Complaints per $1B").
- Same font everywhere (Tableau's default is fine). No 3D, no pie charts.
- Keep it fair and neutral. Avoid red "bad" colors for TD. This is a customer-experience view to help TD improve.
- Don't use TD's logo or make it look like an official TD document. It is an independent analysis of public data.

## Footnote (bottom of the dashboard)

> Sources: CFPB Consumer Complaint Database (downloaded Nov 18, 2026; data to Nov 17, 2026) and FDIC BankFind (year-end deposits). Rates use full years 2019 to 2025. Deposits are in current US dollars. Complaints are submitted by consumers and are not verified; they are not proof of wrongdoing. Covers TD's US business only (TD Bank, N.A. and TD Bank USA, N.A.).

## Before you publish: check these against `03_analysis.sql`

| On the dashboard (Bank = TD, Year = 2025) | Should show |
|---|---|
| KPI 1, TD complaints | 5,594 |
| KPI 2, complaints per $1B | 17.91 (peers 8.99) |
| KPI 3, timely rate | 100.0% |
| KPI 4, relief rate | 27.5% |
| Bar chart order (2025) | TD, Truist, Citizens, PNC, M&T, BMO |
| Top issue (TD, 2025, all products) | Credit reporting: Incorrect information on your report, 972 |
| Top 3 states on the map (TD, 2025) | NY 893, FL 750, CA 611 |
| Trend line, debt collection, Dec 2025 | 147 |

## After building

1. File > Save to Tableau Public. Copy the link.
2. Take a screenshot of the full dashboard and save it as `images/dashboard.png`.
3. Send me the link. It goes at the top of the README in Step 8.
