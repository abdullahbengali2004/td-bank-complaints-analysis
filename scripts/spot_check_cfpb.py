"""
Spot-check our complaint counts against the CFPB website's own search API.

What it does, in plain English:
1. For a few cases (a bank, a year, sometimes a state or response type),
   asks the CFPB search API how many complaints match.
2. Asks our DuckDB table complaints_clean the same question.
3. Prints both numbers side by side with MATCH or DIFF.

This is an independent check: the API is a different route to the data
than the CSV file we downloaded, so if both agree, our loading and
filtering are very likely right.

Note: the API's date_received_max INCLUDES that day (found in Step 2),
so a year runs from Jan 1 to Dec 31.

Run from the project root, after 02_clean.sql:
    python3 scripts/spot_check_cfpb.py
"""

import json
import urllib.parse
import urllib.request
from pathlib import Path

import duckdb

API = "https://www.consumerfinance.gov/data-research/consumer-complaints/search/api/v1/"
DB_PATH = Path(__file__).resolve().parent.parent / "complaints.duckdb"

# Each check: label, CFPB company names, year, extra API filters, matching SQL filter
CHECKS = [
    ("TD 2019", ["TD BANK US HOLDING COMPANY"], 2019, {}, "bank = 'TD'"),
    ("TD 2025", ["TD BANK US HOLDING COMPANY"], 2025, {}, "bank = 'TD'"),
    ("TD 2025, NY only", ["TD BANK US HOLDING COMPANY"], 2025, {"state": "NY"},
     "bank = 'TD' AND state = 'NY'"),
    ("TD 2025, monetary relief", ["TD BANK US HOLDING COMPANY"], 2025,
     {"company_response": "Closed with monetary relief"},
     "bank = 'TD' AND company_response = 'Closed with monetary relief'"),
    ("PNC 2020 (spike year)", ["PNC Bank N.A."], 2020, {}, "bank = 'PNC'"),
    ("PNC 2021 (with BBVA)", ["PNC Bank N.A.", "BBVA FINANCIAL CORPORATION"], 2021, {},
     "bank = 'PNC'"),
    ("Truist 2019 (with SunTrust and BB&T)",
     ["TRUIST FINANCIAL CORPORATION", "SUNTRUST BANKS, INC.", "BB&T CORPORATION"], 2019, {},
     "bank = 'Truist'"),
    ("BMO 2023 (with Bank of the West)",
     ["BMO BANK NATIONAL ASSOCIATION", "BANK OF THE WEST"], 2023, {}, "bank = 'BMO'"),
]


def api_count(companies, year, extra) -> int:
    # A list of tuples lets us repeat "company=" once per name
    params = [("company", c) for c in companies]
    params += [("date_received_min", f"{year}-01-01"),
               ("date_received_max", f"{year}-12-31"),
               ("size", "0"), ("no_aggs", "true")]
    params += list(extra.items())
    url = API + "?" + urllib.parse.urlencode(params)
    with urllib.request.urlopen(url, timeout=60) as response:
        return json.load(response)["hits"]["total"]["value"]


def main() -> None:
    con = duckdb.connect(str(DB_PATH), read_only=True)
    print(f"{'check':<40} {'ours':>7} {'CFPB API':>9}  result")
    for label, companies, year, extra, sql_filter in CHECKS:
        ours = con.execute(
            f"SELECT COUNT(*) FROM complaints_clean WHERE year = {year} AND {sql_filter}"
        ).fetchall()[0][0]
        theirs = api_count(companies, year, extra)
        result = "MATCH" if ours == theirs else f"DIFF ({theirs - ours:+})"
        print(f"{label:<40} {ours:>7,} {theirs:>9,}  {result}")
    con.close()


if __name__ == "__main__":
    main()
