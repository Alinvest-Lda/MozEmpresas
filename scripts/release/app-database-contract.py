#!/usr/bin/env python3
"""Print a read-only SQL gate: every table and RPC used by the application must exist.

RPC calls written with an object literal are also checked by argument name, the
way PostgREST resolves them. Usage: app-database-contract.py | psql -v ON_ERROR_STOP=1
"""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCES = [p for d in ("app", "lib", "components", "supabase/functions")
           for p in sorted((ROOT / d).rglob("*.ts*"))
           if ".test." not in p.name and "/tests/" not in str(p)]


def closing(text: str, start: int, pair: str) -> int:
    depth, i, quote = 0, start, ""
    while i < len(text):
        c = text[i]
        if quote:
            if c == "\\":
                i += 1
            elif c == quote:
                quote = ""
        elif c in "\"'`":
            quote = c
        elif c == pair[0]:
            depth += 1
        elif c == pair[1]:
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise ValueError("unbalanced call")


def object_keys(body: str):
    """Top-level keys, or None when the literal cannot be read statically."""
    keys, depth, quote, part, parts = [], 0, "", "", []
    for i, c in enumerate(body):
        if quote:
            quote = "" if c == quote and body[i - 1] != "\\" else quote
        elif c in "\"'`":
            quote = c
        elif c in "({[":
            depth += 1
        elif c in ")}]":
            depth -= 1
        if c == "," and not depth and not quote:
            parts.append(part)
            part = ""
        else:
            part += c
    for item in (p.strip() for p in [*parts, part]):
        if not item:
            continue
        match = re.match(r"[\"']?(\w+)[\"']?\s*(?::|$)", item)
        if not match:
            return None
        keys.append(match.group(1))
    return sorted(keys)


tables, calls = set(), {}
for path in SOURCES:
    text = re.sub(r"(?m)(?<![:\"'`])//[^\n]*", "", path.read_text(encoding="utf-8"))
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    tables |= {m.group(1) for m in re.finditer(r"(?<!storage)(?<!Array)(?<!Buffer)\s*\.from\(\s*[\"'`]([a-z_0-9]+)[\"'`]\s*\)", text)}
    for match in re.finditer(r"\.rpc\(\s*[\"'`](\w+)[\"'`]\s*(,?)\s*", text):
        keys = [] if not match.group(2) else None
        if match.group(2) and text[match.end():match.end() + 1] == "{":
            keys = object_keys(text[match.end() + 1:closing(text, match.end(), "{}")])
        calls.setdefault((match.group(1), json.dumps(keys)), str(path.relative_to(ROOT)))

rows = [{"fn": fn, "args": json.loads(keys), "src": src} for (fn, keys), src in sorted(calls.items())]
payload = json.dumps({"tables": sorted(tables), "calls": rows})
print(f"""\\set ON_ERROR_STOP on
do $contract$
declare v jsonb:=$json${payload}$json$; v_missing text;
begin
  select string_agg(problem,E'\\n' order by problem) into v_missing from (
    select 'table '||t as problem from jsonb_array_elements_text(v->'tables') t where to_regclass('public.'||t) is null
    union all
    select 'rpc '||(c->>'fn')||' '||coalesce(c->>'args','')||' ('||(c->>'src')||')'
    from jsonb_array_elements(v->'calls') c
    where not exists(
      select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      cross join lateral (select coalesce(p.proargnames[1:p.pronargs],'{{}}'::text[]) as names) a
      where n.nspname='public' and p.proname=c->>'fn'
        and (jsonb_typeof(c->'args')='null' or (
          not exists(select 1 from jsonb_array_elements_text(c->'args') k where k<>all(a.names))
          and not exists(select 1 from unnest(a.names[1:p.pronargs-p.pronargdefaults]) r where not (c->'args') ? r))))
  ) z;
  if v_missing is not null then raise exception E'APP_DATABASE_CONTRACT_BROKEN\\n%',v_missing; end if;
  raise notice 'APP_DATABASE_CONTRACT_OK: {len(tables)} tables, {len(rows)} call shapes';
end $contract$;""")
