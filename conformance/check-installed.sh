#!/bin/bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
family="$(cd "$here/../.." && pwd)"

windows=""
mac=""
for arg in "$@"; do
    case "$arg" in
        --windows) windows=winwork ;;
        --mac) mac=macmini ;;
        *) echo "usage: check-installed.sh [--windows] [--mac]" >&2; exit 2 ;;
    esac
done

work="$(mktemp -d)"
xvfb=""
trap '[[ -n "$xvfb" ]] && kill "$xvfb" 2> /dev/null; for w in "$work"/src-*; do [[ -d "$w" ]] && git -C "$(cat "$w.repo")" worktree remove --force "$w"; done; rm -rf "$work"' EXIT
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

while IFS=$'\t' read -r package channel bin path; do
    if [[ ! -x "$path" ]]; then
        fail "$package $channel: no $bin at $path"
        continue
    fi
    "$here/observe.sh" "$package" "$path" "$cases" "$work/records" > "$work/observed-$package-$channel"
    (( $(wc -l < "$work/observed-$package-$channel") > 10 )) || fail "$package $channel: it answered almost nothing"
done < "$work/channels"

for package in $(cut -f1 "$work/channels" | sort -u); do
    reference="$(awk -F'\t' -v p="$package" '$1 == p && $2 != "deb" && $2 != "crate" { print $2; exit }' "$work/channels")"
    for channel in deb crate; do
        if cmp -s "$work/observed-$package-$reference" "$work/observed-$package-$channel"; then
            echo "ok    $package $reference: the $channel build answers as the source build does"
        else
            fail "$package $reference: the $channel build differs from the source build:"
            diff "$work/observed-$package-$reference" "$work/observed-$package-$channel" | head -n 10 || true
        fi
    done
done

Xvfb -displayfd 3 -nolisten tcp 3> "$work/display" 2> /dev/null &
xvfb=$!
for _ in $(seq 50); do [[ -s "$work/display" ]] && break; sleep 0.1; done
[[ -s "$work/display" ]] || { echo "Xvfb did not start" >&2; exit 1; }
display=":$(head -n 1 "$work/display")"

isolated() {
    local home="$work/home"
    mkdir -p "$home"/{config,data,state,cache,runtime}
    chmod 700 "$home/runtime"
    exec env -u WAYLAND_DISPLAY DISPLAY="$display" WINIT_UNIX_BACKEND=x11 HOME="$home" \
        XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" XDG_STATE_HOME="$home/state" \
        XDG_CACHE_HOME="$home/cache" XDG_RUNTIME_DIR="$home/runtime" "$@"
}

window() {
    local label="$1" path="$2" opened="$3" log
    log="$work/launch-${label// /-}.log"
    isolated "$path" "$opened" > "$log" 2>&1 &
    local pid=$! last=0 same=0 now
    for _ in $(seq 150); do
        kill -0 "$pid" 2> /dev/null || break
        now="$(awk '$6 ~ /\.so/ { print $6 }' "/proc/$pid/maps" 2> /dev/null | sort -u | wc -l)"
        if (( now == last && now > 0 )); then
            (( ++same >= 10 )) && break
        else
            same=0
        fi
        last=$now
        sleep 0.2
    done
    if ! kill -0 "$pid" 2> /dev/null; then
        wait "$pid" 2> /dev/null || true
        fail "$label: exited at start rather than opening a window:"
        tail -n 5 "$log"
        return 0
    fi
    kill "$pid" 2> /dev/null || true
    wait "$pid" 2> /dev/null || true
    if (( last < 20 )); then
        fail "$label: only $last libraries mapped, too few for a window that has drawn"
    else
        echo "ok    $label: opens a window and stays up ($last libraries mapped)"
    fi
}

desktop() {
    local package="$1" bin="$2" opened="$3" version
    version="$(from_deb "$package")" || return 0
    local path="$work/deb-$package/usr/bin/$bin"
    [[ -x "$path" ]] || { fail "$package $version: the package holds no usr/bin/$bin"; return 0; }
    local missing
    missing="$(ldd "$path" | awk '/not found/ { print $1 }' | tr '\n' ' ')"
    if [[ -n "$missing" ]]; then
        fail "$package $version: $bin needs libraries this machine lacks: $missing"
        return 0
    fi
    echo "ok    $package $version: every library $bin links resolves"
    printf '%s\t%s\n' "$package" "${version%-*}" >> "$work/desktop-versions"
    if [[ -z "$opened" ]]; then
        if (isolated "$path" --version) > /dev/null 2>&1 && (isolated "$path" policy) > /dev/null 2>&1; then
            echo "ok    $package $version: $bin runs --version and policy"
        else
            fail "$package $version: $bin fails --version or policy"
        fi
    else
        window "$package $version" "$path" "$opened"
    fi
}

mkdir -p "$work/empty"
desktop slipcase-open slipcase-open ""
desktop slipcase-desktop slipcase-desktop "$cases/accept/minimal.slpc"
desktop slipcase-query slipcase-query "$work/empty"
desktop slipcase-fileroom slipcase-fileroom "$work/records"

released() { awk -F'\t' -v p="$1" '$1 == p { print $2; exit }' "$work/desktop-versions" "$work/channels"; }

compare() {
    local package="$1" channel="$2" observed="$3" reference
    reference="$(awk -F'\t' -v p="$package" '$1 == p && $2 != "deb" && $2 != "crate" { print $2; exit }' "$work/channels")"
    if cmp -s "$work/observed-$package-$reference" "$observed"; then
        echo "ok    $package $reference: the $channel build answers as the source build does"
    else
        fail "$package $reference: the $channel build differs from the source build:"
        diff -a "$work/observed-$package-$reference" "$observed" | head -n 10 || true
    fi
}

on_windows() {
    local host="$1"
    win() { ssh -n "$host" "$@" 2> /dev/null | tr -d '\r'; }
    winget_quiet=(--source winget --exact --silent --accept-package-agreements --accept-source-agreements)
    store_quiet=(--source msstore --silent --force --accept-package-agreements --accept-source-agreements)

    mkdir -p "$work/bundle"
    cp -r "$cases" "$work/records" "$here/observe.sh" "$here"/windows/*.ps1 "$work/bundle/"
    tar czf "$work/bundle.tgz" -C "$work/bundle" .
    win 'rmdir /s /q slpc-installed 2>nul' || true
    win 'mkdir slpc-installed' > /dev/null
    scp -q "$work/bundle.tgz" "$host:slpc-installed/"
    win '"C:\Program Files\Git\bin\bash.exe" -lc "cd ~/slpc-installed && tar xzf bundle.tgz"'

    local id package bin
    while read -r id package bin; do
        local had
        had="$(win "winget list --id $id ${winget_quiet[*]:0:2}" | grep -c -i "$id" || true)"
        if (( had )); then
            win "winget upgrade --id $id ${winget_quiet[*]}" > /dev/null || true
        else
            win "winget install --id $id ${winget_quiet[*]}" > /dev/null || true
        fi
        win "\"C:\Program Files\Git\bin\bash.exe\" -lc \"cd ~/slpc-installed && ./observe.sh $package ~/AppData/Local/Microsoft/WinGet/Links/$bin.exe cases records\"" > "$work/observed-$package-winget"
        compare "$package" winget "$work/observed-$package-winget"
        (( had )) || win "winget uninstall --id $id ${winget_quiet[*]:0:3}" > /dev/null || true
    done <<'LIST'
Excelano.slipcase-cli slipcase slipcase
Excelano.slipql slipql slipql
LIST

    local store family app image name
    while read -r store family app image package; do
        name="${family%%_*}"
        local had version
        had="$(win "powershell -NoProfile -Command \"(Get-AppxPackage $name).Version\"")"
        [[ "$had" == "$(released "$package").0" ]] || win "winget install --id $store ${store_quiet[*]}" > /dev/null || true
        version="$(win "powershell -NoProfile -Command \"(Get-AppxPackage $name).Version\"")"
        if [[ "$version" != "$(released "$package").0" ]]; then
            fail "$package: the Microsoft Store installs ${version:-nothing}, not $(released "$package")"
        elif [[ "$image" == slipcase-open ]]; then
            local said
            said="$(win "powershell -NoProfile -ExecutionPolicy Bypass -File slpc-installed\\alias.ps1 $image")"
            if [[ "$(head -n 1 <<< "$said")" == "$image $(released "$package")" && "$(tail -n 1 <<< "$said")" == "exit 0 " ]]; then
                echo "ok    $package $version: the Store build runs --version and policy"
            else
                fail "$package $version: the Store build fails --version or policy: $(head -n 1 <<< "$said")"
            fi
        else
            local seen
            seen="$(win "powershell -NoProfile -ExecutionPolicy Bypass -File slpc-installed\\launch.ps1 $family $app $image")"
            if [[ "$seen" == window$'\t'* ]]; then
                echo "ok    $package $version: the Store build opens a window (${seen#*$'\t'})"
            else
                fail "$package $version: the Store build opens no window: $seen"
            fi
        fi
        [[ -n "$had" ]] || win "powershell -NoProfile -Command \"Get-AppxPackage $name | Remove-AppxPackage\"" > /dev/null || true
    done <<'LIST'
9P5M97FB1HDW Excelano.SlipcaseOpen_nbxmgv0sk86m4 SlipcaseOpen slipcase-open slipcase-open
9MVPSVT3ZV3V Excelano.Slipcase_nbxmgv0sk86m4 Slipcase slipcase-desktop slipcase-desktop
9NCPS73RST80 Excelano.SlipcaseQuery_nbxmgv0sk86m4 SlipcaseQuery slipcase-query slipcase-query
9NLMJV0K4HSQ Excelano.SlipcaseFileroom_nbxmgv0sk86m4 SlipcaseFileroom slipcase-fileroom slipcase-fileroom
LIST
    win 'rmdir /s /q slpc-installed' || true
}

on_mac() {
    local host="$1" version
    version="$(released slipcase-open)"
    local said
    said="$(ssh "$host" bash -s -- "$version" <<'MAC' 2>&1
set -u
version="$1"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
cd "$dir"
curl -sSfLo open.zip "https://github.com/excelano/slipcase-open/releases/download/v$version/slipcase-open-$version-macos.zip" || { echo "FAIL  no zip for $version"; exit; }
unzip -q open.zip
app="Slipcase Open.app"
codesign --verify --deep --strict "$app" 2> /dev/null && echo "ok    signature" || echo "FAIL  signature"
spctl --assess --type execute -vv "$app" 2>&1 | grep -q 'source=Notarized Developer ID' && echo "ok    notarized" || echo "FAIL  Gatekeeper does not accept it as notarized"
xcrun stapler validate "$app" > /dev/null 2>&1 && echo "ok    stapled" || echo "FAIL  no stapled ticket"
for f in "$app"/Contents/MacOS/*; do
    [[ "$(lipo -archs "$f")" == "x86_64 arm64" ]] && echo "ok    ${f##*/} is universal" || echo "FAIL  ${f##*/} is $(lipo -archs "$f")"
done
[[ "$("$app/Contents/MacOS/slipcase-open" --version)" == "slipcase-open $version" ]] && echo "ok    --version" || echo "FAIL  --version"
"$app/Contents/MacOS/slipcase-open" policy > /dev/null && echo "ok    policy" || echo "FAIL  policy"
MAC
)"
    while IFS= read -r line; do
        case "$line" in
            ok*) echo "ok    slipcase-open $version macOS zip: ${line#ok    }" ;;
            *) fail "slipcase-open $version macOS zip: ${line#FAIL  }" ;;
        esac
    done <<< "$said"
}

[[ -z "$windows" ]] || on_windows "$windows"
[[ -z "$mac" ]] || on_mac "$mac"

if (( failures )); then
    echo "$failures failure(s)"
    exit 1
fi
