"""Lists every resource a Terraform plan would destroy or replace (reads plan JSON, prints a report)."""
import json
import sys

plan = json.load(open(sys.argv[1]))
bad = [
    (c["address"], "replace" if "create" in c["change"]["actions"] else "destroy")
    for c in plan.get("resource_changes", [])
    if "delete" in c["change"]["actions"]
]
print(f"DESTROY/REPLACE: {len(bad)}")
for addr, kind in bad:
    print(f" - {addr} ({kind})")
