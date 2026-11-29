#!/usr/bin/env python3
"""Print names, stack traces and output of failing tests from a flutter test
--machine jsonl file, so CI annotations identify failures (at most 7 lines)."""
import json
import sys

names, prints, bad, stacks = {}, {}, [], {}
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    try:
        event = json.loads(line)
    except ValueError:
        continue
    kind = event.get("type")
    if kind == "testStart":
        test = event["test"]
        names[test["id"]] = f'{test["name"]} @ {test.get("url")}'
    elif kind == "error":
        if event["testID"] not in bad:
            bad.append(event["testID"])
        stacks.setdefault(event["testID"], event.get("stackTrace", ""))
    elif kind == "print":
        prints.setdefault(event["testID"], []).append(event["message"])

out = []
for test_id in bad:
    out.append(f"NAME {test_id}: {names.get(test_id, '?')}")
    trace = " | ".join(stacks.get(test_id, "").splitlines()[:4])
    if trace:
        out.append(f"STACK {test_id}: {trace[:400]}")
    for message in prints.get(test_id, [])[:2]:
        out.append(f'PRINT {test_id}: {message[:300].replace(chr(10), " | ")}')
for entry in out[:7]:
    print(entry)
