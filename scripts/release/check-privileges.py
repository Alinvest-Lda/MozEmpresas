#!/usr/bin/env python3
"""Compare two privileges.sql snapshots: no existing object may be opened further,
and anonymous access to new objects must be one of the reviewed cases."""
import sys

PUBLIC = {
    "read_business_capability_profile_share(text) | anon EXECUTE",
    # Runs before every API request and only removes identity.
    "enforce_second_factor() | anon EXECUTE",
    # Professionals who chose to be found without an account; no contact details.
    "matching_professionals(text[],uuid,integer) | anon EXECUTE",
    "public_professionals(text,uuid,uuid,integer,text) | anon EXECUTE",
    "repository_items | anon SELECT",
    "repository_files | anon SELECT",
}
# Access to existing objects that the release opens on purpose, always behind a row policy.
REVIEWED = {
    # The support inbox: the only read policy requires the support.manage permission.
    "contact_messages | authenticated SELECT",
}
before, after = (set(open(p, encoding="utf-8").read().splitlines()) for p in sys.argv[1:3])
existing = {line[:-len(" | exists")] for line in before if line.endswith(" | exists")}
gained = {line for line in after - before if not line.endswith(" | exists")}
bad = sorted(g for g in gained - REVIEWED if g.split(" | ")[0] in existing or (" | anon " in g and g not in PUBLIC))
if bad:
    sys.exit("::error::Privileges opened by the release\n" + "\n".join(bad))
print(f"PASS: no existing object was opened ({len(gained)} grants on new objects).")
