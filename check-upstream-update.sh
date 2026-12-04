#!/bin/bash
set -euo pipefail

if [[ $# != 3 && ( $# != 5 || "$4" != --write ) ]]; then
    printf 'Usage: %s <Telegram-iOS checkout> <official release tag or commit> <LendicGram patch> [--write <new patch>]\n' "$0" >&2
    exit 2
fi

checkout=$1
ref=$2
patch_file=$(cd "$(dirname "$3")" && pwd)/$(basename "$3")
destination=${5:-}
[[ -f "$patch_file" ]]
base=$(git -C "$checkout" rev-parse --verify "$ref^{commit}")
index_dir=$(mktemp -d "${TMPDIR:-/tmp}/lendicgram-update.XXXXXXXX")
trap 'rm -f -- "$index_dir/index" "$index_dir/index.lock" "$index_dir/apply.log" "$index_dir/result.patch"; rmdir -- "$index_dir"' EXIT
export GIT_INDEX_FILE="$index_dir/index"
git -C "$checkout" read-tree "$base"
printf 'Telegram base: %s (%s)\n' "$ref" "$base"
if git -C "$checkout" apply --cached --check "$patch_file" > "$index_dir/apply.log" 2>&1; then
    printf 'Patch applies directly.\n'
    if [[ -n "$destination" ]]; then
        git -C "$checkout" apply --cached "$patch_file"
    fi
elif git -C "$checkout" apply --cached --3way "$patch_file" > "$index_dir/apply.log" 2>&1; then
    printf 'Patch merges cleanly with Git three-way merge. Review the merged diff before building.\n'
else
    printf 'Patch requires manual adaptation.\n' >&2
    awk '/with conflicts|^error:|^U /' "$index_dir/apply.log" >&2
    exit 1
fi

if [[ -n "$destination" ]]; then
    git -C "$checkout" diff --cached --binary --full-index "$base" > "$index_dir/result.patch"
    if [[ ! -s "$index_dir/result.patch" ]]; then
        printf 'The target already contains these changes.\n'
        exit 0
    fi
    git -C "$checkout" read-tree "$base"
    git -C "$checkout" apply --cached --check "$index_dir/result.patch"
    (set -o noclobber; cat "$index_dir/result.patch" > "$destination")
    printf 'Wrote verified patch: %s\n' "$destination"
fi
