"""
Run a .sql file against our DuckDB database and print each result.

What it does, in plain English:
1. Opens (or creates) the database file complaints.duckdb in the project root.
2. Splits the .sql file into separate statements.
3. Runs them one by one. For each query that returns rows, it prints
   the query's label (the "-- Q..." comment line above it) and the result.

Usage, from the project root:
    python3 scripts/run_sql.py sql/01_explore.sql
"""

import os
import sys
from pathlib import Path

import duckdb

PROJECT_ROOT = Path(__file__).resolve().parent.parent
DB_PATH = PROJECT_ROOT / "complaints.duckdb"
MAX_ROWS = 60  # don't flood the screen with huge results


def label_for(sql_text: str, statement_sql: str, start: int) -> tuple:
    """Find the '-- Q...' comment written just above this statement.

    Searches from `start` (where the previous statement ended), so two
    queries that begin with the same line don't get mixed up.
    Returns (label, position to search from next time).
    """
    first_line = statement_sql.strip().splitlines()[0].strip()
    pos = sql_text.find(first_line, start)
    if pos == -1:
        return first_line[:80], start
    before = sql_text[:pos].splitlines()
    for line in reversed(before):
        if line.startswith("-- Q"):
            return line[3:], pos + len(first_line)
    return first_line[:80], pos + len(first_line)


def print_table(columns, rows) -> None:
    shown = rows[:MAX_ROWS]
    # Add thousands commas to counts (19,225,276), but not to years (2019)
    no_commas = [("year" in c.lower()) for c in columns]
    cells = [[("" if v is None
               else f"{v:,}" if isinstance(v, int) and not no_commas[i]
               else str(v)) for i, v in enumerate(r)] for r in shown]
    widths = [max([len(c)] + [len(r[i]) for r in cells]) for i, c in enumerate(columns)]
    widths = [min(w, 70) for w in widths]
    print("  " + " | ".join(c.ljust(w) for c, w in zip(columns, widths)))
    print("  " + "-+-".join("-" * w for w in widths))
    for r in cells:
        print("  " + " | ".join(v[:w].ljust(w) for v, w in zip(r, widths)))
    if len(rows) > MAX_ROWS:
        print(f"  ... {len(rows) - MAX_ROWS} more rows")


def main() -> None:
    sql_path = Path(sys.argv[1]).resolve()
    sql_text = sql_path.read_text()

    # Work from the project root so paths like 'data/raw/...' (reading)
    # and 'data/clean/...' (writing CSVs) always point to the right place
    os.chdir(PROJECT_ROOT)
    con = duckdb.connect(str(DB_PATH))
    con.execute(f"SET file_search_path = '{PROJECT_ROOT}'")

    search_from = 0
    for statement in con.extract_statements(sql_text):
        label, search_from = label_for(sql_text, statement.query, search_from)
        result = con.execute(statement.query)
        if result.description is None:
            continue  # statements like CREATE TABLE return nothing to show
        columns = [d[0] for d in result.description]
        rows = result.fetchall()
        if columns == ["Count"]:  # what CREATE TABLE ... AS reports
            continue
        print(f"\n== {label}")
        print_table(columns, rows)

    con.close()


if __name__ == "__main__":
    main()
