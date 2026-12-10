#!/usr/bin/env bash
# SPDX-FileCopyrightText: Contributors to the IronCore project
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

engine=${1:?container engine required}
image=${2:?dashboard image required}
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
config="$root/cluster/local/dashboard"
revision=$(cat "$config/source-revision")
source_repo=${DASHBOARD_SOURCE_DIR:-https://github.com/hardikdr/dashboard.git}

mkdir -p "$root/.tmp"
workspace=$(mktemp -d "$root/.tmp/dashboard-build.XXXXXXXX")
trap 'rm -rf -- "$workspace"' EXIT

# Start from Git objects, not a local worktree that could contain credentials.
git -C "$workspace" init -q
git -C "$workspace" fetch -q --depth=1 --no-tags "$source_repo" "$revision"
test "$(git -C "$workspace" rev-parse FETCH_HEAD)" = "$revision"
mkdir "$workspace/src"
git -C "$workspace" archive FETCH_HEAD | tar -xf - -C "$workspace/src"
# Use the temporary repository explicitly; the build context sits under Box.
git -C "$workspace/src" --git-dir="$workspace/.git" --work-tree="$workspace/src" apply "$config/box-runtime.patch"
"$engine" build --target dashboard -t "$image" "$workspace/src"
