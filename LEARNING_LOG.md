# Learning log

Short notes on concepts I learned during this project.

## .gitignore
A file that tells git which files not to track. We ignore the raw CFPB and FDIC downloads and the database because they are big and anyone can rebuild them with our scripts. That keeps the repo small but still reproducible.

## Checking downloads
A blocked or broken download can also "succeed" but give you a web page instead of the file, so the script checks that what it saved is really a zip before using it.

## Downloading big files in chunks
Instead of loading a 370 MB file into memory at once, the script reads 1 MB at a time and writes each piece to disk. Memory use stays small no matter how big the file is.

## FDIC CERT numbers
The FDIC gives each bank charter a permanent ID called a CERT. Names change (BMO Harris Bank became BMO Bank) but the CERT stays the same, so it is a safer key to use than a name.

## Raw data vs. cleaning decisions
The FDIC script saves every quarter exactly as the API gives it. Choices like "use the December number for each year" and "add TD's two charters" happen later in SQL, so anyone can see and check them.

## SSL certificate errors
HTTPS sites prove who they are with a certificate, and Python needs a list of trusted certificates to check it. Python from python.org on a Mac needs its "Install Certificates" step first. The fix is to install the certificates, never to turn off the check.

## DuckDB
A database that runs inside Python with no server, and can run SQL directly on a CSV file without loading it first. It counted 19 million rows in a 5.8 GB file in about 2 seconds, because it reads many parts of the file at once.

## COUNT(*) vs COUNT(column)
`COUNT(*)` counts every row. `COUNT(column)` only counts rows where that column is not blank (NULL). So `COUNT(*) - COUNT(column)` is a quick way to count missing values.

## COUNT(*) FILTER (WHERE ...)
Counts only the rows that pass the condition, inside a normal GROUP BY. It lets you make one column per year (a small pivot table) without writing a separate query for each year.

## ILIKE and wildcards
`ILIKE` is like `LIKE` but ignores upper and lower case. `%` means "any text here", so `'%TD BANK%'` matches any company name containing "TD BANK".

## UNION ALL
Stacks the results of two queries on top of each other. The queries must have the same number of columns. `UNION ALL` keeps every row; plain `UNION` also removes duplicates.

## Why mergers matter for counting
When banks merge, old complaints stay under the old name. If we only search the new name, the bank looks like it had almost no complaints before the merger. Deposits change the same way, so we must match complaint names to the deposits that include them.

## JOIN with a lookup table
`bank_lookup` is a small table we typed in with `VALUES`. Joining the complaints to it does two jobs at once: it keeps only the companies in the lookup (an inner JOIN drops rows with no match), and it adds the short bank name to each row.

## CASE WHEN
SQL's version of if / else. It checks each condition from top to bottom and uses the first one that is true. We used it to change old product names into new ones, and to split "Credit card or prepaid card" using the sub-product.

## Counting with SUM(CASE WHEN ... THEN 1 ELSE 0 END)
Turns each row into a 1 (matches) or 0 (doesn't), so adding them up counts only the matching rows. It does the same job as `COUNT(*) FILTER (WHERE ...)`, but works in almost every database (SQL Server, BigQuery, Snowflake), so it's the version I use in `03_analysis.sql`.

## CAST and data types
The raw data is all text. `CAST(x AS DATE)` and `CAST(x AS BIGINT)` turn text into real dates and numbers, so we can do date math and sort correctly. If any value can't be converted, the query fails, which is a free quality check.

## COALESCE
Returns the first value that is not blank. `COALESCE(state, 'Unknown')` keeps the state if there is one, and uses "Unknown" if it is blank.

## Keeping the original next to the cleaned value
We kept `product_original` and `issue_original` next to the cleaned columns. If someone asks "what did the CFPB actually say?", we can show them, and we can check our mapping later.

## LEFT JOIN to find missing matches
A LEFT JOIN keeps every row from the left table, even with no match on the right. When there is no match, the right side's columns are blank (NULL). So `LEFT JOIN ... WHERE right.column IS NULL` finds rows that are missing a partner, for example a bank-year with no deposits row.

## LAG() (first look)
`LAG(x) OVER (PARTITION BY bank ORDER BY year)` gives last year's value of x for the same bank. We used it to find big jumps in deposits. PARTITION BY bank restarts the "previous row" for each bank, so TD's 2019 never looks at another bank's 2025.

## Checking against an independent source
Matching our counts with the CFPB website's own search proves more than checking our tables against themselves. If the download, loading or filtering had a bug, the two numbers would differ.

## PASS / FAIL columns
Writing checks so they print PASS or FAIL (with CASE WHEN) makes problems easy to spot when re-running everything later, instead of reading every number by eye.

## CTE (WITH ... AS)
A named temporary result you build first and then query, like a mini table that only exists for one query. It splits a hard query into readable steps, for example "count per bank per year" first, then "add last year's count".

## Window functions: LAG and RANK
Window functions look at other rows without collapsing them like GROUP BY does. `LAG(x) OVER (PARTITION BY bank ORDER BY year)` gets last year's value for the same bank. `RANK() OVER (PARTITION BY product ORDER BY rate DESC)` ranks banks 1, 2, 3 within each product separately.

## Share of total with SUM() OVER ()
`SUM(n) OVER ()` adds up the whole column but keeps every row, so `n / SUM(n) OVER ()` gives each row's share of the total in one step.

## Normalizing (complaints per $1 billion)
Big banks get more complaints just because they have more customers. Dividing complaints by deposits (in $ billions) puts every bank on the same scale, so we compare service, not size.

## Pooled rate vs average of rates
Peer rate = all peers' complaints / all peers' deposits. That weights each bank by its size. A plain average of the 5 banks' rates would let a small bank count as much as a huge one.

## Spike vs steady growth
A yearly total can't tell a one-time spike from steady growth. Looking month by month (Q10) shows the shape: TD's debt collection jump rose and then faded, which points to a one-off cause.

## Watch out for column name clashes
If you name a new column the same as an existing column, `GROUP BY` may use the existing one. Use unique names (like `month_label`).

## Long format for dashboards
Tableau works best with "long" data: one row per bank, year, product (and so on), with a single number column. "Wide" data (one column per year) is easier to read by eye but harder to filter and chart.

## COPY ... TO
DuckDB's way to save a query result as a file: `COPY (SELECT ...) TO 'file.csv' (HEADER)`. Keeping the export in SQL means the CSVs can be re-made exactly by re-running one file.

## Reading the output back to check it
After writing a file, read it back and compare its totals with the source table. It catches problems like missing rows or a wrong filter in the export itself.

## Breaking ties in ORDER BY
If two rows have the same value in the sort column (like two states with 851 complaints), SQL can return them in either order, and the order can change between runs. Adding another column to `ORDER BY` (like `state`) fixes the order, so rerunning gives exactly the same output.
