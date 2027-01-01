#!/usr/bin/env bash
# One open-problem lane, as a callable pipeline instead of an orchestrator's working memory.
#
# The host's research-seat-attempt profile owns flight IDs, stage names, retries and verdicts.
# The installed agent supplies the dispatcher and generates the review briefs.
#
# usage:
#   lane.sh new      LANE                      create the worktree and print the branch
#   lane.sh probe    LANE BRIEF                dispatch the thinking seat
#   lane.sh build    LANE BRIEF                dispatch the implementation seat
#   lane.sh review   LANE PR TARGET [SEATS]    generate briefs and dispatch review seats (default all 3)
#   lane.sh verdicts LANE                      print the latest verdict of every seat of this lane
#   lane.sh status   LANE                      worktree, branch, remote head, PR and required checks
#
# LANE is the short name; the branch is lane/math/op-<LANE> and the worktree
# $HOME/trureturing-op-<LANE> by the repository's own convention, both overridable with
# LANE_BRANCH and LANE_WORKTREE.
#
# Exit codes include 2 for missing inputs, 3 for dispatch or runner failure and 4 for an unavailable
# review worktree. Dispatch waits for the runner's final exit marker.
set -uo pipefail

die() { printf 'lane: %s\n' "$*" >&2; exit "${2:-2}"; }
note() { printf 'lane: %s\n' "$*" >&2; }

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="${TRURETURING_AGENT_HOST_ROOT:-$(git rev-parse --show-toplevel)}"
[ -d "$REPO" ] || die "not inside a git repository"
SCRIPTS_ROOT="$(cd "$HERE/../../../.." && pwd -P)" || die "cannot locate installed agent"
GENREVIEW="$HERE/gen_review.py"

# The flight prefix must be unique per session or run directories collide silently.
: "${LANE_FLIGHT_PREFIX:=}"
[ -n "$LANE_FLIGHT_PREFIX" ] || die "set LANE_FLIGHT_PREFIX to a session-unique token (a generic flight name collides: RUN_DIR_COLLISION is silent and fast)"

: "${LANE_SCRATCH:=}"
[ -n "$LANE_SCRATCH" ] || die "set LANE_SCRATCH to the session scratchpad directory (gen_review.py writes briefs/ relative to the working directory, so running it elsewhere drops files into the repository work tree)"

lane_worktree() { printf '%s' "${LANE_WORKTREE:-$HOME/trureturing-op-$1}"; }
lane_branch()   { printf '%s' "${LANE_BRANCH:-lane/math/op-$1}"; }

absolute_path() { case "$1" in /*) printf '%s' "$1" ;; *) printf '%s/%s' "$PWD" "$1" ;; esac; }

dispatch_seat() {
  local lane="$1" role="$2" brief="$3" wt="$4" profile="$REPO/Meta/research-seat-attempt"
  [ -f "$brief" ] || die "brief not found: $brief"
  [ -d "$wt" ] || die "worktree not found: $wt"
  [ -s "$profile/mise.toml" ] && grep -Fqx '[tasks.dispatch-lane-seat]' "$profile/mise.toml" \
    || die "missing dispatch-lane-seat in $profile/mise.toml"
  # The component looks up tools/scripts/agent/seat/dispatch.sh under its first argument.
  mise --quiet -C "$profile" run dispatch-lane-seat -- "$SCRIPTS_ROOT" "$lane" "$role" \
    "$(absolute_path "$brief")" "$(absolute_path "$wt")"
}

cmd="${1:-}"; shift || true
case "$cmd" in
  new)
    lane="${1:-}"; [ -n "$lane" ] || die "usage: lane.sh new LANE"
    wt="$(lane_worktree "$lane")"
    if [ -d "$wt" ]; then note "worktree already present: $wt"; else
      make -C "$REPO" worktree KIND=math NAME="op-$lane" || die "make worktree failed" 3
    fi
    printf '%s\t%s\n' "$(lane_branch "$lane")" "$wt"
    ;;
  probe|build)
    lane="${1:-}"; brief="${2:-}"
    [ -n "$lane" ] && [ -n "$brief" ] || die "usage: lane.sh $cmd LANE BRIEF"
    dispatch_seat "$lane" "$cmd" "$brief" "$(lane_worktree "$lane")"
    ;;
  review)
    lane="${1:-}"; pr="${2:-}"; target="${3:-}"; seats="${4:-arch qual tests}"
    [ -n "$lane" ] && [ -n "$pr" ] && [ -n "$target" ] || die "usage: lane.sh review LANE PR TARGET [SEATS]"
    [ -f "$target" ] || die "target file not found: $target"
    [ -d "$LANE_SCRATCH" ] || die "LANE_SCRATCH is not a directory: $LANE_SCRATCH"
    target="$(absolute_path "$target")"
    wt="$(absolute_path "$(lane_worktree "$lane")")"
    ( cd "$LANE_SCRATCH" && python3 "$GENREVIEW" "$lane" "$pr" "$(lane_branch "$lane")" \
        "$wt" none "$target" architecture ) || die "gen_review.py failed" 3
    for seat in $seats; do
      case "$seat" in
        arch)  b="$LANE_SCRATCH/briefs/review-$lane-architecture.md" ;;
        qual)  b="$LANE_SCRATCH/briefs/review-$lane-quality.md" ;;
        tests) b="$LANE_SCRATCH/briefs/review-$lane-tests.md" ;;
        *) die "unknown seat '$seat' (arch|qual|tests)" ;;
      esac
      # Each seat gets its own worktree; sharing one is a known failure (seats must not share a build tree).
      swt="${LANE_REV_WORKTREE_PREFIX:-$HOME/trureturing-rev-$lane}-$seat"
      [ -d "$swt" ] || die "review worktree missing: $swt (create it detached at the delivered head first)" 4
      dispatch_seat "$lane" "$seat" "$b" "$swt" || exit $?
    done
    ;;
  verdicts)
    lane="${1:-}"; [ -n "$lane" ] || die "usage: lane.sh verdicts LANE"

    profile="$REPO/Meta/research-seat-attempt"
    [ -s "$profile/mise.toml" ] || die "missing $profile/mise.toml"
    exec mise --quiet -C "$profile" exec http:trureturing-seat-attempt -- \
      trureturing-seat-attempt --lane-verdicts "$lane"
    ;;
  status)
    lane="${1:-}"; [ -n "$lane" ] || die "usage: lane.sh status LANE"
    profile="$REPO/Meta/research-deposit"
    [ -s "$profile/mise.toml" ] || die "missing $profile/mise.toml"
    exec mise --quiet -C "$profile" exec http:trureturing-research-deposit -- \
      /bin/sh -c 'CDPATH= cd "$1" && shift && exec /usr/bin/env "$@"' env-in-directory "$PWD" trureturing-research-deposit --lane-status "$REPO" "$lane"
    ;;
  ""|-h|--help|help)
    sed -n '2,/^set -/ { /^#/p; }' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    ;;
  *) die "unknown command '$cmd' (new|probe|build|review|verdicts|status)" ;;
esac
