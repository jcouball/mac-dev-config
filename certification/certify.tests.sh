#!/usr/bin/env bash
#
# Tests of certification/certify.sh: the options it refuses, and the checks it
# makes before it boots or changes a VM.
#
#   ./certification/certify.tests.sh
#
# Nothing here needs tart, a VM, Amphetamine or GitHub. Stand-ins for tart, ssh
# and the programs certify.sh reads the Mac's sleep settings with are the only
# programs of those names on the PATH it is given, and a repository in a
# temporary folder stands in for the one on GitHub. Every call of a stand-in
# is written to a file. A case fails when certify.sh called one it should not
# have reached, or did not make a call the case requires. Nothing outside the
# temporary folder is written.
#
# What a run does once the VM answers is not tested here. A certification run
# is that test.
#
# Each case prints "ok" or "FAIL". The exit code is 1 if any case failed.

set -u
set -o pipefail

certification="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

failures=0
work="$(mktemp -d "${TMPDIR:-/tmp}/certify-tests.XXXXXX")"
trap 'rm -rf "$work"' EXIT

stubs="$work/bin"
stubs_without_tart="$work/bin-without-tart"
src="$work/src"
remote="$work/remote.git"
calls="$work/calls"
logs="$work/logs"
mkdir -p "$stubs" "$stubs_without_tart" "$work/home"
: >"$work/key"

# --- The stand-ins ------------------------------------------------------------

stub() {
  cat >"$stubs/$1"
  chmod +x "$stubs/$1"
}

# `list` prints the names in STUB_VMS, and `get` a VM in the state
# STUB_VM_STATE. Every other command fails, `ip` included, so a run that gets
# as far as waiting for the VM never finds one.
stub tart <<'STUB'
#!/bin/bash
echo "tart $*" >>"$STUB_CALLS"
case "$1" in
  list)
    [ -z "${STUB_TART_LIST_FAILS:-}" ] || exit 1
    for name in ${STUB_VMS:-}; do echo "$name"; done
    ;;
  get)
    echo "OS     CPU Memory Disk Size State"
    echo "darwin 4   8192   100  66   ${STUB_VM_STATE:-running}"
    ;;
  *) exit 1 ;;
esac
STUB

# Amphetamine is never running, so certify.sh never asks it anything.
stub pgrep <<'STUB'
#!/bin/bash
exit 1
STUB

stub osascript <<'STUB'
#!/bin/bash
echo "osascript $*" >>"$STUB_CALLS"
exit 1
STUB

stub pmset <<'STUB'
#!/bin/bash
if [ "${2:-}" = "batt" ]; then
  echo "Now drawing from 'AC Power'"
else
  echo " SleepDisabled        ${STUB_SLEEP_DISABLED:-1}"
fi
STUB

stub ioreg <<'STUB'
#!/bin/bash
[ -z "${STUB_LID_SHUT:-}" ] || echo "  \"AppleClamshellState\" = $STUB_LID_SHUT"
STUB

stub ssh <<'STUB'
#!/bin/bash
echo "ssh $*" >>"$STUB_CALLS"
exit 255
STUB

stub caffeinate <<'STUB'
#!/bin/bash
exit 0
STUB

# certify.sh waits five seconds between tries at the VM.
stub sleep <<'STUB'
#!/bin/bash
exit 0
STUB

cp "$stubs/ssh" "$stubs/scp"
ln -s "$(command -v git)" "$stubs/git"
for program in "$stubs"/*; do
  [ "$(basename "$program")" = "tart" ] || ln -s "$program" "$stubs_without_tart/"
done

# --- The checkout and the repository it is compared with ----------------------

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
commit() {
  git -C "$src" -c user.name=test -c user.email=test@example.invalid commit -q "$@"
}

mkdir -p "$src/certification"
cp "$certification/certify.sh" "$certification/verify.sh" "$src/certification/"
git init -q -b main "$src" || { echo "FAIL  git init failed."; exit 1; }
git -C "$src" add -A
commit -m "The commit main and feature are at on GitHub" || { echo "FAIL  git commit failed."; exit 1; }
git -C "$src" branch feature
git clone -q --bare "$src" "$remote" || { echo "FAIL  git clone failed."; exit 1; }
pushed="$(git -C "$src" rev-parse HEAD)"

# --- Running a case -----------------------------------------------------------

# What the Mac and tart look like to certify.sh. reset puts back a Mac where
# nothing is in the way: both VMs exist, the cert VM is running, and sleep is
# held off.
reset() {
  vms='neuromancer-base neuromancer-cert'
  vm_state='running'
  tart_list_fails=''
  sleep_disabled='1'
  lid_shut=''
  key="$work/key"
  path="$stubs"
  # A call of a stand-in that is a failure unless a case says otherwise.
  forbidden='^(tart (clone|run|delete|stop|set|ip)|ssh|scp|osascript)'
  # A call of a stand-in that the case has to make.
  required=''
  # Whether the case may leave files in the log folder.
  may_write_logs=''
}

# certify <option> ...
# Sets $code and $output. The repository certify.sh asks about is test/repo on
# GitHub, which git is told to read from the temporary folder.
certify() {
  : >"$calls"
  rm -rf "$logs"
  output="$(cd "$src" && env -i \
    HOME="$work/home" \
    PATH="$path:/usr/bin:/bin:/usr/sbin:/sbin" \
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_COUNT=1 \
    GIT_CONFIG_KEY_0="url.$remote.insteadOf" \
    GIT_CONFIG_VALUE_0="https://github.com/test/repo.git" \
    MAC_DEV_CONFIG_REPO=test/repo \
    CERT_SSH_KEY="$key" LOG_DIR="$logs" BOOT_TIMEOUT=1 \
    STUB_CALLS="$calls" STUB_VMS="$vms" STUB_VM_STATE="$vm_state" \
    STUB_TART_LIST_FAILS="$tart_list_fails" \
    STUB_SLEEP_DISABLED="$sleep_disabled" STUB_LID_SHUT="$lid_shut" \
    "$src/certification/certify.sh" "$@" 2>&1)"
  code=$?
}

# expect <name> <exit code> <pattern> ...
# Each pattern has to match one line of the output. Reads $code and $output.
expect() {
  local name="$1" want="$2" problems='' pattern tries=0
  shift 2
  [ "$code" -eq "$want" ] || problems="exit code $code, expected $want"
  for pattern in "$@"; do
    grep -Eq -- "$pattern" <<<"$output" \
      || problems="${problems:+$problems; }no line matching: $pattern"
  done
  if grep -Eq -- "$forbidden" "$calls"; then
    problems="${problems:+$problems; }it called: $(grep -E -- "$forbidden" "$calls" | tr '\n' ';')"
  fi
  if [ -n "$required" ]; then
    # certify.sh starts a VM in the background and does not wait for it, so
    # the call can be written a moment after certify.sh has exited.
    until grep -Eq -- "$required" "$calls" || [ "$tries" -ge 50 ]; do
      /bin/sleep 0.1
      tries=$((tries + 1))
    done
    grep -Eq -- "$required" "$calls" \
      || problems="${problems:+$problems; }it did not call: $required"
  fi
  if [ -z "$may_write_logs" ] && [ -e "$logs" ]; then
    problems="${problems:+$problems; }it wrote to the log folder"
  fi
  if [ -z "$problems" ]; then
    echo "ok    $name"
  else
    failures=$((failures + 1))
    echo "FAIL  $name"
    echo "        $problems"
    printf '        | %s\n' "${output//$'\n'/$'\n'        | }"
  fi
  reset
}

# A case that is refused for its options calls nothing at all.
expect_refused() {
  forbidden='.'
  expect "$1" 64 "$2"
}

reset

# --- The options --------------------------------------------------------------

certify --help
expect '--help prints the usage' 0 'certify\.sh --apply-branch <name>'

certify --nonsense
expect_refused 'an unknown option is refused' 'Unknown option: --nonsense'

certify --branch
expect_refused '--branch with no name is refused' '--branch needs a branch name'

certify --apply-branch
expect_refused '--apply-branch with no name is refused' '--apply-branch needs a branch name'

certify --verify-only --branch feature
expect_refused '--verify-only with --branch is refused' 'mean nothing with --verify-only'

certify --verify-only --apply-branch feature
expect_refused '--verify-only with --apply-branch is refused' 'mean nothing with --verify-only'

certify --verify-only --no-replace
expect_refused '--verify-only with --no-replace is refused' 'mean nothing with --verify-only'

certify --apply-branch feature --branch feature
expect_refused '--apply-branch with --branch is refused' 'mean nothing with --apply-branch'

certify --apply-branch feature --no-replace
expect_refused '--apply-branch with --no-replace is refused' 'mean nothing with --apply-branch'

for option in --branch --apply-branch; do
  certify "$option" ''
  expect_refused "$option with an empty name is refused" "Not a branch name: ''"

  certify "$option" 'two words'
  expect_refused "$option with a space in the name is refused" "Not a branch name: 'two words'"

  certify "$option" '-x'
  expect_refused "$option with a name that starts with a dash is refused" "Not a branch name: '-x'"

  certify "$option" 'a;b'
  expect_refused "$option with a shell character in the name is refused" "Not a branch name: 'a;b'"
done

# --- What the Mac has to have -------------------------------------------------

path="$stubs_without_tart"
certify
expect 'a Mac without tart stops the run' 1 'tart not found'

key="$work/no-such-key"
certify
expect 'a missing certification key stops the run' 1 'No certification SSH key at '

sleep_disabled='0'
lid_shut='Yes'
certify
expect 'a shut lid with sleep not held off stops the run' 1 \
  'The lid is shut and sleep is not held off' 'Amphetamine is not running'

sleep_disabled='0'
lid_shut='No'
vms=''
certify
expect 'an open lid with sleep not held off goes on to the next check' 1 \
  "Base VM 'neuromancer-base' not found"

# --- The VMs ------------------------------------------------------------------

vms='neuromancer-cert'
certify
expect 'a full run stops without the base VM' 1 "Base VM 'neuromancer-base' not found"

vms='neuromancer-base'
certify --apply-branch main
expect '--apply-branch stops without the cert VM' 1 \
  "Cert VM 'neuromancer-cert' not found\. Run a full certification first"

vms='neuromancer-base'
certify --verify-only
expect '--verify-only stops without the cert VM' 1 \
  "Cert VM 'neuromancer-cert' not found\. Run a full certification first"

vms='neuromancer-base neuromancer-cert-old'
certify --verify-only
expect 'a VM whose name only starts with the cert VM'"'"'s is not the cert VM' 1 \
  "Cert VM 'neuromancer-cert' not found"

tart_list_fails='yes'
certify --verify-only
expect 'a tart that cannot list its VMs stops the run' 1 'Could not list the tart VMs'

may_write_logs='yes'
certify --no-replace
expect '--no-replace stops when the cert VM exists, and removes nothing' 1 \
  "Cert VM 'neuromancer-cert' exists and --no-replace was given\. Nothing was changed"

# --- The branch and the checkout ----------------------------------------------

certify --branch not-pushed
expect '--branch stops for a branch that is not on GitHub' 1 \
  "Branch 'not-pushed' is not on GitHub in test/repo\. Push it first"

certify --apply-branch not-pushed
expect '--apply-branch stops for a branch that is not on GitHub' 1 \
  "Branch 'not-pushed' is not on GitHub in test/repo\. Push it first"

# The checkout one commit ahead of what GitHub has.
commit --allow-empty -m "A commit that is not on GitHub"

certify --branch main
expect '--branch main stops when the checkout is at another commit' 1 \
  "This checkout is at [0-9a-f]{40}, but 'main' on GitHub is at $pushed" \
  'Check out main and pull, or certify the change from its own branch: --branch <branch>'

certify --apply-branch main
expect '--apply-branch main stops when the checkout is at another commit' 1 \
  "This checkout is at [0-9a-f]{40}, but 'main' on GitHub is at $pushed" \
  'Check out main and pull, or apply the change from its own branch: --apply-branch <branch>'

certify --apply-branch feature
expect '--apply-branch of another branch stops when the checkout is at another commit' 1 \
  "but 'feature' on GitHub is at $pushed" \
  "Check out 'feature' and push or pull until they match"

# A run with no option goes on to clone the base VM, which the stand-in
# refuses. It is the one case that may reach a command that changes a VM.
vms='neuromancer-base'
may_write_logs='yes'
forbidden='^(tart (run|delete|stop|set|ip)|ssh|scp|osascript)'
certify
expect 'a run with no option only warns when the checkout is at another commit' 1 \
  "This checkout is at [0-9a-f]{40}, but main on GitHub is at $pushed" \
  'Cloning neuromancer-base -> neuromancer-cert'
git -C "$src" reset -q --hard "$pushed"

# verify.sh with a change that is in no commit.
echo '# a change in no commit' >>"$src/certification/verify.sh"

certify --branch main
expect '--branch main stops when verify.sh has uncommitted changes' 1 \
  'certification/verify\.sh has uncommitted changes' \
  'push it, and certify that: --branch <branch>'

certify --apply-branch main
expect '--apply-branch main stops when verify.sh has uncommitted changes' 1 \
  'certification/verify\.sh has uncommitted changes' \
  'push it, and apply that: --apply-branch <branch>'

certify --apply-branch feature
expect '--apply-branch of another branch stops when verify.sh has uncommitted changes' 1 \
  'certification/verify\.sh has uncommitted changes' \
  'Commit and push it, or discard the changes'

git -C "$src" checkout -q -- certification/verify.sh

# --- With nothing in the way --------------------------------------------------

# Each of these gets as far as waiting for a VM that never answers, which shows
# that the stops above are not the only thing these options can do here.
may_write_logs='yes'
forbidden='^(tart (clone|run|delete|stop|set)|ssh|scp|osascript)'
certify --apply-branch main
expect '--apply-branch with nothing wrong goes on to wait for the running VM' 1 \
  "main is at $pushed" 'neuromancer-cert is already running' \
  'VM did not become reachable over SSH within 1s'

may_write_logs='yes'
forbidden='^(tart (clone|run|delete|stop|set)|ssh|scp|osascript)'
certify --verify-only
expect '--verify-only with nothing wrong goes on to wait for the running VM' 1 \
  'neuromancer-cert is already running' \
  'VM did not become reachable over SSH within 1s'

may_write_logs='yes'
forbidden='^(tart (clone|delete|stop|set)|ssh|scp|osascript)'
required='^tart run neuromancer-cert --no-graphics$'
vm_state='stopped'
certify --verify-only
expect '--verify-only starts a cert VM that is stopped' 1 \
  'Starting neuromancer-cert \(was stopped\)' \
  'VM did not become reachable over SSH within 1s'

may_write_logs='yes'
forbidden='^(tart (clone|delete|stop|set)|ssh|scp|osascript)'
required='^tart run neuromancer-cert --no-graphics$'
vm_state='stopped'
certify --apply-branch feature
expect '--apply-branch starts a cert VM that is stopped' 1 \
  "feature is at $pushed" 'Starting neuromancer-cert \(was stopped\)' \
  'VM did not become reachable over SSH within 1s'

echo
if [ "$failures" -eq 0 ]; then
  echo "All cases passed."
else
  echo "$failures failed."
  exit 1
fi
