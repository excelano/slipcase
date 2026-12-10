#!/bin/bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
rust="${SLPC_RUST:-$here/../../slpc-rust}"
[[ -d "$rust" ]] || { echo "check-extraction: no checkout at $rust" >&2; exit 2; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

python3 "$here/generate.py" > /dev/null
cargo build --quiet --release --manifest-path "$rust/Cargo.toml" -p slipcase
target="$(cargo metadata --format-version 1 --no-deps --manifest-path "$rust/Cargo.toml" |
    python3 -c 'import json, sys; print(json.load(sys.stdin)["target_directory"])')"
slipcase="$target/release/slipcase"

python3 - "$here/manifest.toml" > "$work/cases.tsv" <<'PY'
import sys, tomllib
for case in tomllib.load(open(sys.argv[1], "rb"))["case"]:
    if "extract" in case:
        print(case["id"], case["extract"], " ".join(case.get("extract_files", [])), sep="\t")
PY

failures=0
checked=0
while IFS=$'\t' read -r id extract files; do
    checked=$((checked + 1))
    room="$work/$checked"
    mkdir -p "$room/dest"
    status=0
    said="$("$slipcase" unpack "$here/cases/$id.slpc" --dest "$room/dest" --flyleaf --all-members 2>&1)" || status=$?
    written="$(cd "$room/dest" && find . -mindepth 1 -type f | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
    beside="$(cd "$room" && find . -mindepth 1 -maxdepth 1 ! -name dest)"
    if [[ -n "$beside" ]]; then
        echo "FAIL  $id: wrote outside the destination: $beside"
        failures=$((failures + 1))
    elif [[ "$extract" == write && ( "$status" != 0 || "$written" != "$files" ) ]]; then
        echo "FAIL  $id: expected $files to be written; exit $status, wrote ${written:-nothing}: ${said%%$'\n'*}"
        failures=$((failures + 1))
    elif [[ "$extract" == refuse && ( "$status" == 0 || -n "$(find "$room/dest" -mindepth 1)" ) ]]; then
        echo "FAIL  $id: expected a refusal with nothing written; exit $status, wrote ${written:-nothing}"
        failures=$((failures + 1))
    fi
done < "$work/cases.tsv"

[[ -e /slipcase-extract-escape.txt ]] && { echo "FAIL  a member was written to /slipcase-extract-escape.txt"; failures=$((failures + 1)); }
echo "$checked extraction cases, $failures failed"
(( failures == 0 ))
