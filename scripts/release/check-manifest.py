#!/usr/bin/env python3
"""Every local migration must be in the production ledger snapshot or in the manifest."""
import csv
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
local = {p.name for p in (ROOT / "supabase/migrations").glob("*.sql")}
with open(ROOT / "docs/migration-history-reconciliation-20261224.csv", encoding="utf-8") as f:
    recorded = {r["local_file"] for r in csv.DictReader(f) if r["local_file"] and r["remote_version"]}
rows = [line.split("\t") for line in (ROOT / "scripts/release/manifest.tsv").read_text(encoding="utf-8").splitlines()
        if line and not line.startswith("#")][1:]
errors = []
names = [r[0] for r in rows]
errors += [f"repeated: {n}" for n in sorted({n for n in names if names.count(n) > 1})]
errors += [f"unknown file: {n}" for n in names if n not in local]
errors += [f"already recorded in production: {n}" for n in names if n in recorded]
errors += [f"not classified: {n}" for n in sorted(local - recorded - set(names))]
for row in rows:
    if len(row) != 3 or row[1] not in ("APPLY", "ONCE", "REPEAT", "SKIP") or (row[1] != "APPLY" and len(row[2]) < 10):
        errors.append(f"invalid row: {row[0]}")
if names != sorted(names):
    errors.append("rows must follow file order")
if errors:
    sys.exit("::error::Release manifest is incomplete\n" + "\n".join(errors))
print(f"PASS: manifest covers every pending migration ({sum(r[1] != 'SKIP' for r in rows)} apply, {sum(r[1] == 'SKIP' for r in rows)} skip).")
