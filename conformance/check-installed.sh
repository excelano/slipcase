#!/bin/bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
family="$(cd "$here/../.." && pwd)"

work="$(mktemp -d)"
trap 'for w in "$work"/src-*; do [[ -d "$w" ]] && git -C "$(cat "$w.repo")" worktree remove --force "$w"; done; rm -rf "$work"' EXIT
target="${CHECK_INSTALLED_TARGET:-$HOME/.cache/cargo-target/check-installed}"

failures=0
fail() { echo "FAIL  $*"; failures=$((failures + 1)); }

mkdir -p "$work/apt/lists/partial" "$work/apt/cache/archives/partial"
apt_options=(-o "Dir::State::Lists=$work/apt/lists" -o "Dir::Cache=$work/apt/cache"
    -o Debug::NoLocking=1 -o "APT::Sandbox::User=$(id -un)")
apt-get "${apt_options[@]}" update -qq

candidate() { apt-cache "${apt_options[@]}" policy "$1" | awk '/Candidate:/ { print $2 }'; }

from_deb() {
    local package="$1" version
    version="$(candidate "$package")"
    [[ -n "$version" && "$version" != "(none)" ]] || { fail "$package: not in any apt source on this machine"; return 1; }
    (cd "$work" && apt-get "${apt_options[@]}" download -qq "$package=$version")
    mkdir -p "$work/deb-$package"
    dpkg-deb -x "$work/${package}_"*.deb "$work/deb-$package"
    echo "$version"
}

source_tree() {
    local repo="$1" tag="$2" name="$3"
    local tree="$work/src-$name"
    echo "$repo" > "$tree.repo"
    git -C "$repo" worktree add --quiet --detach "$tree" "$tag"
    git -C "$tree" submodule update --init --quiet 2>/dev/null || true
    echo "$tree"
}

cli_channels() {
    local package="$1" crate="$2" repo="$3" member="$4" bin="$5"
    shift 5
    local version
    version="$(from_deb "$package")" || return 0
    local upstream="${version%-*}"
    local tree
    tree="$(source_tree "$repo" "v$upstream" "$package")"
    cargo install --quiet --locked --root "$work/source-$package" --target-dir "$target" --path "$tree/$member" "$@"
    cargo install --quiet --locked --root "$work/crate-$package" --target-dir "$target" --version "$upstream" "$crate" "$@"
    printf '%s\t%s\t%s\t%s\n' "$package" "$upstream" "$bin" "$work/source-$package/bin/$bin" >> "$work/channels"
    printf '%s\t%s\t%s\t%s\n' "$package" deb "$bin" "$work/deb-$package/usr/bin/$bin" >> "$work/channels"
    printf '%s\t%s\t%s\t%s\n' "$package" crate "$bin" "$work/crate-$package/bin/$bin" >> "$work/channels"
}

cli_channels slipcase slipcase "$family/slpc-rust" slipcase slipcase
cli_channels slipql slipql "$family/slipql" . slipql
cli_channels fileroom fileroom "$family/fileroom" fileroom fileroom --features cli

python3 "$here/generate.py" > /dev/null
cases="$here/cases"
cargo run --quiet --release --manifest-path "$family/fileroom/Cargo.toml" -p corpus -- --count 60 "$work/records" > /dev/null

observe() {
    local package="$1" bin="$2" out="$3"
    "$bin" --version > "$out"
    case "$package" in
        slipcase)
            (cd "$cases" && find . -type f | sort | while read -r f; do
                local said status=0
                said="$("$bin" validate "$f" 2>&1)" || status=$?
                printf '%s\t%s\t%s\n' "$f" "${said%%$'\n'*}" "$status"
            done) >> "$out"
            ;;
        slipql)
            "$bin" -r "$cases" --mode tsv -e 'select @path, slipcase_version, content.file' >> "$out" 2>&1
            "$bin" -r "$work/records/shares" --mode tsv -e 'select @path, records.kind, records.id' >> "$out" 2>&1
            ;;
        fileroom)
            (cd "$work/records" && find shares -name '*.slpc' | sort | xargs "$bin" check) >> "$out" 2>&1 || true
            ;;
    esac
}

while IFS=$'\t' read -r package channel bin path; do
    if [[ ! -x "$path" ]]; then
        fail "$package $channel: no $bin at $path"
        continue
    fi
    observe "$package" "$path" "$work/observed-$package-$channel"
    (( $(wc -l < "$work/observed-$package-$channel") > 10 )) || fail "$package $channel: it answered almost nothing"
done < "$work/channels"

for package in $(cut -f1 "$work/channels" | sort -u); do
    reference="$(awk -F'\t' -v p="$package" '$1 == p && $2 != "deb" && $2 != "crate" { print $2; exit }' "$work/channels")"
    for channel in deb crate; do
        if cmp -s "$work/observed-$package-$reference" "$work/observed-$package-$channel"; then
            echo "ok    $package $reference: the $channel build answers as the source build does"
        else
            fail "$package $reference: the $channel build differs from the source build:"
            diff "$work/observed-$package-$reference" "$work/observed-$package-$channel" | head -n 10
        fi
    done
done

desktop() {
    local package="$1" bin="$2" version
    version="$(from_deb "$package")" || return 0
    local path="$work/deb-$package/usr/bin/$bin"
    [[ -x "$path" ]] || { fail "$package $version: the package holds no usr/bin/$bin"; return 0; }
    local missing
    missing="$(ldd "$path" | awk '/not found/ { print $1 }' | tr '\n' ' ')"
    if [[ -n "$missing" ]]; then
        fail "$package $version: $bin needs libraries this machine lacks: $missing"
    else
        echo "ok    $package $version: every library $bin links resolves"
    fi
}

desktop slipcase-open slipcase-open
desktop slipcase-desktop slipcase-desktop
desktop slipcase-query slipcase-query
desktop slipcase-fileroom slipcase-fileroom

if (( failures )); then
    echo "$failures failure(s)"
    exit 1
fi
