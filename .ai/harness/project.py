"""Refresh the shared portion of Memento's checked-in editor instructions."""

import argparse
import hashlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
CORES = ("AGENTS.md", "rules/RULES.md", "context/routes.md")
CARRIERS = {
    "AGENTS.md": "",
    "CLAUDE.md": "",
    ".github/copilot-instructions.md": "",
    ".cursor/rules/harness-core-context.mdc": "---\nalwaysApply: true\n---\n",
    ".agents/rules/harness-core-context.md": "---\ntrigger: always_on\n---\n",
}
BEGIN = "<!-- THREE_FILE_CORE_PROJECTION_BEGIN -->"
END = "<!-- THREE_FILE_CORE_PROJECTION_END -->"


def read(path):
    if path.resolve() != path or not path.is_file():
        raise SystemExit(f"Expected a regular file at {path}")
    data = path.read_bytes()
    if not data.strip():
        raise SystemExit(f"Empty file at {path}")
    return data


def check_routes(text):
    lines = text.splitlines()
    start = lines.index("```tsv")
    end = lines.index("```", start + 1)
    if lines[start + 1] != "route_id\tsource_ref\tkind" or end <= start + 2:
        raise SystemExit("Expected a nonempty route table")
    ids, paths = set(), set()
    for row in lines[start + 2:end]:
        name, path, kind = row.split("\t")
        if not name or name in ids or path in paths:
            raise SystemExit(f"Empty or duplicate route: {row}")
        if kind not in {"rule", "fact", "evidence", "decision", "runtime", "health"}:
            raise SystemExit(f"Unknown route kind: {kind}")
        if Path(path).is_absolute() or ".." in Path(path).parts:
            raise SystemExit(f"Expected a repository-relative route: {path}")
        read(ROOT / path)
        ids.add(name)
        paths.add(path)


def projection():
    chunks = [BEGIN]
    for name in CORES:
        path = HERE / name
        data = read(path)
        text = data.decode()
        if name == "context/routes.md":
            check_routes(text)
        relative = path.relative_to(ROOT)
        digest = hashlib.sha256(data).hexdigest()
        chunks.extend([
            f"<!-- core-source: {relative} sha256={digest} -->",
            text[:-1] if text.endswith("\n") else text,
            f"<!-- core-end: {relative} -->",
        ])
    return "\n".join([*chunks, END])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--write", action="store_true")
    args = parser.parse_args()
    block = projection()
    changes = {}
    for name, header in CARRIERS.items():
        path = ROOT / name
        current = read(path).decode()
        if not current.startswith(header):
            raise SystemExit(f"Unexpected activation header in {name}")
        if current.count(BEGIN) != 1 or current.count(END) != 1:
            raise SystemExit(f"Invalid projection boundaries in {name}")
        start = current.index(BEGIN)
        end = current.index(END)
        if end < start:
            raise SystemExit(f"Reversed projection boundaries in {name}")
        updated = current[:start] + block + current[end + len(END):]
        if current != updated:
            changes[path] = updated
    if args.check and changes:
        raise SystemExit("Stale instructions: " + ", ".join(str(p.relative_to(ROOT)) for p in changes))
    for path, text in changes.items():
        path.write_bytes(text.encode())
    print(f"Checked {len(CARRIERS)} instruction files and route targets.")


if __name__ == "__main__":
    main()
