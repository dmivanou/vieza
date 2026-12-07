#!/usr/bin/env python3
"""Copy named XCTest screenshot attachments without modifying the PNGs."""

import argparse
import json
import shutil
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("attachments", type=Path)
parser.add_argument("output", type=Path)
parser.add_argument("names", nargs="*")
args = parser.parse_args()
args.output.mkdir(parents=True, exist_ok=True)
found = set()
for test in json.loads((args.attachments / "manifest.json").read_text()):
    for item in test["attachments"]:
        name = item["suggestedHumanReadableName"].split("_", 1)[0]
        source = args.attachments / item["exportedFileName"]
        if source.suffix == ".png" and not item["isAssociatedWithFailure"] and (not args.names or name in args.names):
            shutil.copyfile(source, args.output / f"{name}.png")
            found.add(name)
if not found or set(args.names) - found:
    raise SystemExit(f"Missing screenshots: {sorted(set(args.names) - found)}")
