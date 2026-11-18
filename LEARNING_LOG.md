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
