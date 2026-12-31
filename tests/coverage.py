#!/usr/bin/env python3
"""Reports how many lines of the handwritten sources were run, using only gcov.

Usage: coverage.py BUILD_DIR SOURCE_DIR [--fail-under PERCENT] [--missing FILE]
"""

import argparse
import json
import subprocess
import sys
from collections import defaultdict
from pathlib import Path


def gcov_reports(build):
    # The .gcno files also exist for code that never ran, so that code still counts as missed
    for notes in sorted(build.rglob('*.gcno')):
        result = subprocess.run(['gcov', '--json-format', '--stdout', str(notes)],
                                cwd=build, capture_output=True, text=True, check=True)
        for line in result.stdout.splitlines():
            if line.strip():
                yield json.loads(line)


def collect(build, source):
    """Counts a line once, as run when any program ran it."""
    hits = defaultdict(lambda: defaultdict(int))
    for report in gcov_reports(build):
        for entry in report['files']:
            path = Path(entry['file'])
            path = (path if path.is_absolute() else build / path).resolve()
            if not path.is_relative_to(source) or path.is_relative_to(build):
                continue
            if path.suffix not in ('.vala', '.c'):
                continue
            for line in entry['lines']:
                hits[path.relative_to(source)][line['line_number']] += line['count']
    return hits


def ranges(numbers):
    spans = []
    for n in numbers:
        if spans and n == spans[-1][1] + 1:
            spans[-1][1] = n
        else:
            spans.append([n, n])
    return ', '.join(str(a) if a == b else f'{a}-{b}' for a, b in spans)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('build', type=Path)
    parser.add_argument('source', type=Path)
    parser.add_argument('--fail-under', type=float, default=0)
    parser.add_argument('--missing', action='append', default=[], help='list the missed lines of this file')
    args = parser.parse_args()

    source = args.source.resolve()
    hits = collect(args.build.resolve(), source)
    expected = {p.relative_to(source) for p in source.rglob('*') if p.suffix in ('.vala', '.c')}
    for path in sorted(expected - set(hits)):
        print(f'warning: no coverage data for {path}', file=sys.stderr)

    rows = []
    for path, lines in hits.items():
        run = sum(1 for count in lines.values() if count > 0)
        rows.append((len(lines) - run, run, len(lines), path))
    print(f'{"File":<42}{"Lines":>7}{"Run":>7}{"Missed":>8}{"Cover":>8}')
    for missed, run, total, path in sorted(rows, key=lambda row: (-row[0], str(row[3]))):
        print(f'{str(path):<42}{total:>7}{run:>7}{missed:>8}{100 * run / total:>7.1f}%')
    run = sum(row[1] for row in rows)
    total = sum(row[2] for row in rows)
    percent = 100 * run / total if total else 0
    print(f'{"Total":<42}{total:>7}{run:>7}{total - run:>8}{percent:>7.1f}%')

    for name in args.missing:
        lines = hits.get(Path(name), {})
        print(f'{name}: {ranges(sorted(n for n, count in lines.items() if count == 0))}')
    return 0 if percent >= args.fail_under else 1


if __name__ == '__main__':
    sys.exit(main())
