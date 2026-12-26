"""Shows on the run and in the pull request why an xcodebuild log ends in a failure.

With --tries it names the tests instead that failed and passed when they were tried again.
"""

import os
import re
import sys

COMPILER = re.compile(r"^(/.+?):(\d+)(?::(\d+))?: error: (.+)$")
OTHER = re.compile(r"^(?:xcodebuild: |ld: |clang: )?error: (.+)$")
TRY = re.compile(r"^Test Case '(-\[.+?\])' (passed|failed) \(")
# GitHub shows ten annotations for a step.
SHOWN = 9


def escaped(text):
    return text.replace("%", "%25").replace("\r", "").replace("\n", "%0A")


def passed_later(log):
    results = {}
    for line in log:
        if match := TRY.match(line):
            results.setdefault(match[1], []).append(match[2])
    return [test for test, tries in results.items() if "failed" in tries and tries[-1] == "passed"]


def failures(log, root):
    found = {}
    harmless = tuple(f"{test} : " for test in passed_later(log))
    for line in log:
        if match := COMPILER.match(line):
            path, row, column, message = match.groups()
            if message.startswith(harmless):
                continue
            path = os.path.relpath(path, root) if path.startswith(root) else path
            found.setdefault((path, row, message), column)
        elif match := OTHER.match(line):
            found.setdefault((None, None, match[1]), None)
    return found


def main(path, tries=False):
    with open(path, encoding="utf-8", errors="replace") as file:
        log = [line.rstrip() for line in file]
    if tries:
        if again := passed_later(log):
            print(f"::warning title=Passed when tried again::{escaped(chr(10).join(again))}")
        return
    found = failures(log, os.getcwd() + "/")
    lines = [f"{file}:{row}: {message}" if file else message for file, row, message in found]
    if not lines:
        print("::error::The build failed without an error in its log. See the raw output above.")
        return
    for file, row, message in list(found)[:SHOWN]:
        place = f" file={file},line={row}" if file else ""
        print(f"::error{place}::{escaped(message)}")
    print(f"::error title=All {len(lines)} errors::{escaped(chr(10).join(lines)[:60_000])}")


main(sys.argv[-1], tries="--tries" in sys.argv)
