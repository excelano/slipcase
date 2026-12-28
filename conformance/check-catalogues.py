#!/usr/bin/env python3
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)
"""Check each application's translation catalogues against its source.

    check-catalogues.py [app-checkout...]

With no argument, checks slipcase-desktop, slipcase-open, slipcase-query and
slipcase-fileroom beside this repository. Each one's src/ and po/ are copied
to a scratch directory, where the application's own po/update-po.sh refreshes
the template and merges the catalogues and po/pseudo.sh rewrites the
pseudolocale. Every catalogue must then pass msgfmt --check and hold no
untranslated, fuzzy or obsolete entry, and every translation must keep its
msgid's placeholders. Exits 1 on any failure.
"""

import collections
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

FAMILY = pathlib.Path(__file__).resolve().parent.parent.parent
APPS = ["slipcase-desktop", "slipcase-desktop/slipcase-open", "slipcase-query", "slipcase-fileroom"]
PLACEHOLDER = re.compile(r"\{\{|\}\}|\{[^{}]*\}")
ESCAPES = {"n": "\n", "t": "\t", '"': '"', "\\": "\\", "r": "\r"}


def unquote(line: str) -> str:
    body = line[line.index('"') + 1:line.rindex('"')]
    return re.sub(r"\\(.)", lambda m: ESCAPES.get(m.group(1), m.group(0)), body)


class Entry:
    def __init__(self):
        self.flags: set[str] = set()
        self.obsolete = False
        self.msgid = ""
        self.plural: str | None = None
        self.msgstr: dict[int, str] = {}


def entries(text: str) -> list[Entry]:
    found = []
    entry = Entry()
    field = None
    for raw in text.splitlines() + [""]:
        line = raw
        if line.startswith("#~"):
            entry.obsolete = True
            line = line[2:].lstrip()
        if not line.strip():
            if field is not None:
                found.append(entry)
            entry, field = Entry(), None
            continue
        if line.startswith("#,"):
            entry.flags |= {f.strip() for f in line[2:].split(",")}
            continue
        if line.startswith("#"):
            continue
        if line.startswith("msgid_plural"):
            field = ("plural",)
            entry.plural = unquote(line)
        elif line.startswith("msgid"):
            field = ("msgid",)
            entry.msgid = unquote(line)
        elif line.startswith("msgstr["):
            n = int(line[7:line.index("]")])
            field = ("msgstr", n)
            entry.msgstr[n] = unquote(line)
        elif line.startswith("msgstr"):
            field = ("msgstr", 0)
            entry.msgstr[0] = unquote(line)
        elif line.startswith('"') and field is not None:
            more = unquote(line)
            if field[0] == "msgid":
                entry.msgid += more
            elif field[0] == "plural":
                entry.plural = (entry.plural or "") + more
            else:
                entry.msgstr[field[1]] += more
    return found


def placeholders(s: str) -> collections.Counter:
    return collections.Counter(m for m in PLACEHOLDER.findall(s) if m not in ("{{", "}}"))


def short(s: str) -> str:
    s = s.replace("\n", "\\n")
    return s if len(s) <= 60 else s[:57] + "..."


def check(app: pathlib.Path) -> list[str]:
    problems = []
    with tempfile.TemporaryDirectory() as tmp:
        copy = pathlib.Path(tmp) / app.name
        for part in ("src", "po"):
            shutil.copytree(app / part, copy / part)
        for script in ("update-po.sh", "pseudo.sh"):
            run = subprocess.run(["sh", str(copy / "po" / script)], capture_output=True, text=True)
            if run.returncode != 0:
                return [f"po/{script} failed: {run.stderr.strip().splitlines()[-1:]}"]
        for catalogue in sorted((copy / "po").glob("*.po")):
            name = catalogue.name
            run = subprocess.run(["msgfmt", "--check", "--output-file=/dev/null", str(catalogue)],
                                 capture_output=True, text=True)
            if run.returncode != 0:
                problems.append(f"{name}: msgfmt --check: {run.stderr.strip()}")
            for e in entries(catalogue.read_text(encoding="utf-8")):
                if e.msgid == "" and not e.obsolete:
                    continue
                what = short(e.msgid)
                if e.obsolete:
                    problems.append(f"{name}: in the catalogue but not the source: {what}")
                    continue
                if "fuzzy" in e.flags:
                    problems.append(f"{name}: fuzzy: {what}")
                if not all(e.msgstr.values()) or not e.msgstr:
                    problems.append(f"{name}: untranslated: {what}")
                    continue
                for n, text in e.msgstr.items():
                    source = e.msgid if n == 0 or e.plural is None else e.plural
                    wanted = placeholders(source)
                    if e.plural is not None and n > 0:
                        wanted = placeholders(e.plural) | placeholders(e.msgid)
                    got = placeholders(text)
                    if got != placeholders(source) and not (e.plural is not None and got <= wanted):
                        problems.append(
                            f"{name}: placeholders {sorted(got.elements())} where the English has "
                            f"{sorted(placeholders(source).elements())}: {what}")
    return problems


def main() -> int:
    apps = [pathlib.Path(a) for a in sys.argv[1:]] or [FAMILY / a for a in APPS]
    failed = False
    for app in apps:
        if not (app / "po" / "update-po.sh").exists():
            print(f"{app}: no po/update-po.sh")
            failed = True
            continue
        problems = check(app)
        for p in problems:
            print(f"FAIL  {app.name}: {p}")
        if problems:
            failed = True
        else:
            print(f"ok    {app.name}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
