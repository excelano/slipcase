#!/bin/bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
rust="${SLPC_RUST:-$here/../../slpc-rust}"
dart="${SLPC_DART:-$here/../../slpc-dart}"
reasons=false
[[ "${1:-}" == "--reasons" ]] && reasons=true

for dir in "$rust" "$dart"; do
    [[ -d "$dir" ]] || { echo "compare-implementations: no checkout at $dir" >&2; exit 2; }
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

python3 "$here/generate.py" > /dev/null
python3 "$here/generate.py" --list | awk '{print $2 "\t" $1}' | sort > "$work/expected.tsv"
cargo run --quiet --release --manifest-path "$rust/Cargo.toml" -p corpus -- --verdicts "$here" | sort > "$work/rust.tsv"
(cd "$dart" && dart run --verbosity=error tool/verdicts.dart "$here") | sort > "$work/dart.tsv"

join -t $'\t' "$work/rust.tsv" "$work/dart.tsv" > "$work/both.tsv"
join -t $'\t' "$work/expected.tsv" "$work/both.tsv" > "$work/all.tsv"

count() { wc -l < "$1" | tr -d ' '; }
failed=0
for side in rust dart expected; do
    if [[ "$(count "$work/$side.tsv")" != "$(count "$work/all.tsv")" ]]; then
        echo "$side reported $(count "$work/$side.tsv") cases; $(count "$work/all.tsv") are in all three lists"
        failed=1
    fi
done

awk -F'\t' -v show="$reasons" '
    $3 != $5 { printf "DISAGREE  %s: slpc-rust %s, slpc-dart %s\n", $1, $3, $5; bad = 1 }
    $3 == $5 && $3 != $2 { printf "BOTH WRONG  %s: manifest %s, both say %s\n", $1, $2, $3; bad = 1 }
    show == "true" && $3 != "accept" { printf "%s  (%s)\n  slpc-rust: %s\n  slpc-dart: %s\n", $1, $3, $4, $6 }
    END { exit bad }
' "$work/all.tsv" || failed=1

if (( failed )); then
    exit 1
fi
echo "$(count "$work/all.tsv") cases: slpc-rust and slpc-dart agree with each other and with the manifest."
