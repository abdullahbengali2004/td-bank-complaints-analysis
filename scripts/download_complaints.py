"""
Download the full CFPB Consumer Complaint Database as a CSV.

What it does, in plain English:
1. Downloads complaints.csv.zip (about 370 MB) into data/raw/.
   It saves the file in chunks, so it never has to hold the whole
   file in memory, and prints progress as it goes.
2. Checks that what we got is really a zip file (a blocked or broken
   download can give you a web page instead).
3. Unzips it to data/raw/complaints.csv (a few GB). We never edit this file.
4. Writes data/raw/complaints_download_info.txt with the download date and
   the date CFPB last updated the file, because the database changes every day.

We keep the full file and do the filtering later in DuckDB with SQL.
Only uses the Python standard library, so no installs are needed.
Run from the project root:  python3 scripts/download_complaints.py
"""

import urllib.request
import zipfile
from datetime import date
from pathlib import Path

URL = "https://files.consumerfinance.gov/ccdb/complaints.csv.zip"

# Work out folder paths from this file's location, so the script
# works no matter which folder you run it from
PROJECT_ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = PROJECT_ROOT / "data" / "raw"
ZIP_PATH = RAW_DIR / "complaints.csv.zip"
CSV_PATH = RAW_DIR / "complaints.csv"
INFO_PATH = RAW_DIR / "complaints_download_info.txt"

CHUNK_SIZE = 1024 * 1024  # read 1 MB at a time


def download() -> str:
    """Download the zip in chunks. Returns CFPB's 'last modified' date."""
    print(f"Downloading {URL}")
    with urllib.request.urlopen(URL) as response, open(ZIP_PATH, "wb") as out:
        total_mb = int(response.headers.get("Content-Length", 0)) / 1_000_000
        last_modified = response.headers.get("Last-Modified", "unknown")
        done_mb = 0.0
        while True:
            chunk = response.read(CHUNK_SIZE)
            if not chunk:
                break
            out.write(chunk)
            done_mb += len(chunk) / 1_000_000
            # Print a progress line about every 25 MB
            if int(done_mb) % 25 == 0:
                print(f"  {done_mb:.0f} of {total_mb:.0f} MB", end="\r")
    print(f"  finished: {done_mb:.0f} MB          ")
    return last_modified


def main() -> None:
    RAW_DIR.mkdir(parents=True, exist_ok=True)

    last_modified = download()

    # Check we really got a zip before trying to open it
    if not zipfile.is_zipfile(ZIP_PATH):
        raise SystemExit("The download is not a zip file. Try again later.")

    print("Unzipping (this can take a minute)")
    with zipfile.ZipFile(ZIP_PATH) as zf:
        zf.extractall(RAW_DIR)
    print(f"  {CSV_PATH.name}: {CSV_PATH.stat().st_size / 1_000_000_000:.2f} GB")

    INFO_PATH.write_text(
        f"Downloaded on: {date.today()}\n"
        f"CFPB file last modified: {last_modified}\n"
        f"Source: {URL}\n"
    )
    print("Done.")


if __name__ == "__main__":
    main()
