#!/bin/bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
family="$(cd "$here/../.." && pwd)"
rust="${SLPC_RUST:-$family/slpc-rust}"
dart="${SLPC_DART:-$family/slpc-dart}"
open="${SLIPCASE_OPEN:-$family/slipcase-desktop/slipcase-open}"
slipql_dir="${SLIPQL:-$family/slipql}"
fileroom_dir="${FILEROOM:-$family/fileroom}"
app="${SLIPCASE_FILEROOM:-$family/slipcase-fileroom}"

for dir in "$rust" "$dart" "$open" "$slipql_dir" "$fileroom_dir" "$app"; do
    [[ -d "$dir" ]] || { echo "hand-off: no checkout at $dir" >&2; exit 2; }
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

built() {
    local manifest="$1/Cargo.toml" name="$2"
    shift 2
    cargo build --quiet --release --manifest-path "$manifest" "$@"
    local target
    target="$(cargo metadata --no-deps --format-version 1 --manifest-path "$manifest" | jq -r .target_directory)"
    if [[ " $* " == *" --example "* ]]; then
        echo "$target/release/examples/$name"
    else
        echo "$target/release/$name"
    fi
}

slipcase="$(built "$rust" slipcase -p slipcase)"
slipcase_open="$(built "$open" slipcase-open)"
slipql="$(built "$slipql_dir" slipql)"
fileroom="$(built "$fileroom_dir" fileroom -p fileroom --features cli)"
corpus="$(built "$fileroom_dir" corpus -p corpus)"
capture="$(built "$app" capture --example capture)"

failures=0
fail() { echo "FAIL  $*"; failures=$((failures + 1)); }

in_order() {
    awk 'NR == FNR { want[++n] = $0; next } i < n && $0 == want[i + 1] { i++ } END { exit i < n }' "$1" "$2"
}

"$corpus" --count 20 "$work/records" > /dev/null
shares="$work/records/shares"
root="$work/records/root"

world="$work/world"
mkdir -p "$world"/{state,run,config,bin}
printf '#!/bin/sh\nprintf "edited through slipcase-open\\n" >> "$1"\n' > "$world/bin/xdg-open"
chmod +x "$world/bin/xdg-open"
in_world() {
    env HOME="$world" XDG_STATE_HOME="$world/state" XDG_RUNTIME_DIR="$world/run" \
        XDG_CONFIG_HOME="$world/config" LOCALAPPDATA="$world/state" \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent/no-bus \
        PATH="$world/bin:$PATH" "$@" < /dev/null
}

flyleaf() { "$slipcase" info "$1" > "$2"; }

shape_types() {
    printf '\043 a comment before everything\n'
    cat <<'EOF'
title = "Größe und Maß"   # a trailing comment
"ключ" = "значение"
count = 3
ratio = 0.5
flag = true
odt = 1979-05-27T07:32:00-08:00
odt_z = 1979-05-27T07:32:00.999999Z
ldt = 1979-05-27T07:32:00
ld = 1979-05-27
lt = 07:32:00.5

[nested.inner]
deep = [1, 2, 3]

[[people]]
name = "Ana"

[[people]]
name = "Bo"
EOF
}
query_types='count = 3 and ratio = 0.5 and flag = true and odt = 1979-05-27T07:32:00-08:00 and odt_z = 1979-05-27T07:32:00.999999Z and ldt = 1979-05-27T07:32:00 and ld = 1979-05-27 and lt = 07:32:00.5 and title = "Größe und Maß" and "ключ" = "значение" and nested.inner.deep contains 2'

shape_strings() {
    cat <<'EOF'
literal = 'C:\Users\nobody'
multi = """
two lines,
with "quotes" """
inline = { a = 1, b.c = "dotted" }
"日本語" = "値"

[[shelf.books]]
title = "Erste"

[[shelf.books]]
title = "Zweite"
EOF
}
query_strings="literal = 'C:\\Users\\nobody' and inline.a = 1 and inline.b.c = \"dotted\" and \"日本語\" = \"値\""

shape_bare() {
    printf 'title = "x"\n'
}
query_bare='title = "x"'

for stage in pack repack open capture; do mkdir -p "$work/stage-$stage"; done

hand_off() {
    local shape="$1" content="$2" query="$3"
    local dir="$work/$shape"
    mkdir -p "$dir"
    "shape_$shape" > "$dir/shape.toml"
    printf 'the content of %s\n' "$content" > "$dir/$content"
    local c="$dir/$content.slpc" label="$shape, \"$content\""

    (cd "$dir" && "$slipcase" pack "$content" --flyleaf shape.toml > /dev/null)
    flyleaf "$c" "$dir/packed.toml"
    in_order "$dir/shape.toml" "$dir/packed.toml" || fail "$label: pack lost or reordered a flyleaf line"
    "$slipcase" validate "$c" > /dev/null || fail "$label: not conformant after pack"
    cp "$c" "$work/stage-pack/$shape-$content.slpc"

    { printf 'handed_off = "repack"  \043 added by repack\n'; cat "$dir/packed.toml"; } > "$dir/edited.toml"
    "$slipcase" repack "$c" --flyleaf "$dir/edited.toml" > /dev/null
    flyleaf "$c" "$dir/repacked.toml"
    cmp -s "$dir/edited.toml" "$dir/repacked.toml" || fail "$label: repack did not write the flyleaf it was given"
    "$slipcase" validate "$c" > /dev/null || fail "$label: not conformant after repack"
    cp "$c" "$work/stage-repack/$shape-$content.slpc"

    in_world "$slipcase_open" open "$c" > "$dir/open.out" 2>&1 &
    local opened=$! session="" tries=0
    while (( tries < 100 )); do
        session="$(in_world "$slipcase_open" sessions 2>/dev/null | awk -v name="$content" 'index($0, name) && /write-back/ { print $1; exit }')"
        [[ -n "$session" ]] && break
        sleep 0.1
        tries=$((tries + 1))
    done
    if [[ -z "$session" ]]; then
        fail "$label: slipcase-open never wrote the edit back"
        kill "$opened" 2>/dev/null || true
    else
        in_world "$slipcase_open" close "$session" > /dev/null 2>&1 || fail "$label: slipcase-open would not close $session"
    fi
    wait "$opened" 2>/dev/null || true
    flyleaf "$c" "$dir/opened.toml"
    cmp -s "$dir/repacked.toml" "$dir/opened.toml" || fail "$label: slipcase-open changed the flyleaf"
    mkdir -p "$dir/out"
    "$slipcase" unpack "$c" --dest "$dir/out" > /dev/null
    [[ "$(tail -n 1 "$dir/out/$content")" == "edited through slipcase-open" ]] || fail "$label: the edit through slipcase-open did not reach the container"
    rm -rf "$dir/out"
    "$slipcase" validate "$c" > /dev/null || fail "$label: not conformant after slipcase-open"
    cp "$c" "$work/stage-open/$shape-$content.slpc"

    local filed="$shares/$shape-$content.slpc"
    cp "$c" "$filed"
    "$capture" "$root" "$filed" "GRS 1.1.001" > /dev/null || fail "$label: capture refused it"
    "$fileroom" check "$filed" > /dev/null || fail "$label: fileroom check refused it after capture"
    flyleaf "$filed" "$dir/captured.toml"
    in_order "$dir/opened.toml" "$dir/captured.toml" || fail "$label: capture lost or reordered a flyleaf line"
    "$slipcase" validate "$filed" > /dev/null || fail "$label: not conformant after capture"
    cp "$filed" "$work/stage-capture/$shape-$content.slpc"

    rm -rf "$dir/query"
    mkdir -p "$dir/query"
    cp "$filed" "$dir/query/"
    local rows
    rows="$("$slipql" "$dir/query" --mode tsv -e "select @path where handed_off = \"repack\" and records.kind = \"record\" and $query" | tail -n +2 | wc -l)"
    [[ "$rows" == 1 ]] || fail "$label: slipql found $rows rows where the flyleaf's own values should give 1"
    rm -f "$dir/shape.toml" "$dir/$content" "$c"
}

for content in "Bericht März 2026.txt" "名前 with spaces.md" "plain.csv"; do
    hand_off types "$content" "$query_types"
done
hand_off strings "Ünïcödé name.txt" "$query_strings"
hand_off bare "a b.txt" "$query_bare"

for stage in pack repack open capture; do
    while IFS=$'\t' read -r name verdict _; do
        [[ "$verdict" == accept ]] || fail "slpc-dart says $verdict for $name after $stage"
    done < <(cd "$dart" && dart run --verbosity=error tool/verdicts.dart --files "$work/stage-$stage")
done

cases="$here/cases"
python3 "$here/generate.py" > /dev/null
"$slipql" -r "$cases" --mode tsv -e 'select @path' > "$work/rows" 2> "$work/notes"
tail -n +2 "$work/rows" | sort > "$work/returned"
sed -n 's/^note: skipped \([^:]*\): .*/\1/p' "$work/notes" | sort > "$work/skipped"
(cd "$cases" && find . -name '*.slpc' -type f | sed 's|^\./||' | sort) > "$work/scanned"
sort "$work/returned" "$work/skipped" > "$work/seen"
while read -r both; do fail "slipql both returned and skipped $both"; done < <(comm -12 "$work/returned" "$work/skipped")
cmp -s "$work/seen" "$work/scanned" || fail "slipql's rows and skips do not account for every .slpc case once"
while read -r lost; do fail "slipql skipped the conformant case $lost"; done < <(grep '^accept/' "$work/scanned" | comm -23 - "$work/returned")
while read -r shown; do fail "slipql returned the undetermined case $shown"; done < <(grep '^undetermined/' "$work/scanned" | comm -23 - "$work/skipped")

if (( failures )); then
    echo "$failures failure(s)"
    exit 1
fi
echo "hand-off: 5 containers passed pack, repack, slipcase-open, capture, slipql and slpc-dart; slipql accounted for $(wc -l < "$work/scanned" | tr -d ' ') corpus cases."
