#!/bin/bash
#
# Rex -- a terminal with a server behind it, which holds the sessions so they
# outlive the window and the connection. https://www.superlogical.com/rex/
# "Rex" in the README says what it is used for here.
#
# A script and not a line in .Brewfile because Rex has no Homebrew cask and is
# not in the App Store. If a cask appears, this script goes and a cask line
# takes its place.
#
# It downloads the publisher's disk image and copies Rex.app to /Applications
# when no Rex.app is there. An installed Rex is left alone: the app updates
# itself, and this script never replaces it. Seven of the app's settings are
# another matter: the script keeps those on every apply, and has a running
# Rex server read its config file again.
#
# THE APP IS CHECKED BEFORE IT IS COPIED. curl does not mark a download as
# quarantined, so Gatekeeper would not look at this app when it is first
# opened. The script asks instead: the signature has to be valid, the signing
# team has to be Superlogical's, and Gatekeeper has to call it notarized. The
# team is checked instead of a checksum, because the address always serves
# the newest release and a checksum would break on every one.
#
# SEVEN OF THE APP'S SETTINGS ARE KEPT, in its preferences. With the install
# they are written before the app has ever been opened, and the app keeps
# what it finds there: tried on cortex on 2026-12-03, with each of the first
# two keys.
#
#   RexAppUpdateAutomation = install    The app installs its updates
#                                       unasked, relaunching when its window
#                                       is not showing. This is the app's
#                                       default, written so that a change
#                                       made in the app goes back.
#   rex.agents.names-sessions = true    "Let agents name sessions" on, so an
#                                       agent labels its session after its
#                                       task. When it starts, and when the
#                                       setting changes, the app rewrites its
#                                       session-start hook in
#                                       ~/.claude/settings.json and its skill,
#                                       ~/.claude/skills/rex/SKILL.md, to
#                                       match this setting. chezmoi manages
#                                       both, and the repo has the form the
#                                       app writes when it is on. On is the
#                                       app's default, and it is written all
#                                       the same, so the files and the
#                                       setting agree by more than a default.
#                                       With it off, the app changes both
#                                       files and chezmoi asks about them at
#                                       the next apply.
#
#   Workspace.tabStyle = vertical       The tabs in a column at the left of
#   Workspace.sidebarPosition = left    the window, not in a row along the
#                                       top. A preference, and nothing here
#                                       depends on it. These are the two keys
#                                       that changed when the layout was
#                                       chosen in the app. Writing them before
#                                       a first launch has not been tried.
#   Workspace.appIcon = vibe            The app's icon, and where it shows: in
#   Workspace.appIconVisibility         the menu bar and not in the Dock. A
#     = menuBarOnly                     preference too, found and untried in
#                                       the same way.
#   Workspace.terminalFontName          The terminal's font, which has to be a
#     = MesloLGS NF                     Nerd Font for the prompt's symbols to
#                                       draw: the one this repo installs.
#                                       Found and untried in the same way.
#
# ON EVERY APPLY AFTER THAT, each of the seven is read, and one that is not
# as above is written again. The script prints a line for each one it
# corrects, with what it found, and says nothing when all seven are right. So
# a setting changed in the app goes back at the next apply: to change one for
# good, change it here and in verify.sh, which checks all seven.
#
# A write does not reach a running Rex. Tried on Neuromancer on 2026-12-04
# with Rex 1.0.1 and Workspace.tabStyle: written while the app ran, the new
# value changed nothing, a new window included; the app did not write the key
# back when it quit; and it used the new value when it next started. So the
# script writes whether or not Rex is running, and when it is, says that the
# correction shows once Rex is reopened. The other six keys were not tried.
#
# The comparison is of what `defaults read` prints, which is 1 for a boolean
# that is true. A key holding the right value as another type passes.
#
# THE SERVER READS ITS CONFIG FILE AGAIN on every apply but the one that
# installs the app. chezmoi manages ~/.config/rex/init.lua, and a server
# reads that file only when it starts and at `rex config reload`. Without the
# reload, a change to the file would wait for the server's next start, which
# on a Mac is its next restart.
# When no server is running the reload fails and nothing is said: the next
# server to start reads the file.
#
# NOTHING ELSE IS SET UP HERE. The `rex` command is a link chezmoi manages,
# ~/.local/bin/rex, into the app bundle. The agent skill is a file chezmoi
# manages. The remote hosts are added by hand: the README says how.
#
# run_ and not run_onchange_, so it runs on every apply, as scripts 08 and 09
# do. Nothing in the repo changes when the app goes missing, so an onchange
# script would have to be keyed on the state of the machine, as script 06 is.
# That leaves the script pending after the apply in which it installs the
# app, because the state it was rendered with has changed, and verify.sh
# reads a pending onchange script as drift: a rebuild is one apply, and would
# fail its certification with Rex installed. A run_ script is never pending
# in that sense, and .chezmoi.toml.tmpl leaves such scripts out of
# `chezmoi status`. On an apply where Rex is installed, this one tests for a
# folder, reads the seven settings, asks for the reload and exits.
#
# No sudo: an administrator can write to /Applications.

set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
  echo "❌ Do not run 'sudo chezmoi apply'." >&2
  echo "   Rex would be installed owned by root, and could not update itself." >&2
  echo "   Instead:  chezmoi apply" >&2
  exit 1
fi

APP="/Applications/Rex.app"
DMG_URL="https://blob.superlogical.com/download/rex-app/stable/latest.dmg"
# The Developer ID team of Superlogical, Inc.
SIGNING_TEAM="AG92C3PT77"
# Where the app keeps its settings.
PREFS_DOMAIN="com.superlogical.rex"

# The settings this script keeps: see the top of this file. Each line is a
# key, the type `defaults write` is given, and the value.
SETTINGS=(
  "RexAppUpdateAutomation|string|install"
  "rex.agents.names-sessions|bool|true"
  "Workspace.tabStyle|string|vertical"
  "Workspace.sidebarPosition|string|left"
  "Workspace.appIcon|string|vibe"
  "Workspace.appIconVisibility|string|menuBarOnly"
  "Workspace.terminalFontName|string|MesloLGS NF"
)

# Writes each setting that is not as SETTINGS has it. With "report" it prints
# a line for each one it writes. With "quiet" it prints nothing: at the
# install every key is new, and none of the writes is a correction.
keep_settings() {
  local mode="$1" entry key type want shown found corrected=0
  for entry in "${SETTINGS[@]}"; do
    IFS='|' read -r key type want <<<"$entry"
    shown="$want"
    if [ "$type" = "bool" ]; then
      if [ "$want" = "true" ]; then shown=1; else shown=0; fi
    fi
    # `defaults read` fails for a key that is not set.
    if found="$(defaults read "$PREFS_DOMAIN" "$key" 2>/dev/null)"; then
      if [ "$found" = "$shown" ]; then
        continue
      fi
      found="was $found"
    else
      found="was not set"
    fi
    defaults write "$PREFS_DOMAIN" "$key" "-$type" "$want"
    if [ "$mode" = "report" ]; then
      echo ">> Rex setting $key $found: set to $shown."
      corrected=$((corrected + 1))
    fi
  done
  if [ "$corrected" -gt 0 ] && pgrep -x Rex >/dev/null; then
    echo ">> Rex is running, and reads its settings when it starts. Quit and reopen it to see the change."
  fi
}

# Every apply but the first: nothing is said unless a setting was corrected.
if [ -d "$APP" ]; then
  keep_settings report
  # --autostart=false: with no server running there is nothing to reload, and
  # this must not start one.
  "$HOME/.local/bin/rex" --autostart=false config reload >/dev/null 2>&1 || true
  exit 0
fi

# Whether the app at $1 has a valid signature, was signed by the team above,
# and is notarized. Says which of the three failed. Each tool's answer is read
# whole and then searched, never piped into grep -q: under pipefail, a grep -q
# that exits on its match while the tool is still writing fails the pipeline.
# codesign and spctl both report on stderr.
check_app() {
  local app="$1" details assessment line
  if ! codesign --verify --deep --strict "$app" 2>/dev/null; then
    echo "❌ $app does not have a valid code signature." >&2
    return 1
  fi
  if ! details="$(codesign --display --verbose=2 "$app" 2>&1)" \
    || ! grep -qx "TeamIdentifier=$SIGNING_TEAM" <<<"$details"; then
    echo "❌ $app is not signed by team $SIGNING_TEAM." >&2
    return 1
  fi
  if ! assessment="$(spctl --assess --type execute -vv "$app" 2>&1)" \
    || ! grep -qx "source=Notarized Developer ID" <<<"$assessment"; then
    echo "❌ Gatekeeper does not accept $app as a notarized app. It said:" >&2
    while IFS= read -r line; do echo "     $line" >&2; done <<<"$assessment"
    return 1
  fi
}

WORK_DIR="$(mktemp -d)"
MOUNT_POINT="$WORK_DIR/mnt"
# The copy is made under another name in /Applications and renamed at the end,
# so a copy that stopped partway is never taken for an installed Rex.
STAGED="/Applications/.Rex.installing.$$.app"
cleanup() {
  if [ -d "$MOUNT_POINT" ]; then
    hdiutil detach -quiet "$MOUNT_POINT" 2>/dev/null || true
  fi
  rm -rf "$WORK_DIR" "$STAGED"
}
trap cleanup EXIT

echo ">> Downloading Rex..."
curl -fsSL -o "$WORK_DIR/rex.dmg" "$DMG_URL"

mkdir "$MOUNT_POINT"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MOUNT_POINT" "$WORK_DIR/rex.dmg"

if [ ! -d "$MOUNT_POINT/Rex.app" ]; then
  echo "❌ The disk image no longer contains Rex.app; the download has changed shape." >&2
  exit 1
fi

if ! check_app "$MOUNT_POINT/Rex.app"; then
  echo "   Not installing it." >&2
  exit 1
fi

echo ">> Installing Rex $(defaults read "$MOUNT_POINT/Rex.app/Contents/Info.plist" CFBundleShortVersionString) to $APP..."
if ! ditto "$MOUNT_POINT/Rex.app" "$STAGED"; then
  echo "❌ Could not copy Rex.app to /Applications. Is $(id -un) an administrator?" >&2
  exit 1
fi

# The copy is checked as well: it is the one that will run.
if ! check_app "$STAGED"; then
  echo "   The copy in /Applications failed the check the disk image passed. Not installing it." >&2
  exit 1
fi

# The settings: see the top of this file. They are written before the app is
# put in place, so that they are there when it is first opened. A write that
# fails stops the script here, with no Rex.app, and the next apply does all
# of it again.
keep_settings quiet

mv "$STAGED" "$APP"

echo ">> Rex installed. Open it once and add the remote hosts, as \"Rex\" in the README says."
