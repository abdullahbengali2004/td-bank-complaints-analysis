"""
Get total deposits for each bank from the FDIC BankFind API.

What it does, in plain English:
1. Asks the FDIC API for every quarterly report from Dec 2018 onward
   for the 7 bank charters in our study (TD has 2 charters, the rest have 1).
2. Saves one row per charter per quarter to data/raw/fdic_deposits.csv.
3. Prints a quick check: how many quarters we got for each charter.

We keep every quarter here, untouched. Picking year-end values and adding
TD's two charters together happens later in SQL (02_clean.sql), so those
decisions are visible and easy to check.

Notes:
- DEP is total deposits in THOUSANDS of dollars (FDIC's unit).
- CERT is the FDIC's ID number for a bank charter. We found these by
  searching the FDIC API by name in Step 0 (see AI_LOG.md). IDs don't change
  when a bank renames itself (for example BMO Harris Bank became BMO Bank).

Only uses the Python standard library, so no installs are needed.
Run from the project root:  python3 scripts/get_fdic_deposits.py
"""

import csv
import json
import urllib.parse
import urllib.request
from collections import Counter
from datetime import date
from pathlib import Path

# FDIC charter ID -> the short bank name we use in this project.
# The bank names must match the ones we give CFPB companies in 02_clean.sql.
CHARTERS = {
    18409: "TD",        # TD Bank, National Association
    33947: "TD",        # TD Bank USA, National Association (store cards)
    16571: "BMO",       # BMO Bank National Association
    6384: "PNC",        # PNC Bank, National Association
    9846: "Truist",     # Truist Bank
    57957: "Citizens",  # Citizens Bank, National Association
    588: "M&T",         # Manufacturers and Traders Trust Company
}

API_URL = "https://api.fdic.gov/banks/financials"
START_DATE = "20181231"  # Dec 2018, so we have a starting point for 2019 growth

PROJECT_ROOT = Path(__file__).resolve().parent.parent
OUT_PATH = PROJECT_ROOT / "data" / "raw" / "fdic_deposits.csv"


def fetch_rows() -> list:
    # Build the filter, for example: CERT:(18409 OR 33947 ...) AND REPDTE:[20181231 TO 20991231]
    cert_list = " OR ".join(str(c) for c in CHARTERS)
    params = {
        "filters": f"CERT:({cert_list}) AND REPDTE:[{START_DATE} TO 20991231]",
        "fields": "CERT,NAME,REPDTE,DEP",
        "sort_by": "REPDTE",
        "sort_order": "ASC",
        "limit": 10000,  # far more than we need (about 30 quarters x 7 charters)
        "format": "json",
    }
    url = f"{API_URL}?{urllib.parse.urlencode(params)}"
    with urllib.request.urlopen(url) as response:
        result = json.load(response)

    rows = [item["data"] for item in result["data"]]
    # Safety check: did the API give us everything it says exists?
    if len(rows) != result["meta"]["total"]:
        raise SystemExit("Got fewer rows than the API reported. Raise the limit.")
    return rows


def main() -> None:
    rows = fetch_rows()

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    with open(OUT_PATH, "w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["bank", "cert", "fdic_name", "report_date", "deposits_thousands"])
        for r in rows:
            writer.writerow([CHARTERS[r["CERT"]], r["CERT"], r["NAME"], r["REPDTE"], r["DEP"]])

    print(f"Saved {len(rows)} rows to {OUT_PATH.relative_to(PROJECT_ROOT)} on {date.today()}")
    print(f"Dates: {rows[0]['REPDTE']} to {rows[-1]['REPDTE']}")
    print("Quarters per charter:")
    for cert, n in sorted(Counter(r["CERT"] for r in rows).items()):
        print(f"  {CHARTERS[cert]:<9} CERT {cert:<6} {n}")


if __name__ == "__main__":
    main()
