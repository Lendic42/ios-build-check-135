#!/bin/bash
set -euo pipefail

usage() {
    printf 'Usage: %s <Telegram-iOS checkout> <official release tag or commit> <patch> [<overlay patch> ...] [--write <new patch>]\n' "$0" >&2
    exit 2
}

[[ $# -ge 3 ]] || usage
checkout=$1
ref=$2
shift 2
patches=()
destination=
while [[ $# -gt 0 ]]; do
    case "$1" in
        --write)
            [[ $# -eq 2 && -n "$2" ]] || usage
            destination=$2
            shift 2
            ;;
        --*) usage ;;
        *)
            if [[ ! -f "$1" ]]; then
                printf 'Patch not found: %s\n' "$1" >&2
                exit 2
            fi
            patches+=("$(cd "$(dirname "$1")" && pwd)/$(basename "$1")")
            shift
            ;;
    esac
done
[[ ${#patches[@]} -gt 0 ]] || usage

base=$(git -C "$checkout" rev-parse --verify "$ref^{commit}")
index_dir=$(mktemp -d "${TMPDIR:-/tmp}/lendicgram-update.XXXXXXXX")
trap 'rm -f -- "$index_dir/index" "$index_dir/index.lock" "$index_dir/apply.log" "$index_dir/result.patch"; rmdir -- "$index_dir"' EXIT
export GIT_INDEX_FILE="$index_dir/index"
git -C "$checkout" read-tree "$base"
printf 'Telegram base: %s (%s)\n' "$ref" "$base"
for patch_file in "${patches[@]}"; do
    printf 'Checking %s\n' "$(basename "$patch_file")"
    if git -C "$checkout" apply --cached --check "$patch_file" > "$index_dir/apply.log" 2>&1; then
        git -C "$checkout" apply --cached "$patch_file" >> "$index_dir/apply.log" 2>&1
        printf 'Patch applies directly.\n'
    elif git -C "$checkout" apply --cached --3way "$patch_file" > "$index_dir/apply.log" 2>&1; then
        printf 'Patch merges cleanly with Git three-way merge. Review the merged diff before building.\n'
    else
        printf 'Patch requires manual adaptation: %s\n' "$(basename "$patch_file")" >&2
        cat "$index_dir/apply.log" >&2
        exit 1
    fi
done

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
