# SPDX-FileCopyrightText: Contributors to the IronCore project
# SPDX-License-Identifier: Apache-2.0

setup() {
  cd "$BATS_TEST_DIRNAME/.."
  export LOG="$BATS_TEST_TMPDIR/log"
  export KIND_CLUSTER_NAME=test-box
  unset DASHBOARD_ENABLED DASHBOARD_IMAGE DASHBOARD_SOURCE_DIR
  for tool in cre kind kubectl; do
    cat >"$BATS_TEST_TMPDIR/$tool" <<'STUB'
#!/usr/bin/env bash
tool=${0##*/}
case "$tool $*" in
  'kind get clusters') echo test-box ;;
  'kubectl config current-context') echo "${TEST_CONTEXT:-kind-test-box}" ;;
  *'get secret ironcore-dashboard-auth'*) exit 0 ;;
  *'apply -f -'*) cat >/dev/null ;;
esac
printf '%s %s\n' "$tool" "$*" >>"$LOG"
STUB
    chmod +x "$BATS_TEST_TMPDIR/$tool"
  done
}

box_make() {
  make --no-print-directory "$@" CRE="$BATS_TEST_TMPDIR/cre" LOCALBIN="$BATS_TEST_TMPDIR" \
    KIND="$BATS_TEST_TMPDIR/kind" KUBECTL="$BATS_TEST_TMPDIR/kubectl"
}

@test "ordinary Box bootstrap installs dashboard after IronCore; opt-out avoids it" {
  run box_make -n up
  [ "$status" -eq 0 ]
  [[ "$output" == *'local/libvirt-provider'*'make dashboard'* ]]
  run box_make -n up DASHBOARD_ENABLED=0
  [ "$status" -eq 0 ]
  [[ "$output" != *'make dashboard'* ]]
}

@test "prebuilt Box dashboard image is loaded before rollout in the target context" {
  run box_make dashboard DASHBOARD_IMAGE=review/dashboard:test
  [ "$status" -eq 0 ]
  [[ "$(cat "$LOG")" == *'kind --name test-box load docker-image review/dashboard:test'*'apply -f -'*'rollout status deployment/ironcore-dashboard'* ]]
  ! grep -q '^cre build' "$LOG"
}

@test "dashboard does not install against the wrong context" {
  export TEST_CONTEXT=other
  run box_make dashboard DASHBOARD_IMAGE=review/dashboard:test
  [ "$status" -ne 0 ]
  ! grep -Eq 'load docker-image|apply|rollout' "$LOG"
}

@test "dashboard port-forward binds only to localhost in the chosen Box context" {
  run box_make dashboard-forward
  [ "$status" -eq 0 ]
  grep -Fxq 'kubectl --context kind-test-box -n ironcore-dashboard port-forward --address 127.0.0.1 deployment/ironcore-dashboard 8080:8080' "$LOG"
}

@test "pinned source is patched inside the container build context" {
  [ -n "${DASHBOARD_TEST_SOURCE:-}" ] || skip "Set DASHBOARD_TEST_SOURCE to a Git repo with the pinned dashboard revision"
  cat >"$BATS_TEST_TMPDIR/build-engine" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1 $2 $3" == "build --target dashboard" ]]
grep -q -- '--mode ironcore-local --outDir dist' "$6/Dockerfile"
grep -q 'Box requires its in-cluster ServiceAccount' "$6/backend/lib/ironcore/runtime.js"
test ! -e "$6/.git"
test ! -e "$6/hack/ironcore-dev-target.json"
STUB
  chmod +x "$BATS_TEST_TMPDIR/build-engine"
  run env DASHBOARD_SOURCE_DIR="$DASHBOARD_TEST_SOURCE" hack/build-dashboard.sh "$BATS_TEST_TMPDIR/build-engine" ironcore-dashboard:box-test
  [ "$status" -eq 0 ]
}
