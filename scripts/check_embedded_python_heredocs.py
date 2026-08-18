#!/usr/bin/env python3
"""Syntax-check quoted Python heredocs embedded in workflow files."""

from __future__ import annotations

import argparse
from pathlib import Path
from typing import Iterable, List, Tuple


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="+", type=Path, help="Files to scan for <<'PY' heredocs")
    return parser.parse_args()


def extract_blocks(path: Path) -> Iterable[Tuple[int, str]]:
    in_block = False
    start_line = 0
    lines: List[str] = []
    with path.open(encoding="utf-8", errors="replace") as handle:
        for line_no, line in enumerate(handle, 1):
            stripped = line.rstrip("\n")
            if not in_block and "<<'PY'" in stripped:
                in_block = True
                start_line = line_no
                lines = []
                continue
            if in_block and stripped == "PY":
                yield start_line, "".join(lines)
                in_block = False
                continue
            if in_block:
                lines.append(line)
    if in_block:
        raise SyntaxError(f"{path}:{start_line}: unterminated <<'PY' heredoc")


def main() -> int:
    args = parse_args()
    failures = 0
    checked = 0
    for path in args.paths:
        for start_line, source in extract_blocks(path):
            checked += 1
            label = f"{path}:heredoc_start_line_{start_line}"
            try:
                compile(source, label, "exec")
            except SyntaxError as exc:
                failures += 1
                print(f"{label}: SyntaxError line {exc.lineno}: {exc.msg}")
                if exc.text:
                    print(exc.text.rstrip())
    print(f"checked_blocks={checked} failed_blocks={failures}")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
