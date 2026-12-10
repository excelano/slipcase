#!/bin/bash
# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)

set -eu
export LC_ALL=C

package="$1" bin="$2" cases="$3" records="$4"

"$bin" --version
case "$package" in
    slipcase)
        (cd "$cases" && find . -type f | sort | while read -r f; do
            status=0
            said="$("$bin" validate "$f" 2>&1)" || status=$?
            printf '%s\t%s\t%s\n' "$f" "${said%%$'\n'*}" "$status"
        done)
        ;;
    slipql)
        "$bin" -r "$cases" --mode tsv -e 'select @path, slipcase_version, content.file' 2>&1
        "$bin" -r "$records/shares" --mode tsv -e 'select @path, records.kind, records.id' 2>&1
        ;;
    fileroom)
        (cd "$records" && find shares -name '*.slpc' | sort | xargs "$bin" check) 2>&1 || true
        ;;
esac
