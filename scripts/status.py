# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0

"""Writes a STATUS.md summary from one TCK results file.

Usage:
  python3 -I status.py <results file> --out STATUS.md [--json FILE]

--json writes the pass rate as a shields.io endpoint file, for a badge. The rate counts every
test of the results file: a class that did not load counts as one test, and a NOT_RUN row
counts as the number of tests in its message.
"""

import argparse
import collections
import datetime
import json
import os
import re

KNOWN_SUITES = [
    "framework", "framework.launch", "framework.secure", "framework.launch.secure",
    "packageadmin", "startlevel", "permissionadmin", "condpermadmin", "url",
]
COLUMNS = ["PASS", "FAIL", "ERROR", "TIMEOUT", "NOT_RUN", "CLASS_SETUP_FAILED"]
HEADS = ["Passed", "Failed", "Errors", "Timeouts", "Not run", "Classes not loaded"]


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("results", help="a results file written by run.py")
    p.add_argument("--out", required=True, help="the STATUS.md file to write")
    p.add_argument("--suites", default=",".join(KNOWN_SUITES), help="suites a full run has (default: the nine core suites)")
    p.add_argument("--core-commit", help="the papoose-core commit of a compendium run")
    p.add_argument("--json", help="write a shields.io endpoint file for the pass rate")
    args = p.parse_args()

    # <UTC start time>-<project>-<commit>.tsv; the commit can contain "-", as in 57a0ff8-dirty
    stamp, project, commit = re.fullmatch(r"(\d{8}T\d{6}Z)-(papoose-[a-z]+)-(.+)\.tsv", os.path.basename(args.results)).groups()
    when = datetime.datetime.strptime(stamp, "%Y%m%dT%H%M%SZ").strftime("%Y-%m-%d %H:%M:%S UTC")

    counts = collections.OrderedDict()
    for line in open(args.results, errors="replace"):
        f = line.rstrip("\n").split("\t")
        c = counts.setdefault(f[0], collections.Counter())
        # a NOT_RUN row stands for several tests; its message starts with the number
        n = f[4].split(" of ")[0] if f[3] == "NOT_RUN" else ""
        c[f[3]] += int(n) if n.isdigit() else 1

    rel = os.path.relpath(args.results, os.path.dirname(os.path.abspath(args.out)))
    out = ["# TCK status", "", f"Last run: {when}", f"{project} commit: {commit}"]
    if args.core_commit:
        out.append(f"papoose-core commit: {args.core_commit}")
    out += [f"Results: `{rel}`", ""]
    expected = [s for s in args.suites.split(",") if s]
    missing = [s for s in expected if s not in counts]
    if missing:
        out += [f"Partial run. Suites not run: {', '.join(missing)}.", ""]
    out += ["| Suite | " + " | ".join(HEADS) + " |", "|---|" + "---:|" * len(HEADS)]
    total = collections.Counter()
    for suite in [s for s in expected if s in counts] + [s for s in counts if s not in expected]:
        total.update(counts[suite])
        out.append(f"| {suite} | " + " | ".join(str(counts[suite][k]) for k in COLUMNS) + " |")
    out.append("| **Total** | " + " | ".join(f"**{total[k]}**" for k in COLUMNS) + " |")
    ran = sum(total[k] for k in ("PASS", "FAIL", "ERROR", "TIMEOUT"))
    out += ["", f"{total['PASS']} of {ran} tests that ran passed.", ""]
    with open(args.out, "w") as f:
        f.write("\n".join(out))
    if args.json:
        tests = sum(total[k] for k in COLUMNS)
        # The color comes from the rounded percent, as in coverage_summary.py.
        value = round(100.0 * total["PASS"] / tests) if tests else 0
        color = "red" if value < 50 else "yellow" if value < 75 else "green"
        with open(args.json, "w") as f:
            json.dump({"schemaVersion": 1, "label": "TCK", "message": f"{total['PASS']} of {tests} passed", "color": color}, f)


if __name__ == "__main__":
    main()
