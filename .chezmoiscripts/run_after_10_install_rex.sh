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
# itself, and this script never replaces it.
#
# THE APP IS CHECKED BEFORE IT IS COPIED. curl does not mark a download as
# quarantined, so Gatekeeper would not look at this app when it is first
# opened. The script asks instead: the signature has to be valid, the signing
# team has to be Superlogical's, and Gatekeeper has to call it notarized. The
# team is checked instead of a checksum, because the address always serves
# the newest release and a checksum would break on every one.
#
# SOME OF THE APP'S SETTINGS ARE WRITTEN WHEN IT IS INSTALLED, into its
# preferences, before it has ever been opened. The app keeps what it finds
# there: tried on cortex on 2026-12-03, with each of the first two keys.
#
#   RexAppUpdateAutomation = download   Updates are downloaded and offered,
#                                       and none installs until asked. The
#                                       app's default installs them.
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
#                                       draw: the one this repo installs, and
#                                       the one Warp was set to by hand. Found
#                                       and untried in the same way.
#
# They are written only here, with the install. On a Mac that has Rex, the
# settings are the app's to keep, and verify.sh says when one of the first
# two has moved. It does not look at the layout, the icon or the font.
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
# folder and exits.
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

# Said nothing about, because this is every apply but the first.
if [ -d "$APP" ]; then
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
# put in place, because an apply that finds Rex.app does nothing more. A write
# that fails stops the script here, with no Rex.app, and the next apply does
# all of it again.
defaults write "$PREFS_DOMAIN" RexAppUpdateAutomation download
defaults write "$PREFS_DOMAIN" rex.agents.names-sessions -bool true
defaults write "$PREFS_DOMAIN" Workspace.tabStyle vertical
defaults write "$PREFS_DOMAIN" Workspace.sidebarPosition left
defaults write "$PREFS_DOMAIN" Workspace.appIcon vibe
defaults write "$PREFS_DOMAIN" Workspace.appIconVisibility menuBarOnly
defaults write "$PREFS_DOMAIN" Workspace.terminalFontName "MesloLGS NF"

mv "$STAGED" "$APP"

echo ">> Rex installed. Open it once and add the remote hosts, as \"Rex\" in the README says."
