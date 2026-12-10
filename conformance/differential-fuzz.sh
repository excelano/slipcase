#!/bin/bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
rust="${SLPC_RUST:-$here/../../slpc-rust}"
dart="${SLPC_DART:-$here/../../slpc-dart}"
cases=10000
seed=1
batch=2000
out="differential-findings"

while (( $# )); do
    case "$1" in
        --cases) cases="$2"; shift 2 ;;
        --seed) seed="$2"; shift 2 ;;
        --batch) batch="$2"; shift 2 ;;
        --out) out="$2"; shift 2 ;;
        *) echo "usage: differential-fuzz.sh [--cases N] [--seed S] [--batch B] [--out DIR]" >&2; exit 2 ;;
    esac
done

for dir in "$rust" "$dart"; do
    [[ -d "$dir" ]] || { echo "differential-fuzz: no checkout at $dir" >&2; exit 2; }
done

python3 "$here/generate.py" > /dev/null
cargo build --quiet --release --manifest-path "$rust/Cargo.toml" -p fuzz -p corpus
target="$(cargo metadata --format-version 1 --no-deps --manifest-path "$rust/Cargo.toml" | python3 -c 'import json, sys; print(json.load(sys.stdin)["target_directory"])')"
mkdir -p "$out"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

done_cases=0
round=0
disagreements=0
while (( done_cases < cases )); do
    n=$(( cases - done_cases < batch ? cases - done_cases : batch ))
    rm -rf "$work/mutants"
    "$target/release/fuzz" "$here" --cases "$n" --seed "$(( seed * 100000 + round ))" --write "$work/mutants" --out "$work/fuzz-out" > /dev/null
    "$target/release/corpus" "$here" --verdicts --files "$work/mutants" | sort > "$work/rust.tsv"
    (cd "$dart" && dart run --verbosity=error tool/verdicts.dart --files "$work/mutants") | sort > "$work/dart.tsv"
    join -t $'\t' "$work/rust.tsv" "$work/dart.tsv" | awk -F'\t' '$2 != $4' > "$work/differ.tsv"
    while IFS= read -r line; do
        name="$(cut -f1 <<< "$line")"
        kept="$out/round$round-$name"
        cp "$work/mutants/$name" "$kept"
        printf '%s\t%s\n' "$kept" "$(cut -f2- <<< "$line")" >> "$out/disagreements.tsv"
    done < "$work/differ.tsv"
    disagreements=$(( disagreements + $(wc -l < "$work/differ.tsv") ))
    done_cases=$(( done_cases + n ))
    round=$(( round + 1 ))
done

echo "$cases mutants, seed $seed: $disagreements disagreements"
if (( disagreements )); then
    echo "classes (slpc-rust verdict, slpc-dart verdict, count):"
    awk -F'\t' '{print $2 " / " $4}' "$out/disagreements.tsv" | sort | uniq -c | sort -rn
    echo "each kept container and both reasons are in $out/disagreements.tsv"
    exit 1
fi
