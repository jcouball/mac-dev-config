#!/bin/bash
#
# Certify the rebuild: run the README's bootstrap procedure end to end against a
# throwaway macOS VM that has never seen this repo, then verify the outcome.
#
# A clean `chezmoi diff` proves the repo describes this machine. It says nothing
# about whether the repo can *produce* one. That is what this script tests.
#
# Runs on the host. Requires tart and a prepared base VM -- see "The base image"
# in the README for how to build one. Nothing here touches your real Mac.
#
# Usage:
#   ./certification/certify.sh                        # full run of main, from a fresh clone
#   ./certification/certify.sh --branch <name>        # full run of a pushed branch, before it merges
#   ./certification/certify.sh --apply-branch <name>  # fetch and apply a pushed branch on the
#                                                     # existing cert VM, then check it; never certifies
#   ./certification/certify.sh --verify-only          # re-run the checks on the cert VM the last
#                                                     # run left; reports the checks, never certifies
#   ./certification/certify.sh --no-replace           # stop if a cert VM exists; do not delete it
#
# A named branch is strict, main included: the run stops unless this checkout
# is at the commit the branch has on GitHub. With no option the run builds main
# and only warns.
#
# A CERTIFIED run is recorded afterwards with ./certification/record.sh.
#
# THE DEVIATIONS
#
# The point of certification is to run what the README says, not a convenient
# variant, so deviations have to be named. Every run has exactly five. Four
# are forced by the platform rather than chosen, and the fifth is what makes
# it a test of a candidate:
#
#   1. --promptString  There is no human at the VM's console to answer chezmoi's
#                      one question, so the machine name is supplied up front.
#   2. SKIP_MAS=1      Apple's Virtualization framework does not support signing
#                      into the Mac App Store inside a VM, on any tool, at all.
#                      The 14 `mas` entries in .Brewfile therefore cannot be
#                      certified here and must be checked on real hardware.
#   3. CASK_SKIP=zoom  Zoom's installer does not merely fail in a VM, it hangs
#                      first: its postinstall script launches ZoomUpdater, which
#                      waits on a GUI session that does not exist, stalling the
#                      run for minutes at 0% CPU before erroring. Skipping it
#                      buys back that time. verify.sh still names zoom as an
#                      unverified entry, so it cannot be quietly forgotten.
#   4. BREW_SKIP=openai/tools/tart
#                      Homebrew installs tart and then tries to change the
#                      binary inside the signed tart.app. macOS asks for the
#                      App Management permission for that, and refuses it in an
#                      ssh session, which has no desktop to ask on. The install
#                      still finishes, but every run logs "Operation not
#                      permitted" and "Failed to fix install linkage", errors
#                      nobody can act on. A VM cannot run tart either: Apple
#                      Silicon has no nested virtualization. Skipping it keeps
#                      the log to errors that mean something. verify.sh names
#                      tart as an unverified entry, as it does zoom.
#   5. --branch <name> In every run. The README's command clones stable, the
#                      branch that holds what has been certified. This one
#                      clones what is about to be: main, or the branch named
#                      with --branch, so a change can be certified before it
#                      merges. Once a run is recorded, stable is moved to the
#                      commit it built, and the README's command then clones
#                      the same files. "Re-certify the rebuild" in the README
#                      says when a branch run counts for the merged commit.
#
# Everything else runs exactly as the README publishes it. There is no deviation
# for staleness any more: chezmoi clones over git, which has no cache, so what
# the VM gets is always what was last pushed.

set -euo pipefail

BASE_VM="${BASE_VM:-neuromancer-base}"
CERT_VM="${CERT_VM:-neuromancer-cert}"
CERT_USER="${CERT_USER:-certuser}"
# A dedicated, passphrase-less key. Passphrase-less because certify.sh runs
# unattended over BatchMode SSH; dedicated because the alternative is handing a
# throwaway VM a key that also opens something real.
CERT_SSH_KEY="${CERT_SSH_KEY:-$HOME/.ssh/id_ed25519_neuromancer_certvm}"
REPO="${MAC_DEV_CONFIG_REPO:-jcouball/mac-dev-config}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-300}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_DIR="${LOG_DIR:-$SCRIPT_DIR/logs}"

VERIFY_ONLY=0
NO_REPLACE=0
BRANCH=""
BRANCH_GIVEN=0
APPLY_BRANCH=""
APPLY_BRANCH_GIVEN=0

while [ $# -gt 0 ]; do
  case "$1" in
    --verify-only) VERIFY_ONLY=1 ;;
    --no-replace) NO_REPLACE=1 ;;
    --branch)
      [ $# -ge 2 ] || { echo "--branch needs a branch name" >&2; exit 64; }
      BRANCH="$2"
      BRANCH_GIVEN=1
      shift
      ;;
    --apply-branch)
      [ $# -ge 2 ] || { echo "--apply-branch needs a branch name" >&2; exit 64; }
      APPLY_BRANCH="$2"
      APPLY_BRANCH_GIVEN=1
      shift
      ;;
    --help|-h) sed -n '2,69p' "$0" | sed 's/^#\{1,2\} \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 64 ;;
  esac
  shift
done

# --verify-only builds nothing, so an option about what is built, or about the
# VM being replaced, has no meaning beside it.
if [ "$VERIFY_ONLY" -eq 1 ] && { [ "$BRANCH_GIVEN" -eq 1 ] || [ "$APPLY_BRANCH_GIVEN" -eq 1 ] || [ "$NO_REPLACE" -eq 1 ]; }; then
  echo "--branch, --apply-branch and --no-replace mean nothing with --verify-only." >&2
  exit 64
fi

if [ "$APPLY_BRANCH_GIVEN" -eq 1 ] && { [ "$BRANCH_GIVEN" -eq 1 ] || [ "$NO_REPLACE" -eq 1 ]; }; then
  echo "--branch and --no-replace are for a full run. They mean nothing with --apply-branch." >&2
  exit 64
fi

# The branch name is pasted into a command that runs in the guest, so only the
# characters a branch name can have are let in. The class is written out
# because this runs under /bin/bash 3.2, where \w cannot be relied on, and the
# locale is pinned because a range like A-Z can take in other letters outside C.
valid_branch_name() {
  local LC_ALL=C
  local pattern='^[A-Za-z0-9_][A-Za-z0-9_./-]*$'
  [[ "$1" =~ $pattern ]]
}

# Checked whenever --branch or --apply-branch was given, not only when its
# value is non-empty: an empty name, as from an unset variable, would otherwise
# be read as no option at all and start a full run of main.
if [ "$BRANCH_GIVEN" -eq 1 ] && ! valid_branch_name "$BRANCH"; then
  echo "Not a branch name: '$BRANCH'" >&2
  exit 64
fi

if [ "$APPLY_BRANCH_GIVEN" -eq 1 ] && ! valid_branch_name "$APPLY_BRANCH"; then
  echo "Not a branch name: '$APPLY_BRANCH'" >&2
  exit 64
fi

FULL_RUN=0
if [ "$VERIFY_ONLY" -eq 0 ] && [ "$APPLY_BRANCH_GIVEN" -eq 0 ]; then
  FULL_RUN=1
fi

if [ "$APPLY_BRANCH_GIVEN" -eq 1 ]; then
  STRICT=1
  TARGET_BRANCH="$APPLY_BRANCH"
  LOG_SUFFIX="-${APPLY_BRANCH//\//-}"
else
  # --branch main is a run of main: same clone command, same log file names.
  # What it changes is the checkout check below, which a named branch makes
  # strict. STRICT remembers that the branch was named.
  STRICT="$BRANCH_GIVEN"
  [ "$BRANCH" = "main" ] && BRANCH=""
  TARGET_BRANCH="${BRANCH:-main}"
  # A slash is the only character the pattern allows that a file name cannot hold.
  LOG_SUFFIX="${BRANCH:+-${BRANCH//\//-}}"
fi

# All three write to stderr. log() in particular must: wait_for_ssh's result is
# captured with $(...), so anything it prints to stdout is captured as part of
# the value. It printed its progress there, and the IP became the whole
# transcript -- log line, dots and address -- which ssh rejected as
# "hostname contains invalid characters".
log()  { printf '\n\033[1m>> %s\033[0m\n' "$*" >&2; }
warn() { printf '\033[33m!! %s\033[0m\n' "$*" >&2; }
die()  { printf '\033[31m❌ %s\033[0m\n' "$*" >&2; exit 1; }

# Whether tart has a local VM with exactly this name.
#
# The list is read to the end before it is searched, and nothing here is a
# pipeline. This used to be `tart list --format json | grep -q NAME`. grep -q
# exits at the first match; when tart was still writing, it was killed by
# SIGPIPE, and under pipefail the pipeline failed though the name had been
# found. The run then stopped with "Base VM not found" for a VM that was there,
# about three times in eight.
#
# A tart that cannot list its VMs stops the run. It is not an answer of "no".
#
# --quiet prints the names alone, one to a line, so the name is compared with
# a whole line and nothing has to be picked out of JSON. The old search matched
# the name anywhere in the JSON, as part of a longer name or as the value of
# some other field.
vm_exists() {
  local names
  [ -n "$1" ] || return 1
  names="$(tart list --quiet --source local)" || die "Could not list the tart VMs: 'tart list --quiet --source local' failed."
  grep -qxF -- "$1" <<<"$names"
}

# --- Preflight -------------------------------------------------------------

command -v tart >/dev/null 2>&1 \
  || die "tart not found. It is declared in .Brewfile: brew-bundle-this-mac --global"

# --- Staying awake ---------------------------------------------------------
#
# A Mac that sleeps partway makes a run fail or take an hour: asleep, it works
# only during its brief background wakes. caffeinate holds idle sleep off, and
# nothing it holds stops the sleep a shut lid causes. Only SleepDisabled does,
# which `pmset -g` shows as 1, and which Amphetamine sets for as long as one of
# its sessions runs with Closed-Display Mode on.
#
# So this run gets such a session: its own, started here and ended when the
# script exits, or one that is already running. When it can get neither, a run
# with the lid open goes ahead, and a run with the lid shut stops.

# How long the session has to last: a full run takes about ten minutes, and an
# hour when something is slow. The other two modes take seconds.
if [ "$FULL_RUN" -eq 1 ]; then
  AWAKE_NEEDED=3600
else
  AWAKE_NEEDED=600
fi

# One command to Amphetamine, answered on stdout. The time limit is for a Mac
# that asks whether this caller may control Amphetamine, with nobody there to
# answer.
amphetamine() {
  osascript -e 'with timeout of 20 seconds' \
    -e "tell application \"Amphetamine\" to $1" \
    -e 'end timeout' 2>/dev/null
}

sleep_disabled() {
  local settings
  settings="$(pmset -g 2>/dev/null)" || return 1
  # shellcheck disable=SC2016  # awk's $1 and $2 are awk's, not the shell's.
  [ "$(awk '$1 == "SleepDisabled" { print $2; exit }' <<<"$settings")" = "1" ]
}

# Set when this run started the session, or turned Closed-Display Mode on in a
# session that was already running. stay_awake_undo puts each back.
AWAKE_STARTED_SESSION=0
AWAKE_ENABLED_MODE=0
# Why sleep is not held off, for the message a shut lid gets.
AWAKE_PROBLEM=""

stay_awake_undo() {
  local active
  if [ "$AWAKE_STARTED_SESSION" -eq 1 ] || [ "$AWAKE_ENABLED_MODE" -eq 1 ]; then
    active="$(amphetamine 'session is active')" || active=""
    if [ "$AWAKE_STARTED_SESSION" -eq 1 ]; then
      # Ended unless Amphetamine says there is no session. No answer is not
      # that, and a session left running keeps the Mac awake for two hours.
      [ "$active" = "false" ] || amphetamine 'end session' >/dev/null || true
    elif [ "$active" = "true" ]; then
      # Sent only to a session: with none active, the same command changes
      # Amphetamine's own preferences.
      amphetamine 'disable closed display mode' >/dev/null || true
    fi
  fi
  AWAKE_STARTED_SESSION=0
  AWAKE_ENABLED_MODE=0
}

# Sets AWAKE_PROBLEM and returns 1 when sleep is not held off for the run.
stay_awake() {
  local active remaining

  # Amphetamine is asked only when it is running: a command to an application
  # that is not there makes macOS ask where it is.
  if ! pgrep -xq Amphetamine; then
    sleep_disabled && return 0
    AWAKE_PROBLEM="Amphetamine is not running, so no session could be started."
    return 1
  fi

  active="$(amphetamine 'session is active')" || active=""
  case "$active" in
    false)
      # A session with an end, so that a script that is killed, and never
      # reaches stay_awake_undo, does not leave the Mac awake for good.
      # The session is this run's from the moment the command is accepted, so
      # that a question that goes unanswered afterwards still gets it ended.
      if amphetamine 'start new session with options {duration:2, interval:hours, displaySleepAllowed:true}' >/dev/null; then
        AWAKE_STARTED_SESSION=1
      fi
      if [ "$(amphetamine 'session is active')" != "true" ]; then
        AWAKE_PROBLEM="Amphetamine did not confirm that it started a session."
        return 1
      fi
      AWAKE_STARTED_SESSION=1
      # The session takes Closed-Display Mode from Amphetamine's preferences.
      # Turned on here, it is on for this session only.
      if [ "$(amphetamine 'closed display mode enabled')" != "true" ]; then
        amphetamine 'enable closed display mode' >/dev/null || true
      fi
      ;;
    true)
      # Somebody else's session. It is used and never ended. Seconds left: 0
      # is a session with no end.
      remaining="$(amphetamine 'session time remaining')" || remaining=""
      if ! [[ "$remaining" =~ ^[0-9]+$ ]]; then
        AWAKE_PROBLEM="The running Amphetamine session did not say how long it has left."
        return 1
      fi
      if [ "$remaining" -ne 0 ] && [ "$remaining" -lt "$AWAKE_NEEDED" ]; then
        AWAKE_PROBLEM="The running Amphetamine session ends in $(( remaining / 60 )) minutes, and this run may need $(( AWAKE_NEEDED / 60 )). End it, and this script starts its own."
        return 1
      fi
      # Turned on, and off again afterwards, only when Amphetamine says it is
      # off. With no answer the session is left as it is, and SleepDisabled
      # below says whether it holds sleep off.
      if [ "$(amphetamine 'closed display mode enabled')" = "false" ]; then
        amphetamine 'enable closed display mode' >/dev/null || true
        AWAKE_ENABLED_MODE=1
      fi
      ;;
    *)
      sleep_disabled && return 0
      AWAKE_PROBLEM="Amphetamine did not answer. macOS may be asking whether this program may control it: System Settings > Privacy & Security > Automation."
      return 1
      ;;
  esac

  # Amphetamine sets SleepDisabled a moment after it is asked.
  local waited=0
  while [ "$waited" -lt 10 ]; do
    sleep_disabled && return 0
    sleep 1
    waited=$(( waited + 1 ))
  done
  AWAKE_PROBLEM="An Amphetamine session is running, but SleepDisabled is still 0 in 'pmset -g'."
  return 1
}

# A signal ends the script through its EXIT trap, so the session is ended
# however the run stops, short of a kill that cannot be caught.
trap stay_awake_undo EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

if stay_awake; then
  if [ "$AWAKE_STARTED_SESSION" -eq 1 ]; then
    echo "   Sleep is held off by an Amphetamine session this run started. It ends with the run." >&2
  elif [ "$AWAKE_ENABLED_MODE" -eq 1 ]; then
    echo "   Sleep is held off by the Amphetamine session that was running. Closed-Display Mode is on in it for this run." >&2
  else
    echo "   Sleep is held off already (SleepDisabled 1)." >&2
  fi
else
  # Without SleepDisabled a shut lid means sleep: at once, or as soon as the
  # external display goes off. A Mac with no lid answers ioreg with nothing
  # and exit status 0, so an ioreg that fails is not that answer.
  stay_awake_undo
  CLAMSHELL="$(ioreg -r -k AppleClamshellState -d 1 2>/dev/null)" \
    || die "Sleep is not held off, and the lid could not be read: 'ioreg -r -k AppleClamshellState -d 1' failed.
     $AWAKE_PROBLEM"
  # shellcheck disable=SC2016  # awk's $2 is awk's, not the shell's.
  LID_SHUT="$(awk -F' = ' 'index($0, "\"AppleClamshellState\"") { print $2; exit }' <<<"$CLAMSHELL")"
  [ "$LID_SHUT" != "Yes" ] \
    || die "The lid is shut and sleep is not held off, so this Mac sleeps when its display goes off.
     $AWAKE_PROBLEM
     Open the lid, or start an Amphetamine session with Closed-Display Mode on."
fi

# The power source. Nothing is refused on battery, but a long run can empty it.
BATTERY="$(pmset -g batt 2>/dev/null)" || BATTERY=""
case "$BATTERY" in
  *"'Battery Power'"*)
    # shellcheck disable=SC2016  # awk's $i is awk's, not the shell's.
    CHARGE="$(awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+%;?$/) { sub(/;/, "", $i); print $i; exit } }' <<<"$BATTERY")"
    warn "This Mac is on battery power${CHARGE:+, at $CHARGE}. Plug it in for a run."
    ;;
esac

# Idle sleep, for the run with the lid open and no session. caffeinate holds
# it off until this script exits. Its output is discarded so it holds no pipe
# of the caller's open.
if command -v caffeinate >/dev/null 2>&1; then
  caffeinate -i -w $$ >/dev/null 2>&1 &
fi

[ -f "$CERT_SSH_KEY" ] \
  || die "No certification SSH key at $CERT_SSH_KEY.
     Create one:  ssh-keygen -t ed25519 -N '' -f $CERT_SSH_KEY
     then add $CERT_SSH_KEY.pub to ~$CERT_USER/.ssh/authorized_keys in the base VM."

# What the VM is about to build, asked of GitHub before anything boots.
#
# The guest clones $REPO from GitHub, and verify.sh is copied in from this
# checkout. If the two are at different revisions, one revision's files are
# tested against another revision's checks. A run of a named branch stops on
# that, main included. A run with no option builds main and only warns, because
# the run of main that certifies a change to this script is made from that
# change's branch, before it merges.
#
# The URL is built from $REPO rather than taken from `origin`, because $REPO is
# what the guest clones. The ref is spelled out in full because a bare name
# given to ls-remote also matches refs/heads/x/<name>.
REPO_URL="https://github.com/$REPO.git"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
EXPECTED_COMMIT=""
MAIN_NOTE=""

remote_commit() {
  # shellcheck disable=SC2016  # awk's $1 and $2 are awk's, not the shell's.
  printf '%s\n' "$REMOTE_REFS" | awk -v ref="refs/heads/$1" '$2 == ref { print $1 }'
}

if [ "$FULL_RUN" -eq 1 ]; then
  vm_exists "$BASE_VM" \
    || die "Base VM '$BASE_VM' not found. See 'Certification' in the README for how to build it."
else
  # --verify-only and --apply-branch work on the VM the last full run left.
  vm_exists "$CERT_VM" \
    || die "Cert VM '$CERT_VM' not found. Run a full certification first: ./certification/certify.sh"
fi

if [ "$VERIFY_ONLY" -eq 0 ]; then
  log "Asking GitHub what $TARGET_BRANCH is in $REPO..."
  REMOTE_REFS="$(git ls-remote "$REPO_URL" "refs/heads/$TARGET_BRANCH" refs/heads/main)" \
    || die "Could not read the branches of $REPO_URL."
  EXPECTED_COMMIT="$(remote_commit "$TARGET_BRANCH")"
  [ -n "$EXPECTED_COMMIT" ] \
    || die "Branch '$TARGET_BRANCH' is not on GitHub in $REPO. Push it first: the VM fetches from GitHub."
  echo "   $TARGET_BRANCH is at $EXPECTED_COMMIT" >&2

  LOCAL_HEAD="$(git -C "$REPO_ROOT" rev-parse HEAD)"
  VERIFY_CHANGES="$(git -C "$REPO_ROOT" status --porcelain -- certification/verify.sh)"

  if [ "$STRICT" -eq 1 ]; then
    # What to do about it. main takes changes only through a pull request, so
    # for main the advice is never to push: a change is certified from its own
    # branch, with the option that takes a branch in this kind of run.
    if [ "$APPLY_BRANCH_GIVEN" -eq 1 ]; then
      OWN_BRANCH="apply the change from its own branch: --apply-branch <branch>"
      OWN_BRANCH_AFTER_PUSH="apply that: --apply-branch <branch>"
    else
      OWN_BRANCH="certify the change from its own branch: --branch <branch>"
      OWN_BRANCH_AFTER_PUSH="certify that: --branch <branch>"
    fi
    if [ "$TARGET_BRANCH" != "main" ]; then
      HEAD_ADVICE="Check out '$TARGET_BRANCH' and push or pull until they match."
      CHANGES_ADVICE="Commit and push it, or discard the changes."
    else
      HEAD_ADVICE="Check out main and pull, or $OWN_BRANCH"
      CHANGES_ADVICE="Discard the changes, or commit them to a branch, push it, and $OWN_BRANCH_AFTER_PUSH"
    fi
    [ "$LOCAL_HEAD" = "$EXPECTED_COMMIT" ] \
      || die "This checkout is at $LOCAL_HEAD, but '$TARGET_BRANCH' on GitHub is at $EXPECTED_COMMIT.
     verify.sh comes from this checkout, so the two have to be the same commit.
     $HEAD_ADVICE"
    [ -z "$VERIFY_CHANGES" ] \
      || die "certification/verify.sh has uncommitted changes.
     The VM would use '$TARGET_BRANCH' as pushed and be checked by a verify.sh
     that is in no commit. $CHANGES_ADVICE"

    if [ "$FULL_RUN" -eq 1 ] && [ -n "$BRANCH" ]; then
      # For a branch other than main. Whether the branch contains main's tip
      # says how likely this run is to count for the merged commit. When it
      # does, and nothing else lands first,
      # the tree a rebase merge puts on main is the tree built here. When it does
      # not, the trees will usually differ, but they can still be equal, so this
      # is a report and not a ruling: the tree comparison after the merge
      # decides. Fetching by URL writes FETCH_HEAD and nothing else, so no local
      # ref moves.
      MAIN_COMMIT="$(remote_commit main)"
      if [ -n "$MAIN_COMMIT" ] \
          && git -C "$REPO_ROOT" fetch --quiet "$REPO_URL" refs/heads/main 2>/dev/null; then
        if git -C "$REPO_ROOT" merge-base --is-ancestor "$MAIN_COMMIT" "$EXPECTED_COMMIT" 2>/dev/null; then
          MAIN_NOTE="'$BRANCH' contains main's tip ($MAIN_COMMIT). If nothing else lands on main before the merge, the tree on main will be the tree built here."
        else
          MAIN_NOTE="'$BRANCH' does NOT contain main's tip ($MAIN_COMMIT). The tree on main after the merge will probably differ from the tree built here. The tree comparison after the merge decides whether this run counts."
        fi
      else
        MAIN_NOTE="Could not tell whether '$BRANCH' contains main's tip: main could not be fetched from $REPO_URL."
      fi
      echo "   $MAIN_NOTE" >&2
    fi
  else
    [ "$LOCAL_HEAD" = "$EXPECTED_COMMIT" ] \
      || warn "This checkout is at $LOCAL_HEAD, but main on GitHub is at $EXPECTED_COMMIT.
   The VM builds main; verify.sh comes from this checkout."
    [ -z "$VERIFY_CHANGES" ] \
      || warn "certification/verify.sh has uncommitted changes. The VM is checked by a verify.sh that is in no commit."
  fi
fi

mkdir -p "$LOG_DIR"

# Bash counts SECONDS up by itself. The run's times are counted from here.
SECONDS=0

STAMP="$(date +%Y%m%d-%H%M%S)"
BOOTSTRAP_LOG="$LOG_DIR/bootstrap-$STAMP$LOG_SUFFIX.log"
APPLY_LOG="$LOG_DIR/apply-$STAMP$LOG_SUFFIX.log"
VERIFY_LOG="$LOG_DIR/verify-$STAMP$LOG_SUFFIX.log"

# The verify.sh this run checks the VM with, copied now and kept beside the
# logs. The checks above describe the checkout as it is at this moment, and
# the VM is not verified until the bootstrap is over, many minutes later.
# Copying verify.sh from the checkout then would use whatever is there by
# then: an edit, or another branch checked out in the meantime, and the commit
# this run names would be certified by another revision's checks.
VERIFY_SNAPSHOT="$LOG_DIR/verify-$STAMP$LOG_SUFFIX.sh"
cp "$SCRIPT_DIR/verify.sh" "$VERIFY_SNAPSHOT" \
  || die "Could not copy verify.sh to $VERIFY_SNAPSHOT."

vm_ip() { tart ip "$CERT_VM" --wait 1 2>/dev/null || true; }

wait_for_ssh() {
  local waited=0 ip=""
  log "Waiting for the VM to boot and accept SSH (up to ${BOOT_TIMEOUT}s)..."
  while [ "$waited" -lt "$BOOT_TIMEOUT" ]; do
    ip="$(vm_ip)"
    if [ -n "$ip" ] && ssh -i "$CERT_SSH_KEY" -o ConnectTimeout=5 \
        -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
        -o IdentitiesOnly=yes -o BatchMode=yes \
        "$CERT_USER@$ip" true 2>/dev/null; then
      echo "$ip"
      return 0
    fi
    sleep 5
    waited=$((waited + 5))
    printf "." >&2
  done
  echo >&2
  die "VM did not become reachable over SSH within ${BOOT_TIMEOUT}s.
     Check that the base image has Remote Login enabled and this host's
     public key in ~$CERT_USER/.ssh/authorized_keys."
}

# Host keys change with every clone, so they are deliberately not verified.
# This is a disposable VM on a local network, reachable only from this Mac.
guest() {
  ssh -i "$CERT_SSH_KEY" -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes \
      -o LogLevel=ERROR "$CERT_USER@$IP" "$@"
}

# Put the time at the start of each line, as the line arrives. $1 names the
# step, for a first line that says when it began.
#
# The time is this Mac's, not the guest's, and is when the line arrived, not
# when its work began: `brew bundle` names every package first and only then
# starts to download and install them.
#
# The VERIFY-COMPLETE line is passed on as it is. It is a record for this script
# and record.sh to read, and both look for it at the start of a line.
#
# perl, because bash 3.2 cannot format a time without starting `date` for every
# line. $| is set so that each line is written at once.
stamp() {
  # shellcheck disable=SC2016  # The variables are perl's.
  /usr/bin/perl -MPOSIX=strftime -e '
    $| = 1;
    sub now { strftime("%H:%M:%S", localtime) }
    print now(), " -- $ARGV[0] started\n";
    while (defined(my $line = <STDIN>)) {
      print now(), " " unless $line =~ /^VERIFY-COMPLETE /;
      print $line;
    }
  ' "$1"
}

# The run's time and each step's share of it, from the times in the bootstrap
# log. Arguments: the log, then in seconds the time before the bootstrap, the
# time verify.sh took, and the total.
#
# Each ">> " line a provisioning script prints starts a step, which lasts until
# the next one, so a new script needs nothing added here. What comes before the
# first is Homebrew's installer, chezmoi and the clone. Steps under 5 seconds
# are left to the last row, with the time between the parts of the run.
#
# Every row is indented, so record.sh cannot take one for a line it looks for.
time_summary() {
  awk -v before="$2" -v verify="$3" -v total="$4" '
    function row(seconds, name) {
      printf "  %3d:%02d  %3d%%  %s\n", int(seconds / 60), seconds % 60, \
        (total > 0 ? 100 * seconds / total + 0.5 : 0), name
    }
    function finish(now) {
      if (step != "" && now - began >= 5) { row(now - began, step); listed += now - began }
    }
    BEGIN {
      print "== Time taken =="
      row(before, "Create and boot the VM")
      listed = before + verify
    }
    /^== What this run built ==$/ { exit }
    /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9] / {
      now = substr($0, 1, 2) * 3600 + substr($0, 4, 2) * 60 + substr($0, 7, 2) + days * 86400
      # Past midnight. A clock set back by a second or two is not that.
      if (now < last - 43200) { days++; now += 86400 }
      if (now < last) now = last
      last = now
      text = substr($0, 10)
      if (step == "") { step = "Install Homebrew and chezmoi, clone the repo"; began = now }
      if (index(text, ">> ") == 1) { finish(now); step = substr(text, 4); began = now }
    }
    END {
      finish(last)
      row(verify, "Verify")
      row(total > listed ? total - listed : 0, "Everything else")
      row(total, "Total")
    }
  ' "$1"
}

# --- Clone and boot --------------------------------------------------------

if [ "$FULL_RUN" -eq 1 ]; then
  if vm_exists "$CERT_VM"; then
    if [ "$NO_REPLACE" -eq 1 ]; then
      die "Cert VM '$CERT_VM' exists and --no-replace was given. Nothing was changed.
     To let a run replace it: tart stop $CERT_VM; tart delete $CERT_VM"
    fi
    log "Removing the previous cert VM..."
    tart stop "$CERT_VM" 2>/dev/null || true
    tart delete "$CERT_VM"
  fi

  # An APFS clone: seconds, and almost no additional disk. This is the
  # equivalent of reverting to a checkpoint -- the base image is never booted
  # again, so it cannot drift.
  log "Cloning $BASE_VM -> $CERT_VM..."
  tart clone "$BASE_VM" "$CERT_VM"

  log "Starting $CERT_VM..."
  # nohup, and deliberately no EXIT trap to kill it. A trap here stopped the VM
  # the moment the script finished, which contradicted the closing message,
  # made --verify-only impossible, and threw away the failed machine that is
  # the most useful thing a failed run produces.
  nohup tart run "$CERT_VM" --no-graphics >"$LOG_DIR/vm-console.log" 2>&1 &
else
  VM_STATE="$(tart get "$CERT_VM" 2>/dev/null | awk 'NR == 2 { print $NF }')" \
    || die "Could not inspect '$CERT_VM': 'tart get $CERT_VM' failed."
  [ -n "$VM_STATE" ] \
    || die "Could not read the state of '$CERT_VM' from 'tart get $CERT_VM'."
  if [ "$VM_STATE" = "running" ]; then
    log "$CERT_VM is already running."
  else
    log "Starting $CERT_VM (was $VM_STATE)..."
    nohup tart run "$CERT_VM" --no-graphics >"$LOG_DIR/vm-console.log" 2>&1 &
  fi
fi

IP="$(wait_for_ssh)"
echo
log "VM reachable at $IP"

# Fail fast on a disk that cannot finish the job. Run 3 spent twenty minutes
# downloading before Homebrew ran out of space and reported it as 113 failed
# package installs -- a diagnosis that took longer than the run. The number was
# knowable in the first second.
#
# Only a full run installs anything from scratch. With --verify-only or
# --apply-branch the Brewfile is already on the disk, so a built VM never has
# this much free and the check would stop every re-check.
# shellcheck disable=SC2016  # awk's $4 must reach the guest unexpanded.
AVAIL_GB="$(guest 'df -g / | awk "NR==2{print \$4}"' 2>/dev/null || echo 0)"
log "Guest has ${AVAIL_GB} GB free."
if [ "$FULL_RUN" -eq 1 ] && [ "${AVAIL_GB:-0}" -lt 45 ]; then
  die "Only ${AVAIL_GB} GB free in the guest; the Brewfile needs roughly 35-40.
     Disk size can only be set when the VM is created:
       tart delete $BASE_VM
       tart create --from-ipsw=latest --disk-size 100 $BASE_VM"
fi

# --- Run the bootstrap -----------------------------------------------------

# Set when the commit the VM built is not known to be the one GitHub named.
COMMIT_PROBLEM=""
BUILT_COMMIT=""
BUILT_TREE=""
APPLY_STATUS=0
# The bootstrap and --apply-branch run with deviations 2, 3 and 4.
SKIP_ENV='export SKIP_MAS=1 NONINTERACTIVE=1 HOMEBREW_BUNDLE_CASK_SKIP=zoom HOMEBREW_BUNDLE_BREW_SKIP=openai/tools/tart'

# A line for the terminal and for the end of the bootstrap log.
note() { printf '%s\n' "$*" | tee -a "$BOOTSTRAP_LOG" >&2; }

if [ "$FULL_RUN" -eq 1 ]; then
  log "Running the bootstrap. Transcript: $BOOTSTRAP_LOG"
  echo "   Certifying $REPO, branch $TARGET_BRANCH" >&2
  echo "   Without a log, failures have to be inferred from wreckage." >&2

  # Always named, main included. The README's command names stable; left to
  # itself chezmoi would clone the repo's default branch, and the run would
  # depend on what that happens to be.
  BRANCH_OPTION="--branch $TARGET_BRANCH "

  # The three commands from "Rebuild from nothing", verbatim, plus the four
  # deviations named above. Do not "improve" them here -- the point is to test
  # what the README says.
  #
  # NONINTERACTIVE=1 is Homebrew's own documented flag for unattended installs,
  # not a deviation: without a terminal its installer waits for a RETURN that
  # will never come.
  # shellcheck disable=SC2016  # $(...) must stay unexpanded: it runs in the guest.
  BOOTSTRAP='set -e
'"$SKIP_ENV"'
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"
brew install chezmoi
chezmoi init --apply '"$BRANCH_OPTION"'--promptString "Computer name='"$CERT_VM"'" '"$REPO"

  BEFORE_BOOTSTRAP=$SECONDS
  if guest "$BOOTSTRAP" 2>&1 | stamp "Bootstrap" | tee "$BOOTSTRAP_LOG"; then
    BOOTSTRAP_END="$(date +%H:%M:%S) -- Bootstrap ended, exit 0"
    log "Bootstrap exited 0."
  else
    BOOTSTRAP_END="$(date +%H:%M:%S) -- Bootstrap ended, exit non-zero"
    warn "Bootstrap exited non-zero. Verifying anyway -- the exit code is not the point."
  fi
  note "$BOOTSTRAP_END"

  # Name what was built. The commit GitHub gave before the boot is only what
  # the VM was expected to clone: a push during the Homebrew install changes
  # what it gets, and without this comparison that would show nowhere.
  BUILT="$(guest 'git -C ~/.local/share/chezmoi rev-parse HEAD "HEAD^{tree}"' 2>/dev/null || true)"
  BUILT_COMMIT="$(printf '%s\n' "$BUILT" | sed -n '1p')"
  BUILT_TREE="$(printf '%s\n' "$BUILT" | sed -n '2p')"
  SHA_PATTERN='^[0-9a-f]{40}$'

  note ""
  note "== What this run built =="
  note "Repo:   $REPO"
  note "Branch: $TARGET_BRANCH"
  if [[ "$BUILT_COMMIT" =~ $SHA_PATTERN ]] && [[ "$BUILT_TREE" =~ $SHA_PATTERN ]]; then
    note "Commit: $BUILT_COMMIT"
    note "Tree:   $BUILT_TREE"
    if [ "$BUILT_COMMIT" != "$EXPECTED_COMMIT" ]; then
      COMMIT_PROBLEM="The VM built $BUILT_COMMIT, but $TARGET_BRANCH was at $EXPECTED_COMMIT on GitHub when the run started. The branch moved during the run."
    fi
  else
    BUILT_COMMIT=""
    BUILT_TREE=""
    COMMIT_PROBLEM="The commit the VM built could not be read. The bootstrap may have failed before the clone."
  fi
  [ -z "$COMMIT_PROBLEM" ] || note "$COMMIT_PROBLEM"
  [ -z "$MAIN_NOTE" ] || note "$MAIN_NOTE"

  # The machine that was built, for record.sh to put in the tag. The sizes are
  # what tart gave the VM; the version is asked of the guest.
  GUEST_OS="$(guest 'sw_vers -productVersion' 2>/dev/null || true)"
  GUEST_SIZE="$(tart get "$CERT_VM" 2>/dev/null \
    | awk 'NR == 2 { printf "%s CPU / %d GB / %s GB", $2, $3 / 1024, $4 }' || true)"
  note "Machine: VM, macOS ${GUEST_OS:-unknown}, ${GUEST_SIZE:-size unknown}, user $CERT_USER"
elif [ "$APPLY_BRANCH_GIVEN" -eq 1 ]; then
  log "Fetching and checking out $TARGET_BRANCH in $CERT_VM..."
  # shellcheck disable=SC2016  # $(...) must stay unexpanded: it runs in the guest.
  CHECKOUT_CMD='set -e
[ -x /opt/homebrew/bin/brew ] && eval "$(/opt/homebrew/bin/brew shellenv)"
command -v chezmoi >/dev/null 2>&1 || { echo "chezmoi is not installed in the VM; run a full certification first." >&2; exit 1; }
SRC="$(chezmoi source-path)"
[ -d "$SRC/.git" ] || { echo "chezmoi source directory $SRC is missing or not a git checkout." >&2; exit 1; }
git -C "$SRC" fetch "'"$REPO_URL"'" "refs/heads/'"$TARGET_BRANCH"'"
git -C "$SRC" checkout --detach FETCH_HEAD'

  CHECKOUT_OUT="$(guest "$CHECKOUT_CMD" 2>&1)" \
    || die "Could not fetch and check out '$TARGET_BRANCH' in $CERT_VM:
$CHECKOUT_OUT"
  # The SHAs come from a call of their own that captures stdout alone. ssh does
  # not keep the order of stdout and stderr, so the last lines of a merged
  # capture are not always the SHAs.
  # shellcheck disable=SC2016  # $(...) must stay unexpanded: it runs in the guest.
  BUILT="$(guest '[ -x /opt/homebrew/bin/brew ] && eval "$(/opt/homebrew/bin/brew shellenv)"
git -C "$(chezmoi source-path)" rev-parse HEAD "HEAD^{tree}"' 2>/dev/null || true)"
  BUILT_COMMIT="$(printf '%s\n' "$BUILT" | sed -n '1p')"
  BUILT_TREE="$(printf '%s\n' "$BUILT" | sed -n '2p')"
  SHA_PATTERN='^[0-9a-f]{40}$'
  if [[ "$BUILT_COMMIT" =~ $SHA_PATTERN ]] && [[ "$BUILT_TREE" =~ $SHA_PATTERN ]]; then
    if [ "$BUILT_COMMIT" != "$EXPECTED_COMMIT" ]; then
      COMMIT_PROBLEM="The VM checked out $BUILT_COMMIT, but $TARGET_BRANCH was at $EXPECTED_COMMIT on GitHub when the run started. The branch moved during the run."
    fi
  else
    BUILT_COMMIT=""
    BUILT_TREE=""
    COMMIT_PROBLEM="Could not read the commit checked out in the VM."
  fi

  log "Applying $TARGET_BRANCH in $CERT_VM. Transcript: $APPLY_LOG"
  echo "   Applying $REPO, branch $TARGET_BRANCH (${BUILT_COMMIT:-unknown})" >&2
  # Runs with the same skip lists a full run uses, and writes no bootstrap log
  # so record.sh cannot accept this run.
  # shellcheck disable=SC2016  # $(...) must stay unexpanded: it runs in the guest.
  APPLY_CMD="$SKIP_ENV"'
[ -x /opt/homebrew/bin/brew ] && eval "$(/opt/homebrew/bin/brew shellenv)"
chezmoi init --promptString "Computer name='"$CERT_VM"'"
init_exit=$?
chezmoi apply
apply_exit=$?
echo ">> chezmoi status"
status_out="$(chezmoi status --exclude=always 2>&1)"
status_exit=$?
if [ -n "$status_out" ]; then
  printf "%s\n" "$status_out"
fi
[ "$init_exit" -eq 0 ] || exit "$init_exit"
[ "$apply_exit" -eq 0 ] || exit "$apply_exit"
[ "$status_exit" -eq 0 ] || exit "$status_exit"
[ -z "$status_out" ] || { echo "chezmoi status is not empty after apply." >&2; exit 1; }
echo "chezmoi status is empty."'

  if guest "$APPLY_CMD" 2>&1 | stamp "Apply" | tee "$APPLY_LOG"; then
    log "chezmoi apply exited 0 and chezmoi status is empty."
  else
    APPLY_STATUS=1
    warn "chezmoi apply failed or chezmoi status was not empty. Verifying anyway."
  fi
fi

# --- Verify ----------------------------------------------------------------

log "Verifying outcomes. Transcript: $VERIFY_LOG"

# Copy the snapshot taken before the boot over and run it as a file, rather
# than piping it to `bash -s`.
#
# Piping made stdin the script itself, so the first command inside it that read
# stdin -- `script`, used to get a pty for the interactive-shell check -- ate the
# remainder. bash hit EOF partway through, exited 0 because the last command it
# managed to run had succeeded, and ssh reported success. certify.sh believed it
# and printed CERTIFIED over a machine with no Homebrew, no chezmoi and no
# managed files at all.
scp -q -i "$CERT_SSH_KEY" -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes \
    "$VERIFY_SNAPSHOT" "$CERT_USER@$IP:/tmp/verify.sh" \
  || die "Could not copy verify.sh to the VM."

# set +e: the pipeline is expected to fail when verification fails, and with
# `set -e` plus pipefail that would abort the script here -- silently, before it
# could report anything.
BEFORE_VERIFY=$SECONDS
set +e
guest "SKIP_MAS=1 bash /tmp/verify.sh" 2>&1 | stamp "Verify" | tee "$VERIFY_LOG"
VERIFY_STATUS=${PIPESTATUS[0]}
set -e
VERIFY_SECONDS=$((SECONDS - BEFORE_VERIFY))

# Never trust a zero exit on its own. verify.sh prints its completion record as
# the last thing it does, so the last line of the log has to be that record,
# and the record has to say that nothing failed. A run that died partway has no
# record. A run cut off after the record but before its exit status was set has
# a record that says what failed. Neither may pass -- which is the entire
# lesson of the defect this harness exists to catch, and which this harness
# itself fell for.
COMPLETE_LINE="$(tail -n 1 "$VERIFY_LOG")"
COMPLETE_ANY='^VERIFY-COMPLETE [0-9]+ passed [0-9]+ failed [0-9]+ warnings [0-9]+ excluded$'
COMPLETE_CLEAN='^VERIFY-COMPLETE [0-9]+ passed 0 failed [0-9]+ warnings [0-9]+ excluded$'
if ! [[ "$COMPLETE_LINE" =~ $COMPLETE_ANY ]]; then
  warn "verify.sh did not run to completion -- its result cannot be trusted."
  VERIFY_STATUS=1
elif ! [[ "$COMPLETE_LINE" =~ $COMPLETE_CLEAN ]]; then
  [ "$VERIFY_STATUS" -ne 0 ] \
    || warn "verify.sh exited 0, but its last line reports failures: $COMPLETE_LINE"
  VERIFY_STATUS=1
fi

# Passing every check certifies nothing if the commit that passed is unknown,
# is not the one this run set out to build, or chezmoi apply/status failed.
if [ -n "$COMMIT_PROBLEM" ] || [ "$APPLY_STATUS" -ne 0 ]; then
  VERIFY_STATUS=1
fi

# One status for every way of not passing. What is in VERIFY_STATUS until here
# is whatever the command that ran verify.sh exited with, and ssh exits 255
# when the connection drops, after the completion record as well as before it.
[ "$VERIFY_STATUS" -eq 0 ] || VERIFY_STATUS=1

echo
if [ "$VERIFY_ONLY" -eq 1 ] || [ "$APPLY_BRANCH_GIVEN" -eq 1 ]; then
  # Never a certification. Neither mode rebuilds the VM from nothing, so
  # neither may print CERTIFIED or write a log record.sh would accept.
  if [ "$VERIFY_STATUS" -eq 0 ]; then
    printf '\033[32m✅ CHECKS PASSED\033[0m -- NOT A CERTIFICATION: the VM was not rebuilt in this run.\n'
  else
    printf '\033[31m❌ CHECKS FAILED\033[0m -- see %s\n' "$VERIFY_LOG"
    [ "$APPLY_STATUS" -eq 0 ] || printf '   chezmoi apply or status failed -- see %s\n' "$APPLY_LOG"
    [ -z "$COMMIT_PROBLEM" ] || printf '   %s\n' "$COMMIT_PROBLEM"
  fi
elif [ "$VERIFY_STATUS" -eq 0 ]; then
  printf '\033[32m✅ CERTIFIED\033[0m -- %s rebuilt from nothing and passed every check.\n' "$CERT_VM"
else
  printf '\033[31m❌ NOT CERTIFIED\033[0m -- see %s\n' "$VERIFY_LOG"
  [ -z "$COMMIT_PROBLEM" ] || printf '   %s\n' "$COMMIT_PROBLEM"
fi

# Where the time went, on the terminal and in the bootstrap log. A summary that
# cannot be made does not change the verdict.
if [ "$FULL_RUN" -eq 1 ]; then
  note ""
  note "$(time_summary "$BOOTSTRAP_LOG" "$BEFORE_BOOTSTRAP" "$VERIFY_SECONDS" "$SECONDS" || true)"
  note ""
fi

# The verdict and the name of the verify log, written to the end of the
# bootstrap log. record.sh reads them there: it tags a run only when this line
# says CERTIFIED, so it never has to work the verdict out again from the parts.
# Neither --verify-only nor --apply-branch writes a bootstrap log.
if [ "$FULL_RUN" -eq 1 ]; then
  {
    printf 'Verify log: %s\n' "$(basename "$VERIFY_LOG")"
    if [ "$VERIFY_STATUS" -eq 0 ]; then
      printf 'Verdict: CERTIFIED\n'
    else
      printf 'Verdict: NOT CERTIFIED\n'
    fi
  } >>"$BOOTSTRAP_LOG"
fi

if [ "$VERIFY_ONLY" -eq 0 ] && [ -n "$BUILT_COMMIT" ]; then
  printf '   Branch: %s\n   Commit: %s\n   Tree:   %s\n' "$TARGET_BRANCH" "$BUILT_COMMIT" "$BUILT_TREE"
fi
if [ -n "$MAIN_NOTE" ]; then
  printf '   %s\n' "$MAIN_NOTE"
  printf '   Put the commit, the tree and the verdict in the pull request.\n'
fi

cat <<EOF

The VM is left running so you can inspect it:

  ssh -i $CERT_SSH_KEY $CERT_USER@$IP
  ./certification/certify.sh --verify-only   # re-check without rebuilding
  tart stop $CERT_VM && tart delete $CERT_VM # when you are done

Write down any defect this found in the Certification section of the README. A
defect that is fixed but not written down will be rediscovered from scratch.
EOF

if [ "$VERIFY_STATUS" -eq 0 ] && [ "$FULL_RUN" -eq 1 ]; then
  if [ -n "$BRANCH" ]; then
    cat <<EOF

To record this certification, merge '$BRANCH', then on this Mac, whose
chezmoi source follows main:

  chezmoi update
  ./certification/record.sh
EOF
  else
    cat <<EOF

To record this certification, on this Mac, whose chezmoi source follows main:

  chezmoi update        # if its source is not at $BUILT_COMMIT
  ./certification/record.sh
EOF
  fi
fi

exit "$VERIFY_STATUS"
