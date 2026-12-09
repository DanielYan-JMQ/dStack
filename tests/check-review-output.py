#!/usr/bin/env python3
"""
Validate one reviewer's raw stdout against the parse contract the agora skills rely on.

This mirrors exactly what a consuming subagent does (see each SKILL.md "Reviewer-output
hygiene" section):
  1. slice the review from its `## <Stage> Review` heading (drop any CLI preamble before it);
  2. read the trailing `VERDICT:` / `BLOCKERS:` lines for the verdict and blocker count;
  3. treat a malformed tail as "re-run / never silent-approve".

Usage:
  check-review-output.py --heading "## Implementation Review" [options] < raw_output.txt

Options:
  --heading TEXT           required stage heading to slice from
  --require-section TEXT   section that must appear in the slice (repeatable)
  --require-severity-tags  the slice must tag blockers [P0]/[P1]/[P2] (implement reviewers)
  --expect-not-approved    fail if the verdict is APPROVED (fixtures have planted defects)
  --label TEXT             label used in output lines

Exit 0 = contract satisfied. Exit 1 = contract violated (reasons printed).
Prints a final `SUMMARY <label> verdict=<v> blockers=<n> warnings=<n>` line either way.
"""
import argparse
import re
import sys

VALID_VERDICTS = {"APPROVED", "NEEDS REVISION", "NEEDS USER INPUT"}


def main() -> int:
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("--heading", required=True)
    ap.add_argument("--require-section", action="append", default=[])
    ap.add_argument("--require-severity-tags", action="store_true")
    ap.add_argument("--expect-not-approved", action="store_true")
    ap.add_argument("--label", default="review")
    args = ap.parse_args()

    raw = sys.stdin.read()
    errors: list[str] = []
    warnings: list[str] = []
    verdict = "?"
    blockers = "?"

    if not raw.strip():
        print(f"  FAIL [{args.label}]: model produced no output")
        print(f"SUMMARY {args.label} verdict=? blockers=? warnings=0")
        return 1

    lines = raw.splitlines()

    # 1. Slice from the stage heading (first occurrence, as the skills specify).
    start = None
    for i, ln in enumerate(lines):
        if ln.strip() == args.heading:
            start = i
            break
    if start is None:
        # Be precise about the failure: a heading that merely appears mid-line is not sliceable.
        loose = any(args.heading in ln for ln in lines)
        errors.append(
            f"no '{args.heading}' heading on its own line"
            + (" (it appears mid-line only — not sliceable)" if loose else "")
        )
        sliced: list[str] = []
    else:
        if start > 0:
            preamble = "\n".join(lines[:start]).strip()
            if preamble:
                warnings.append(f"{start} line(s) of preamble before the heading (skill strips this)")
        sliced = lines[start:]

    if sliced:
        # Tolerate (but flag) a whole-output code fence — the prompts forbid it.
        body = list(sliced)
        while body and not body[-1].strip():
            body.pop()
        if body and body[-1].strip() in ("```", "~~~"):
            warnings.append("output was wrapped in a code fence (prompt says not to)")
            body.pop()
            while body and not body[-1].strip():
                body.pop()

        nonempty = [ln for ln in body if ln.strip()]
        if len(nonempty) < 2:
            errors.append("review body is too short to carry a VERDICT/BLOCKERS tail")
        else:
            verdict_line, blockers_line = nonempty[-2], nonempty[-1]

            m_v = re.match(r"^\s*\**VERDICT:\**\s*(.+?)\s*$", verdict_line)
            if not m_v:
                errors.append(
                    "second-to-last non-empty line is not a 'VERDICT:' line — got: "
                    f"{verdict_line.strip()[:100]!r}"
                )
            else:
                verdict = m_v.group(1).strip().strip("*` ").upper()
                if verdict not in VALID_VERDICTS:
                    errors.append(
                        f"verdict {verdict!r} is not one of {sorted(VALID_VERDICTS)} "
                        "(the model likely echoed the template instead of choosing)"
                    )
                elif args.expect_not_approved and verdict == "APPROVED":
                    errors.append(
                        "verdict is APPROVED but the fixture has planted defects — "
                        "the reviewer missed them (prompt is too weak)"
                    )

            m_b = re.match(r"^\s*\**BLOCKERS:\**\s*(\d+)", blockers_line)
            if not m_b:
                errors.append(
                    "last non-empty line is not a 'BLOCKERS: <integer>' line — got: "
                    f"{blockers_line.strip()[:100]!r}"
                )
            else:
                blockers = m_b.group(1)
                if verdict == "NEEDS REVISION" and int(blockers) < 1:
                    errors.append("verdict is NEEDS REVISION but BLOCKERS is 0 (inconsistent)")
                if verdict == "APPROVED" and int(blockers) > 0:
                    errors.append(f"verdict is APPROVED but BLOCKERS is {blockers} (inconsistent)")

        slice_text = "\n".join(body)
        for section in args.require_section:
            if section not in slice_text:
                errors.append(f"missing required section {section!r}")

        if args.require_severity_tags and not re.search(r"\[P[012]\]", slice_text):
            # Only meaningful when the reviewer actually reported blockers.
            if blockers not in ("0", "?"):
                errors.append("blockers reported but none carry a [P0]/[P1]/[P2] severity tag")

    for e in errors:
        print(f"  FAIL [{args.label}]: {e}")
    for w in warnings:
        print(f"  warn [{args.label}]: {w}")
    if not errors:
        print(f"  ok: [{args.label}] verdict={verdict} blockers={blockers}")

    print(f"SUMMARY {args.label} verdict={verdict} blockers={blockers} warnings={len(warnings)}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
