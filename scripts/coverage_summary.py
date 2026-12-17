# SPDX-FileCopyrightText: the original author or authors
# SPDX-License-Identifier: Apache-2.0

"""Prints the line and branch coverage of a JaCoCo XML report, in total and per module.

Usage:
  python3 -I coverage_summary.py jacoco.xml [--json FILE]

--json writes the total line coverage as a shields.io endpoint file, for a badge. --label sets
the label of the badge.
"""

import argparse
import json
import xml.etree.ElementTree as ET


def counters(element):
    out = {}
    for c in element.findall("counter"):
        covered, missed = int(c.get("covered")), int(c.get("missed"))
        out[c.get("type")] = (covered, covered + missed)
    return out


def percent(pair):
    covered, total = pair
    return 100.0 * covered / total if total else 0.0


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("report")
    p.add_argument("--json", help="write a shields.io endpoint file for the line coverage")
    p.add_argument("--label", default="TCK coverage", help="the badge label (default: TCK coverage)")
    args = p.parse_args()

    root = ET.parse(args.report).getroot()
    total = counters(root)
    line, branch = total.get("LINE", (0, 0)), total.get("BRANCH", (0, 0))
    print(f"Lines    {percent(line):5.1f}%  ({line[0]} of {line[1]})")
    print(f"Branches {percent(branch):5.1f}%  ({branch[0]} of {branch[1]})")
    groups = root.findall("group") or [root]
    if len(groups) > 1:
        for g in groups:
            lg = counters(g).get("LINE", (0, 0))
            print(f"  {g.get('name'):<40} {percent(lg):5.1f}%  ({lg[0]} of {lg[1]})")
    if args.json:
        # The color comes from the value that the badge shows.
        value = round(percent(line))
        color = "red" if value < 50 else "yellow" if value < 75 else "green"
        with open(args.json, "w") as f:
            json.dump({"schemaVersion": 1, "label": args.label, "message": f"{value}%", "color": color}, f)


if __name__ == "__main__":
    main()
