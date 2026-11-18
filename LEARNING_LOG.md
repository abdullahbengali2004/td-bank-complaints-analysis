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
