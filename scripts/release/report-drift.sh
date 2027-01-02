#!/usr/bin/env bash
# Compare a copy of production with what its recorded history should have produced.
#   report-drift.sh <copy database> <new database to build the expected schema in>
# Informative: never fails on a difference. Logs are public, so the text printed is
# only ever the repository's; what exists only in production appears as a name or hash.
# Uses PG* variables; local databases only.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
copy="${1:?copy database}"; expected="${2:?database to create}"
[[ "${PGHOST:?}" == localhost || "$PGHOST" == 127.0.0.1 ]] || { echo "Refusing to run outside a local database." >&2; exit 1; }
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
psql -q -v ON_ERROR_STOP=1 -d "$copy" -c "create database $expected template template0"
( export PGDATABASE="$expected"
  bash scripts/release/build-production-rehearsal.sh
  bash scripts/release/simulate-manual-reconciliation.sh ) > "$work/build" 2>&1 || { tail -5 "$work/build" >&2; echo "::warning::The expected schema could not be built." >&2; exit 0; }
query="select coalesce(json_agg(json_build_object('kind',kind,'name',name,'body',body)),'[]') from (
  select 'function' as kind,p.oid::regprocedure::text as name,p.prosrc as body from pg_proc p where p.pronamespace in ('public'::regnamespace,'private'::regnamespace) and p.prokind='f'
    and not exists(select 1 from pg_depend d where d.objid=p.oid and d.deptype='e')
  union all select 'policy',tablename||' '||policyname,concat_ws(' | ',permissive,roles::text,cmd,qual,with_check) from pg_policies where schemaname='public'
  union all select 'constraint',c.conrelid::regclass||' '||c.conname,pg_get_constraintdef(c.oid) from pg_constraint c where c.connamespace='public'::regnamespace
  union all select 'trigger',t.tgrelid::regclass||' '||t.tgname,pg_get_triggerdef(t.oid) from pg_trigger t join pg_class c on c.oid=t.tgrelid where not t.tgisinternal and c.relnamespace='public'::regnamespace
  union all select 'column',a.attrelid::regclass||'.'||a.attname,format_type(a.atttypid,a.atttypmod)||' '||a.attnotnull from pg_attribute a join pg_class c on c.oid=a.attrelid where c.relnamespace='public'::regnamespace and c.relkind='r' and a.attnum>0 and not a.attisdropped
) x"
psql -v ON_ERROR_STOP=1 -d "$expected" -Atc "$query" > "$work/expected.json"
psql -v ON_ERROR_STOP=1 -d "$copy" -Atc "$query" > "$work/copy.json"
python3 - "$work/expected.json" "$work/copy.json" <<'PY'
import hashlib, json, re, sys
def load(path):
    return {(r["kind"], r["name"]): r["body"] or "" for r in json.load(open(path, encoding="utf-8"))}
def plain(text):
    return re.sub(r"\s+", "", re.sub(r"--[^\n]*", "", text)).lower()
def digest(text):
    return hashlib.md5(text.encode()).hexdigest()[:10]
expected, copy = load(sys.argv[1]), load(sys.argv[2])
spacing = []
for key in sorted(expected.keys() | copy.keys()):
    label = " ".join(key)
    if key not in copy:
        print("DRIFT missing in production:", label)
    elif key not in expected:
        print("DRIFT only in production:", label)
    elif expected[key] != copy[key]:
        if plain(expected[key]) == plain(copy[key]):
            spacing.append(label)
            continue
        ours = [s for s in expected[key].split(";") if plain(s)]
        theirs = [s for s in copy[key].split(";") if plain(s)]
        known, real = {plain(s) for s in ours}, {plain(s) for s in theirs}
        print(f"DRIFT differs: {label} (hash {digest(plain(copy[key]))}, {len(theirs)} statements, repository {len(ours)})")
        for i, s in enumerate(ours, 1):
            if plain(s) not in real:
                print(f"    repository statement {i} absent:", " ".join(s.split())[:400])
        for i, s in enumerate(theirs, 1):
            if plain(s) not in known:
                print(f"    production statement {i} unknown: hash {digest(plain(s))}, {len(plain(s))} characters")
for label in spacing:
    print("DRIFT spacing only:", label)
print(f"PASS: compared {len(expected)} expected objects with {len(copy)} in production.")
PY
