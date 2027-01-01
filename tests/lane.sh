#!/usr/bin/env bash
# Exercise an external installation with a host profile and a separate caller.
set -eu
export INSTALL="$(pwd -P)"
lane="$INSTALL/tools/scripts/agent/openproblem/lane.sh"
root=$(mktemp -d)
root=$(cd "$root" && pwd -P)
trap 'rm -rf "$root"' EXIT
export TRURETURING_AGENT_HOST_ROOT="$root/host checkout" LANE_FLIGHT_PREFIX=session
export LANE_SCRATCH="$root/scratch" LANE_WORKTREE="lane tree" LANE_REV_WORKTREE_PREFIX="review tree"
export LANE_RUNS_ROOT="$root/runs" PATH="$root/bin:$PATH" LOG="$root/log"
export SSHX_PLUGIN_ROOT="$root/plugins" DISPATCH_GATE_ROUNDS=1 DISPATCH_GATE_SLEEP=0
profile="$TRURETURING_AGENT_HOST_ROOT/Meta/research-seat-attempt"
plugin="$SSHX_PLUGIN_ROOT/test/skills/sshx/scripts"
mkdir -p "$profile" "$plugin" "$root/bin" "$root/caller" "$LANE_SCRATCH/briefs" \
  "$TRURETURING_AGENT_HOST_ROOT/Meta/review-briefs" "$LANE_RUNS_ROOT/session-probe-demo/attempt-9"
cd "$root/caller"
export CALLER="$PWD"
mkdir "$LANE_WORKTREE" "review tree-arch" "review tree-qual" "review tree-tests"
echo target > "input file"
mkdir -p "$TRURETURING_AGENT_HOST_ROOT/Meta/research-deposit"
echo pinned > "$TRURETURING_AGENT_HOST_ROOT/Meta/research-deposit/mise.toml"
cat > "$root/bin/trureturing-research-deposit" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ $PWD == "$CALLER" && $# == 3 && $1 == --lane-status &&
   $2 == "$TRURETURING_AGENT_HOST_ROOT" && $3 == demo ]] || exit 69
echo "STATUS_FROM_CALLER"
exit "${LANE_STATUS_EXIT:-0}"
MOCK
chmod +x "$root/bin/trureturing-research-deposit"
echo pinned > "$TRURETURING_AGENT_HOST_ROOT/Meta/review-briefs/mise.toml"
cat > "$root/bin/mise" <<'MOCK'
#!/usr/bin/env bash
set -eu
host="$TRURETURING_AGENT_HOST_ROOT"
if [[ $1 == --quiet && $2 == -C && $3 == "$host/Meta/research-deposit" ]]; then
  [[ $4 == exec && $5 == http:trureturing-research-deposit && $6 == -- ]] || exit 68
  cd "$3"
  shift 6
  exec "$@"
fi
if [[ $1 == -C && $2 == "$host/Meta/review-briefs" ]]; then
  [[ ${14} == "$CALLER/lane tree" && ${16} == "$CALLER/input file" ]] || exit 70
  for name in architecture quality tests; do
    echo "$name" > "briefs/review-demo-$name.md"
  done
  exit 0
fi
[[ $1 == --quiet && $2 == -C && $3 == "$host/Meta/research-seat-attempt" ]] || exit 71
[[ $4 == run && $5 == dispatch-lane-seat && $6 == -- && $# == 11 ]] || exit 72
shift 6
[[ $1 == "$INSTALL" && $2 == demo && $LANE_FLIGHT_PREFIX == session ]] || exit 73
case "$3" in
  probe|build) [[ $4 == "$PWD/input file" && $5 == "$PWD/lane tree" ]] || exit 74 ;;
  arch|qual|tests) [[ $4 == "$LANE_SCRATCH/briefs/review-demo-"* && $5 == "$PWD/review tree-$3" ]] || exit 75 ;;
  *) exit 76 ;;
esac
echo "$3 $(<"$4")" >> "$LOG"
if [[ -n ${SEAT_ATTEMPT_BINARY:-} ]]; then
  exec "$SEAT_ATTEMPT_BINARY" --dispatch-lane-seat "$@"
fi
echo "RUNNER_EXIT=${RUNNER_STATUS:-0}"
[[ ${RUNNER_STATUS:-0} == 0 ]] || exit 3
MOCK
chmod +x "$root/bin/mise"
# With a local #412 binary, use the installed dispatch.sh and an isolated runner.
cat > "$plugin/run-codex-worker.sh" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ $SSHX_HOME == "$LANE_RUNS_ROOT" && $2 =~ ^[0-9a-f]{24}$ ]] || exit 77
mkdir -p "$SSHX_HOME/$2/attempt-$4"
exit "${RUNNER_STATUS:-0}"
MOCK
check() {
  local expected=$1 contains=$2 rc=0
  shift 2
  bash "$lane" "$@" > "$root/result" 2>&1 || rc=$?
  [[ $rc == "$expected" && $(<"$root/result") == *"$contains"* ]] || {
    cat "$root/result" >&2
    exit 1
  }
}
check 2 "missing dispatch-lane-seat" probe demo "input file"
echo old > "$profile/mise.toml"
check 2 "missing dispatch-lane-seat" build demo "input file"
echo '[tasks.dispatch-lane-seat]' > "$profile/mise.toml"
check 2 "brief not found" probe demo absent
[[ ! -e "$LOG" ]]
check 0 "RUNNER_EXIT=0" probe demo "input file"
if [[ -n ${SEAT_ATTEMPT_BINARY:-} ]]; then grep -q 'attempt=10$' "$root/result"; fi
check 0 "RUNNER_EXIT=0" probe demo "input file"
if [[ -n ${SEAT_ATTEMPT_BINARY:-} ]]; then grep -q 'attempt=11$' "$root/result"; fi
check 0 "RUNNER_EXIT=0" build demo "input file"
check 0 "RUNNER_EXIT=0" review demo 42 "input file"
RUNNER_STATUS=64 check 3 "RUNNER_EXIT=64" review demo 42 "input file" "qual tests"
[[ $(<"$LOG") == $'probe target\nprobe target\nbuild target\narch architecture\nqual quality\ntests tests\nqual quality' ]]
check 0 "STATUS_FROM_CALLER" status demo
LANE_STATUS_EXIT=37 check 37 "STATUS_FROM_CALLER" status demo
