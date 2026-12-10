#!/usr/bin/env bash
# SPDX-FileCopyrightText: Contributors to the IronCore project
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

kubectl=${1:?kubectl required}
context=${2:?context required}
image=${3:?image required}
config=cluster/local/dashboard
# Only a local Docker/Podman image tag is accepted; never interpolate arbitrary YAML.
[[ $image =~ ^[a-zA-Z0-9._:/-]+$ ]] || { echo "Invalid local dashboard image: $image" >&2; exit 1; }

k=("$kubectl" --context "$context")
"${k[@]}" create namespace ironcore-dashboard --dry-run=client -o yaml | "${k[@]}" apply -f -

# Create a distinct random login key and signing secret on first install.
# Only NotFound is ignored: permission or transport errors must stop installation.
existing=$("${k[@]}" -n ironcore-dashboard get secret ironcore-dashboard-auth --ignore-not-found -o name)
if [[ -z $existing ]]; then
    umask 077
    dir=$(mktemp -d)
    trap 'rm -rf -- "$dir"' EXIT
    openssl rand -hex 32 >"$dir/loginKey"
    openssl rand -hex 64 >"$dir/sessionSecret"
    "${k[@]}" -n ironcore-dashboard create secret generic ironcore-dashboard-auth \
        --from-file="loginKey=$dir/loginKey" --from-file="sessionSecret=$dir/sessionSecret"
fi

"${k[@]}" kustomize "$config" |
    sed "s|image: ironcore-dashboard:box$|image: $image|" |
    "${k[@]}" apply -f -
"${k[@]}" -n ironcore-dashboard rollout status deployment/ironcore-dashboard --timeout=240s
