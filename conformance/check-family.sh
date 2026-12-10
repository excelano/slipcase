#!/bin/bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
family="$(cd "$here/../.." && pwd)"
fuzz=false
installed=false
for arg in "$@"; do
    case "$arg" in
        --fuzz) fuzz=true ;;
        --installed) installed=true ;;
        --all) fuzz=true; installed=true ;;
        *) echo "usage: check-family.sh [--fuzz] [--installed] [--all]" >&2; exit 2 ;;
    esac
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
no_swiftly="$(printf '%s' "$PATH" | tr ':' '\n' | grep -v swiftly | paste -sd:)"

passed=()
failed=()
step() {
    local name="$1" dir="$2"
    shift 2
    local log="$work/$(printf '%s' "$name" | tr -c 'A-Za-z0-9' '-').log"
    local started=$SECONDS
    if (cd "$dir" && "$@") > "$log" 2>&1; then
        printf 'ok    %-44s %4ss\n' "$name" $((SECONDS - started))
        passed+=("$name")
    else
        printf 'FAIL  %-44s %4ss\n' "$name" $((SECONDS - started))
        tail -n 25 "$log" | sed 's/^/      /'
        failed+=("$name")
    fi
}

step "slpc-rust" "$family/slpc-rust" cargo test --quiet --workspace
step "slipql" "$family/slipql" cargo test --quiet
step "fileroom" "$family/fileroom" cargo test --quiet --workspace --all-features
step "flyleaf" "$family/flyleaf" cargo test --quiet --workspace
step "slipcase-desktop" "$family/slipcase-desktop" cargo test --quiet --all-features
step "slipcase-open" "$family/slipcase-open" cargo test --quiet
step "slipcase-open, notification signature" "$family/slipcase-open" \
    dbus-run-session -- sh -c 'python3 "$1" & service=$!; sleep 1
        cargo test --quiet --lib notifications_reach_a_real_service -- --ignored; status=$?
        kill "$service"; exit "$status"' sh "$here/notification-service.py"
step "slipcase-query" "$family/slipcase-query" cargo test --quiet
step "slipcase-fileroom" "$family/slipcase-fileroom" cargo test --quiet --all-features
step "slpc-dart" "$family/slpc-dart" dart test
step "slipcase-viewer app" "$family/slipcase-viewer/app" env PATH="$no_swiftly" flutter test
step "slipcase-viewer office_view" "$family/slipcase-viewer/packages/office_view" env PATH="$no_swiftly" flutter test
step "slipcase-profiles tools" "$family/slipcase-profiles" python3 -m unittest discover -s tools -p 'test_*.py'

step "conformance: compare-implementations" "$here" ./compare-implementations.sh
step "conformance: hand-off" "$here" ./hand-off.sh
step "conformance: check-extraction" "$here" ./check-extraction.sh
step "conformance: check-catalogues" "$here" python3 check-catalogues.py
step "dublin: check-dublin" "$family/slipcase-profiles" python3 tools/check-dublin.py --examples

if $fuzz; then
    step "fuzz: slpc-rust against slpc-dart" "$here" \
        ./differential-fuzz.sh --out "$here/differential-findings"
    step "fuzz: slipql" "$family/slipql" \
        cargo run --quiet --release --manifest-path fuzz/Cargo.toml -- --cases 100000 --out "$work/slipql-fuzz"
fi
if $installed; then
    step "installed: Linux packages and crates" "$here" ./check-installed.sh
fi

echo "${#passed[@]} passed, ${#failed[@]} failed"
(( ${#failed[@]} == 0 ))
