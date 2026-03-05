#!/usr/bin/env python3
import json
import re
import sys
from pathlib import Path

TRACE_RE = re.compile(r"^\++(.+?):([0-9]+): ")
SKIP_FILES = {"run-shell-coverage.sh", "run-shell-test-suite.sh"}
SKIP_TOKENS = {
    "{",
    "}",
    "do",
    "done",
    "then",
    "else",
    "fi",
    "esac",
    ";;",
}


def is_code_line(line: str) -> bool:
    stripped = line.strip()
    if not stripped or stripped.startswith("#"):
        return False
    return stripped not in SKIP_TOKENS


def normalize_trace_path(raw_path: str, repo_root: Path) -> Path:
    path = Path(raw_path)
    if not path.is_absolute():
        path = (repo_root / path).resolve()
    return path


def main() -> int:
    if len(sys.argv) != 5:
        print(
            "usage: check-shell-coverage.py <trace.log> <scripts_dir> <output_dir> <threshold>",
            file=sys.stderr,
        )
        return 2

    trace_path = Path(sys.argv[1]).resolve()
    scripts_dir = Path(sys.argv[2]).resolve()
    output_dir = Path(sys.argv[3]).resolve()
    threshold = float(sys.argv[4])
    repo_root = scripts_dir.parent

    target_files = sorted(
        path.resolve()
        for path in scripts_dir.glob("*.sh")
        if not path.name.startswith("test-") and path.name not in SKIP_FILES
    )

    valid_lines_by_file: dict[Path, set[int]] = {}
    hits_by_file: dict[Path, set[int]] = {path: set() for path in target_files}

    for path in target_files:
        valid_lines_by_file[path] = {
            idx
            for idx, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1)
            if is_code_line(line)
        }

    for raw_line in trace_path.read_text(encoding="utf-8", errors="replace").splitlines():
        match = TRACE_RE.match(raw_line)
        if not match:
            continue

        raw_path, line_number_text = match.groups()
        path = normalize_trace_path(raw_path, repo_root)
        if path not in hits_by_file:
            continue

        line_number = int(line_number_text)
        if line_number in valid_lines_by_file[path]:
            hits_by_file[path].add(line_number)

    output_dir.mkdir(parents=True, exist_ok=True)

    files_summary = []
    total_valid = 0
    total_hits = 0
    for path in target_files:
        valid_lines = valid_lines_by_file[path]
        hits = hits_by_file[path]
        total_valid += len(valid_lines)
        total_hits += len(hits)
        line_rate = (len(hits) / len(valid_lines)) if valid_lines else 1.0
        files_summary.append(
            {
                "path": str(path.relative_to(repo_root)),
                "lines_valid": len(valid_lines),
                "lines_covered": len(hits),
                "line_rate": line_rate,
            }
        )

    line_rate = (total_hits / total_valid) if total_valid else 1.0
    summary = {
        "line_rate": line_rate,
        "lines_valid": total_valid,
        "lines_covered": total_hits,
        "files": files_summary,
    }

    (output_dir / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    summary_lines = [
        (
            f"Shell coverage: {line_rate * 100.0:.2f}% "
            f"({total_hits}/{total_valid} lines, threshold {threshold * 100.0:.2f}%)"
        )
    ]
    for file_summary in sorted(files_summary, key=lambda item: (item["line_rate"], item["path"])):
        summary_lines.append(
            f"{file_summary['path']}: {file_summary['line_rate'] * 100.0:.2f}% "
            f"({file_summary['lines_covered']}/{file_summary['lines_valid']})"
        )

    summary_text = "\n".join(summary_lines) + "\n"
    print(summary_text, end="")
    (output_dir / "summary.txt").write_text(summary_text, encoding="utf-8")

    if line_rate + 1e-9 < threshold:
        print("Shell coverage is below the configured threshold.", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
