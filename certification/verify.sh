#!/bin/bash
#
# Verify a provisioned machine by its outcomes, not by exit codes.
#
# A provisioning script that returns zero has proved nothing. The failure that
# justified certifying windows-dev-config was a script that ran before its own config
# file existed, found nothing to do, and reported "all tools are installed" --
# true, and completely meaningless. Every check here looks at the machine.
#
# Runs inside the certification VM (certify.sh copies it there and runs it as a
# file -- never piped to `bash -s`, because the first check that reads stdin
# would then swallow the rest of the script), but it is
# deliberately standalone: run it on the real Mac too, any time you want to know
# whether the machine still matches the repo.
#
#   ./certification/verify.sh
#   SKIP_MAS=1 ./certification/verify.sh    # tolerate missing App Store apps

# The tildes below are display text in human-readable messages, not paths.
# shellcheck disable=SC2088

set -uo pipefail   # deliberately no -e: every check must run, then report

SKIP_MAS="${SKIP_MAS:-0}"

PASS=0
FAIL=0
WARNED=0
EXCLUDED=0

green() { printf '\033[32m%s\033[0m' "$*"; }
red()   { printf '\033[31m%s\033[0m' "$*"; }
amber() { printf '\033[33m%s\033[0m' "$*"; }
dim()   { printf '\033[2m%s\033[0m' "$*"; }

ok()      { PASS=$((PASS + 1));   printf '  %s  %s\n' "$(green PASS)" "$1"; }
bad()     { FAIL=$((FAIL + 1));   printf '  %s  %s\n' "$(red FAIL)" "$1"; [ $# -gt 1 ] && printf '        %s\n' "$2"; return 0; }
caution() { WARNED=$((WARNED + 1)); printf '  %s  %s\n' "$(amber WARN)" "$1"; [ $# -gt 1 ] && printf '        %s\n' "$2"; return 0; }
section() { printf '\n\033[1m%s\033[0m\n' "$1"; }

# SKIP is not WARN, and the difference is the whole point.
#
# WARN means something unexpected: look at it. SKIP means a known, declared,
# permanent limitation of running in a VM -- it will be reported on every run,
# for ever, and there is nothing to be done about it here.
#
# Reporting those as warnings teaches you to skim past warnings, which is the
# failure this repo already describes for chezmoi drift: constant false drift
# trains you to ignore the one command that tells you the repo is honest. A
# warning you are expected to ignore devalues every warning beside it.
#
# The exclusion list is declared in one place, deliberately. Anything not on it
# that fails is a FAIL -- nothing can quietly promote itself to "expected".
excluded() { EXCLUDED=$((EXCLUDED + 1)); printf '  %s  %s\n' "$(dim SKIP)" "$1"; [ $# -gt 1 ] && printf '        %s\n' "$(dim "$2")"; return 0; }

[ -x /opt/homebrew/bin/brew ] && eval "$(/opt/homebrew/bin/brew shellenv)"
MISE_DIR="$HOME/.local/share/mise"
export PATH="$MISE_DIR/shims:$PATH"

printf '\033[1mVerifying %s (%s)\033[0m\n' "$(scutil --get ComputerName 2>/dev/null || echo '?')" "$(sw_vers -productVersion)"

# Homebrew's own skip lists, cleared before anything asks brew a question.
#
# `brew bundle check` leaves out whatever HOMEBREW_BUNDLE_MAS_SKIP,
# HOMEBREW_BUNDLE_CASK_SKIP and their kind name. Inherited from the shell that
# started this script, they would drop entries from the check without a word:
# the result would say nothing failed and nothing was excluded, about a
# Brewfile that was only partly checked. The one skip this script allows is the
# one it sets itself, under SKIP_MAS=1, and reports as excluded.
#
# compgen -A variable lists the names that start with the prefix. It is a
# builtin, so /bin/bash 3.2 has it and no pipeline is involved.
for skip_name in $(compgen -A variable HOMEBREW_BUNDLE_); do
  case "$skip_name" in
    *_SKIP)
      printf '  %s  %s is set in the environment; ignored\n' "$(dim NOTE)" "$skip_name"
      unset "$skip_name"
      ;;
  esac
done

# The second skip this script sets itself. .Brewfile declares Tailscale twice,
# and a Mac runs one of the two: the app on a MacBook, the daemon on a Mac with
# no battery, which is what the certification VM is. The entry this Mac does
# not run is left out of `brew bundle check`, as brew-bundle-this-mac leaves it
# out for scripts 02 and 99. The rule is written again here and that script is
# not called: this is the audit of what it did. Nothing is reported as
# excluded, because nothing goes unchecked: the Tailscale section below fails
# if the variant left out is installed.
#
# Here and below, text is read into a variable and searched with a
# here-string, never piped into grep -q: under pipefail, a grep -q that exits
# on its match while the other side is still writing makes the pipeline fail,
# and a match would be reported as none. A pmset that fails counts as no
# battery whatever it printed, as it did when this was a pipeline.
power_sources="$(pmset -g ps 2>/dev/null)" || power_sources=""
if grep -q "InternalBattery" <<<"$power_sources"; then
  TAILSCALE_VARIANT=app
  export HOMEBREW_BUNDLE_BREW_SKIP="tailscale"
else
  TAILSCALE_VARIANT=daemon
  export HOMEBREW_BUNDLE_CASK_SKIP="tailscale-app"
fi

# Run a command as root, for a check that can only be made as root.
#
# Prints the command's output and returns its status, with one exception: it
# returns $ROOT_READ_ASKED, and prints nothing, when sudo would not run the
# command without asking for a password. The caller turns that into a warning,
# because it is a check that was not made, not a check that failed.
#
# The commands are the ones in sudoers-verify-reads, which script 11 installs
# so that they need no password. Each has to be written here as it is there,
# full path and arguments: the rule allows nothing else. Where the rule is
# missing, `sudo -v` beforehand has the same effect for a few minutes.
#
# "Asked for a password" is read from sudo's own message and from nothing
# else: "a password is required" from sudo, "interactive authentication is
# required" from sudo-rs. LC_ALL=C keeps the message in English. Anything else
# sudo says is passed on and the status is the failure it was. A command that
# itself exits with $ROOT_READ_ASKED is reported as a plain failure.
#
# --no-cache, given before the command, makes sudo ignore a password typed
# earlier in the session. The answer then says what the rule allows, not what
# `sudo -v` did.
#
# --with-stderr, also given before the command, prints what the command wrote
# to standard error after its output, for a command whose complaints are the
# thing being read.
ROOT_READ_ASKED=75
root_read() {
  local err status flags=(-n) with_stderr=0
  while :; do
    case "${1:-}" in
      --no-cache) flags=(-n -k); shift ;;
      --with-stderr) with_stderr=1; shift ;;
      *) break ;;
    esac
  done
  { err="$({ LC_ALL=C sudo "${flags[@]}" "$@" 1>&3; } 2>&1)"; status=$?; } 3>&1
  if grep -qE '^sudo: (a password is required|interactive authentication is required)' <<<"$err"; then
    return "$ROOT_READ_ASKED"
  fi
  if [ "$with_stderr" -eq 1 ]; then
    [ -z "$err" ] || printf '%s\n' "$err"
  else
    grep '^sudo: ' <<<"$err" >&2 || true
  fi
  [ "$status" -ne "$ROOT_READ_ASKED" ] || return 1
  return "$status"
}

# --- Foundations -----------------------------------------------------------

section "Foundations"

if [ "$(uname -m)" = "arm64" ]; then
  ok "Apple Silicon (arm64)"
else
  bad "Not Apple Silicon" "uname -m = $(uname -m)"
fi

if /usr/bin/xcode-select -p >/dev/null 2>&1; then
  ok "Command Line Tools installed"
else
  bad "Command Line Tools missing" "xcrun, and therefore SDKROOT, will not work"
fi

if [ -x /opt/homebrew/bin/brew ]; then
  ok "Homebrew at /opt/homebrew"
else
  bad "Homebrew missing"
fi

# --- chezmoi ---------------------------------------------------------------

section "chezmoi"

if command -v chezmoi >/dev/null 2>&1; then
  ok "chezmoi installed ($(chezmoi --version | awk '{print $3}' | tr -d ,))"

  # Always-run scripts are excluded: script 99 is pending after every apply, so
  # it would read as drift on a clean machine. The flag is passed here, although
  # .chezmoi.toml.tmpl sets the same thing, so this check does not depend on the
  # machine's config having been regenerated. Changed files and pending onchange
  # scripts still show.
  status_out="$(chezmoi status --exclude=always 2>&1)"
  if [ -z "$status_out" ]; then
    ok "chezmoi status is empty (no drift)"
  else
    bad "chezmoi reports drift" "$(printf '%s' "$status_out" | head -5 | tr '\n' ' ')"
  fi

  SRC="$(chezmoi source-path 2>/dev/null || echo "$HOME/.local/share/chezmoi")"
  if [ -d "$SRC/.git" ]; then
    ok "chezmoi source directory is a git checkout"
  else
    bad "chezmoi source directory missing or not a git checkout"
  fi

  # The hooks that stop a commit on main or stable, and a push to stable of a
  # commit that was not certified. git runs a versioned hook only when the
  # clone's own config points at it, which script 08 sees to. --local, because
  # a core.hooksPath in ~/.gitconfig would say nothing about this clone.
  hooks_path="$(git -C "$SRC" config --local --get core.hooksPath 2>/dev/null || true)"
  if [ "$hooks_path" = ".githooks" ]; then
    ok "chezmoi source runs the hooks in .githooks"
  else
    bad "core.hooksPath in the chezmoi source is '${hooks_path:-unset}', not .githooks" "script 08 sets it"
  fi
  for hook in pre-commit pre-push; do
    if [ -x "$SRC/.githooks/$hook" ]; then
      ok ".githooks/$hook is executable"
    else
      bad ".githooks/$hook is missing or not executable" "git skips a hook it cannot run"
    fi
  done
else
  bad "chezmoi not installed"
fi

# --- Managed files landed --------------------------------------------------

section "Managed files"

for f in .zshrc .zprofile .zshenv .Brewfile .gitconfig .p10k.zsh \
         .config/mise/config.toml .ssh/config .ssh/authorized_keys; do
  if [ -f "$HOME/$f" ]; then
    ok "~/$f"
  else
    bad "~/$f missing"
  fi
done

# The README used to be deployed to the home directory because it was not in
# .chezmoiignore. Anything in the source root without a leading dot becomes a
# target -- this check exists so that trap cannot come back unnoticed.
if [ -e "$HOME/README.md" ]; then
  caution "~/README.md exists" "the repo README should not be deployed; check .chezmoiignore"
else
  ok "~/README.md correctly not deployed"
fi

# --- Homebrew packages -----------------------------------------------------

section "Homebrew packages"

BREWFILE="$HOME/.Brewfile"
if [ -f "$BREWFILE" ]; then
  mas_ids=$(awk -F'id:' '/^mas /{gsub(/[^0-9]/, "", $2); if ($2 != "") print $2}' "$BREWFILE" | tr '\n' ' ')
  mas_count=$(printf '%s' "$mas_ids" | wc -w | tr -d ' ')

  # HOMEBREW_BUNDLE_NO_UPGRADE is what makes this a check for *presence* rather
  # than for freshness. Without it, every installed-but-outdated cask reports as
  # unsatisfied, which drowns the genuinely missing entries in noise. Whether
  # things are up to date is topgrade's job, not certification's.
  if [ "$SKIP_MAS" = "1" ]; then
    check_out="$(HOMEBREW_BUNDLE_NO_UPGRADE=1 HOMEBREW_BUNDLE_MAS_SKIP="$mas_ids" \
                 brew bundle check --file="$BREWFILE" --verbose 2>&1)"
  else
    check_out="$(HOMEBREW_BUNDLE_NO_UPGRADE=1 \
                 brew bundle check --file="$BREWFILE" --verbose 2>&1)"
  fi

  # Entries an Apple Silicon VM structurally cannot satisfy. Named individually,
  # with the reason, rather than hidden behind a blanket "VM mode" -- an
  # exception you cannot enumerate is indistinguishable from a bug you have
  # stopped noticing.
  #
  #   zoom               its installer package's postinstall scripts fail in
  #                      a VM
  #   openai/tools/tart  macOS refuses Homebrew's change to the binary inside
  #                      tart.app over ssh, and a VM cannot create VMs
  #
  # Both install and work on real hardware; that cannot be proven here. An
  # entry is matched as a whole word of brew's line, so `openai/tools/tart`
  # does not also excuse another formula whose name starts with it.
  vm_exceptions='zoom openai/tools/tart'

  if grep -q "dependencies are satisfied" <<<"$check_out"; then
    ok "brew bundle check satisfied$([ "$SKIP_MAS" = 1 ] && echo " (excluding $mas_count App Store apps)")"
  else
    missing_list="$(printf '%s\n' "$check_out" | grep '^→' | sed 's/^→ //')"

    if [ "$SKIP_MAS" = "1" ]; then
      excepted=""
      remaining=""
      while IFS= read -r line; do
        [ -n "$line" ] || continue
        hit=0
        for e in $vm_exceptions; do
          case "$line" in *" $e "*) hit=1 ;; esac
        done
        if [ "$hit" = 1 ]; then
          excepted="$excepted$line
"
        else
          remaining="$remaining$line
"
        fi
      done <<EOF
$missing_list
EOF
      missing_list="$(printf '%s' "$remaining")"
      excepted_n="$(printf '%s' "$excepted" | grep -c . || true)"
      if [ "${excepted_n:-0}" -gt 0 ]; then
        excluded "$excepted_n Brewfile entr$([ "$excepted_n" = 1 ] && echo y || echo ies) cannot work in a VM" \
                 "structural, not drift -- verify on real hardware"
        printf '%s' "$excepted" | sed 's/^/          /'
      fi
    fi

    missing_n="$(printf '%s' "$missing_list" | grep -c . || true)"
    if [ "${missing_n:-0}" -eq 0 ]; then
      ok "brew bundle check satisfied$([ "$SKIP_MAS" = 1 ] && echo " (excluding App Store apps and VM-incompatible entries)")"
    else
      bad "brew bundle check: $missing_n entr$([ "$missing_n" = 1 ] && echo y || echo ies) unsatisfied"
      printf '%s' "$missing_list" | head -10 | sed 's/^/          /'
    fi
  fi

  if [ "$SKIP_MAS" = "1" ] && [ "$mas_count" -gt 0 ]; then
    excluded "$mas_count App Store apps not verified" \
             "no App Store sign-in exists in any Apple Silicon VM -- verify on real hardware"
  fi
else
  bad "~/.Brewfile missing -- cannot check packages"
fi

# The command-line tools that come as casks. A WARN, not a FAIL: the tool is
# installed, and one command clears the flag. While it is flagged, a run from
# an ssh session is killed. Seen when the cask was
# installed or upgraded outside script 02 and topgrade, or when
# clear-cask-tool-quarantine left the flag because a signature check failed.
for cask_tool in arbitre goreleaser; do
  for cask_tool_file in "/opt/homebrew/Caskroom/$cask_tool"/*/"$cask_tool"; do
    [ -f "$cask_tool_file" ] || continue
    if /usr/bin/xattr -p com.apple.quarantine "$cask_tool_file" >/dev/null 2>&1; then
      caution "$cask_tool is still quarantined" "run ~/.local/bin/clear-cask-tool-quarantine"
    else
      ok "$cask_tool not quarantined"
    fi
  done
done

# --- VS Code extensions ----------------------------------------------------

section "VS Code"

if command -v code >/dev/null 2>&1; then
  # Check each declared extension individually, not the count.
  #
  # Comparing totals was worthless: extensions pulled in as dependencies of
  # packs inflate the number, so 53 installed against 50 declared "passed"
  # while saying nothing about *which* 53. Ten declared extensions could be
  # missing and thirteen dependencies present, and the count would still look
  # healthy. Names, not arithmetic.
  # Both lists are built ONCE, before either loop.
  #
  # An earlier version ran the `sed` that builds the declared list inline inside
  # the comparison pipeline, inside a `while read` loop fed by a heredoc. That
  # reported sixteen perfectly ordinary extensions as undeclared. Hoisting the
  # substitution into a variable fixed it. Whatever the precise interaction, the
  # lesson is cheap: build your lists first, compare second.
  installed_list="$(code --list-extensions 2>/dev/null | tr '[:upper:]' '[:lower:]' | sort)"
  declared_list="$(sed -n 's/^vscode "\([^"]*\)".*/\1/p' "$BREWFILE" | tr '[:upper:]' '[:lower:]' | sort)"

  declared_n="$(printf '%s\n' "$declared_list" | grep -c . || true)"
  installed_n="$(printf '%s\n' "$installed_list" | grep -c . || true)"

  # Declared but absent. Names, not arithmetic: comparing totals was worthless,
  # because extensions pulled in as dependencies inflate the count. "53
  # installed, 50 declared" passed while saying nothing about which 53.
  missing_ext="$(comm -23 <(printf '%s\n' "$declared_list") <(printf '%s\n' "$installed_list") | tr '\n' ' ')"
  if [ -z "$(printf '%s' "$missing_ext" | tr -d ' ')" ]; then
    ok "all $declared_n declared extensions installed ($installed_n present in total)"
  else
    bad "declared extensions missing: $missing_ext"
  fi

  # Present but undeclared -- the pack-drift window. An extension pack can gain
  # a member upstream that you never chose; it arrives on the next install and
  # shows up on a rebuild, undeclared. That is how ms-vscode-remote.remote-ssh
  # came to exist in the certification VM and not on the real Mac, with
  # `brew bundle check` passing on both because nothing had asked.
  #
  # A warning, not a failure: dependencies legitimately arrive this way and a
  # rebuild should not fail over an extra editor plugin. It says the repo has
  # fallen behind the machine, which is fixed at leisure with a dump and re-add.
  extra_ext="$(comm -13 <(printf '%s\n' "$declared_list") <(printf '%s\n' "$installed_list") | tr '\n' ' ')"
  if [ -z "$(printf '%s' "$extra_ext" | tr -d ' ')" ]; then
    ok "no undeclared extensions (.Brewfile fully determines the set)"
  else
    caution "installed but not declared: $extra_ext" \
            "adopt with 'brew bundle dump --global --force; chezmoi re-add ~/.Brewfile', or uninstall"
  fi
else
  bad "code CLI not on PATH" "the visual-studio-code cask should provide it"
fi

# --- Runtimes --------------------------------------------------------------

section "Runtimes (mise)"

mise_config="$HOME/.config/mise/config.toml"
if command -v mise >/dev/null 2>&1; then
  ok "mise installed ($(mise --version 2>/dev/null | awk '{print $1}'))"

  if [ -f "$mise_config" ]; then
    # Asked from /, where the global config is the only one mise reads: the
    # answer is about what this repo declares, not about the directory this
    # script was started in.
    mise_list="$(cd / && mise ls --global --missing --no-header 2>/dev/null)"
    mise_exit=$?
    mise_missing="$(awk 'NF { printf "%s%s", sep, $1; sep = " " }' <<<"$mise_list")"
    declared=$(awk '/^\[tools\]/ { t = 1; next } /^\[/ { t = 0 } t && /^[^#[:space:]].*=/ { n++ } END { print n + 0 }' "$mise_config")
    if [ "$mise_exit" -ne 0 ]; then
      bad "mise could not list its tools (exit $mise_exit)" "see: mise ls --global --missing"
    elif [ "$declared" -eq 0 ]; then
      bad "no tools declared in ~/.config/mise/config.toml"
    elif [ -n "$mise_missing" ]; then
      bad "declared in config.toml but not installed: $mise_missing"
    else
      ok "all $declared tools declared in config.toml installed"
    fi

    # The runtimes are pinned to exact versions, so the version is checked too.
    for tool in go node python ruby rust; do
      want="$(sed -n "s/^${tool}[[:space:]]*=[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$mise_config" | head -1)"
      got="$(cd / && mise current "$tool" 2>/dev/null | awk '{print $1}')"
      if [ -z "$want" ]; then
        bad "$tool is not pinned in config.toml"
      elif [ "$got" = "$want" ]; then
        ok "$tool $got"
      else
        bad "$tool resolves to ${got:-nothing}, config.toml pins $want"
      fi
    done

    # The shims must actually be the thing a shell reaches, not just present.
    for bin in ruby node python go; do
      resolved="$(command -v "$bin" 2>/dev/null || true)"
      case "$resolved" in
        "$MISE_DIR"/shims/*) ok "$bin resolves through mise shims" ;;
        "") bad "$bin not on PATH" ;;
        *)  caution "$bin resolves to $resolved" "expected a mise shim" ;;
      esac
    done
  else
    bad "~/.config/mise/config.toml missing"
  fi
else
  bad "mise not on PATH" "script 02 installs it from .Brewfile"
fi

# --- Shell environment -----------------------------------------------------

section "Shell environment"

if [ "$(basename "${SHELL:-}")" = "zsh" ]; then
  ok "login shell is zsh"
else
  caution "login shell is ${SHELL:-unset}" "expected zsh"
fi

# A fresh login shell, not this one: .zshenv and .zprofile are what a real
# terminal actually sources, and they are where the environment is set.
login_env() { zsh -lc "printf '%s' \"\${$1:-}\"" 2>/dev/null; }

login_path="$(login_env PATH)"
case "$login_path" in
  *"/opt/homebrew/bin"*) ok "Homebrew on PATH in a login shell" ;;
  *) bad "Homebrew not on PATH in a login shell" ;;
esac
case "$login_path" in
  *"$MISE_DIR/shims"*) ok "mise shims on PATH in a login shell" ;;
  *) bad "mise shims not on PATH in a login shell" ;;
esac

# A zsh that is neither a login shell nor interactive, started with the PATH
# sshd gives a session. That is what `ssh cortex <command>` runs, and it reads
# .zshenv and nothing else. env -i, because this script's own PATH already has
# Homebrew and the shims and a child would inherit them.
bare_env() {
  env -i HOME="$HOME" USER="${USER:-$(id -un)}" SHELL=/bin/zsh \
    PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/zsh -c "$1" 2>/dev/null
}

# shellcheck disable=SC2016  # $PATH is for the inner zsh to expand, not this script.
bare_path="$(bare_env 'printf "%s" "$PATH"')"
case "$bare_path" in
  *"/opt/homebrew/bin"*) ok "Homebrew on PATH in a shell that is not a login shell" ;;
  *) bad "Homebrew not on PATH in a shell that is not a login shell" ".zshenv sets it; \`ssh <host> <command>\` reads nothing else" ;;
esac
case "$bare_path" in
  *"$MISE_DIR/shims"*) ok "mise shims on PATH in a shell that is not a login shell" ;;
  *) bad "mise shims not on PATH in a shell that is not a login shell" ;;
esac
bare_chezmoi="$(bare_env 'command -v chezmoi')"
case "$bare_chezmoi" in
  /opt/homebrew/bin/chezmoi) ok "chezmoi found in a shell that is not a login shell" ;;
  "") bad "chezmoi not found in a shell that is not a login shell" ;;
  *)  bad "chezmoi resolves to $bare_chezmoi in a shell that is not a login shell" "expected /opt/homebrew/bin/chezmoi" ;;
esac

# An interactive login shell, because that is what a terminal opens. It reads
# .zprofile, where the shims are first added, and then .zshrc, which every
# interactive shell reads, login or not. The check above cannot see what .zshrc
# does to PATH: zsh -lc is not interactive, so it never reads it. And the
# command -v loop under Runtimes runs in this script's own shell, which put the
# shims first itself.
#
# python3 is the probe because Homebrew links one, as a dependency of other
# formulae, so it is the name that goes wrong when .zshrc leaves Homebrew ahead.
# .zshrc runs `mise activate`, which puts each runtime's own directory on PATH,
# so the answer is under installs and not under shims. Run through `script` for the pty, as the startup check below is.
#
# From an empty environment, because a terminal starts its shell from next to
# nothing and this script may not have been. Started from a shell where mise is
# already active, the inner shell inherits a PATH that holds mise's runtime
# directories, `mise activate` then leaves the shims in front, and the check
# fails on a Mac that is set up right. HOME, the account and TERM are all a
# login shell needs handed to it; /etc/zprofile builds the first PATH.
# shellcheck disable=SC2016  # $(command -v python3) is for the inner zsh to run, not this script.
interactive_python3="$(env -i HOME="$HOME" USER="$(id -un)" LOGNAME="$(id -un)" TERM="${TERM:-xterm-256color}" SHELL=/bin/zsh \
  /usr/bin/script -q /dev/null /bin/zsh -lic 'printf "python3=%s\n" "$(command -v python3)"' </dev/null 2>&1 \
  | tr -d '\r' \
  | sed -n 's/.*python3=//p' \
  | tail -1)"
case "$interactive_python3" in
  "$MISE_DIR"/installs/*) ok "python3 resolves to mise's in an interactive login shell" ;;
  "") bad "python3 not on PATH in an interactive login shell" ;;
  *)  bad "python3 resolves to $interactive_python3 in an interactive login shell" "expected a path under $MISE_DIR/installs" ;;
esac

# bare_env starts zsh with an empty environment, so this tests the values that
# .zshenv sets and not inherited ones.
# shellcheck disable=SC2016  # The variables are for the inner zsh to expand, not this script.
command_pagers="$(bare_env 'printf "%s,%s" "${PAGER:-unset}" "${GIT_PAGER:-unset}"')"
if [ "$command_pagers" = "cat,cat" ]; then
  ok "a command gets no pager"
else
  bad "a command gets a pager: PAGER,GIT_PAGER is '$command_pagers'" "expected cat,cat, set in .zshenv"
fi

# shellcheck disable=SC2016  # The variables are for the inner zsh to expand, not this script.
terminal_pagers="$(env -i HOME="$HOME" USER="$(id -un)" LOGNAME="$(id -un)" TERM="${TERM:-xterm-256color}" SHELL=/bin/zsh \
  PAGER=cat GIT_PAGER=cat \
  /usr/bin/script -q /dev/null /bin/zsh -lic 'printf "pagers=%s,%s\n" "${PAGER:-unset}" "${GIT_PAGER:-unset}"' </dev/null 2>&1 \
  | tr -d '\r' \
  | sed -n 's/.*pagers=//p' \
  | tail -1)"
if [ "$terminal_pagers" = "unset,unset" ]; then
  ok "an interactive shell keeps its pager"
else
  bad "an interactive shell has no pager: PAGER,GIT_PAGER is '$terminal_pagers'" "expected unset,unset; .zshrc unsets an inherited cat"
fi

# An interactive shell must start cleanly: no output at all, and a zero exit.
# The guards added to .zshrc exist precisely so that a partly-provisioned
# machine stays usable. One line is not allowed through: a single "command not
# found" from .zshrc is exactly one line, and is exactly what this check is
# for. `script` hands back the shell's own exit status.
#
# Run through `script` to get a pty. Without one, zsh cannot enable job control
# and powerlevel10k's gitstatus fails to start, producing six lines of alarming
# output that say nothing about the machine. That is a defect in the test, not
# in the shell, and filtering the messages by name would only paper over it.
#
# The pty echoes the end of input as ^D and two backspaces, at the start of
# the first line. Those four characters are taken off and the rest of the line
# is kept: what the shell prints first follows them on the same line, so
# dropping every line that starts with ^D dropped the one line this check is
# for.
interactive_raw="$(script -q /dev/null zsh -ic 'exit' </dev/null 2>&1)"
interactive_exit=$?
interactive_text="$(printf '%s\n' "$interactive_raw" \
  | sed $'s/\x1b\\[[0-9;?]*[a-zA-Z]//g' \
  | tr -d '\r' \
  | sed $'s/^\\^D\x08*//' \
  | grep .)"
if [ "$interactive_exit" -ne 0 ]; then
  bad "interactive shell exits $interactive_exit" "$(head -3 <<<"$interactive_text" | tr '\n' ' ')"
elif [ -n "$interactive_text" ]; then
  bad "interactive shell prints $(grep -c . <<<"$interactive_text") line(s) at startup" \
      "$(head -3 <<<"$interactive_text" | tr '\n' ' ')"
else
  ok "interactive shell starts without errors"
fi

# --- Java ------------------------------------------------------------------

section "Java"

# Checked by running it, not by looking at variables. openjdk is keg-only, so a
# machine can have a perfectly good JDK on disk, a JAVA_HOME that points into a
# real directory, and still fail every `java` invocation -- which is exactly the
# state this machine was in. Presence proves nothing; execution does.
if brew list --versions openjdk >/dev/null 2>&1; then
  ok "openjdk installed ($(brew list --versions openjdk | awk '{print $2}'))"

  if /usr/libexec/java_home >/dev/null 2>&1; then
    ok "java_home resolves ($(/usr/libexec/java_home))"
  else
    bad "java_home cannot find a JDK" \
        "openjdk is keg-only; script 05 links it into /Library/Java/JavaVirtualMachines"
  fi

  if java -version >/dev/null 2>&1; then
    ok "java runs ($(java -version 2>&1 | head -1))"
  else
    bad "java does not run" "$(java -version 2>&1 | head -1)"
  fi

  java_home="$(login_env JAVA_HOME)"
  if [ -n "$java_home" ] && [ -x "$java_home/bin/java" ]; then
    ok "JAVA_HOME usable in a login shell ($java_home)"
  elif [ -n "$java_home" ]; then
    bad "JAVA_HOME set but has no bin/java" "$java_home"
  else
    bad "JAVA_HOME not set in a login shell"
  fi
else
  caution "openjdk not installed" "declared in .Brewfile"
fi

# --- Terminal --------------------------------------------------------------

section "Terminal"

# Rex. Script 10 installs the app, and checks it first because nothing else
# does: curl does not quarantine a download, so Gatekeeper never looks at the
# app on first launch. The same three things are checked here, of the copy
# that is installed. Each tool's answer is read whole and then searched, never
# piped into grep -q. codesign and spctl report on stderr.
rex_app="/Applications/Rex.app"
rex_team="AG92C3PT77"
rex_cli="$rex_app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
rex_link="$HOME/.local/bin/rex"

if [ -d "$rex_app" ]; then
  ok "Rex installed"

  rex_details="$(codesign --display --verbose=2 "$rex_app" 2>&1 || true)"
  if codesign --verify --deep --strict "$rex_app" 2>/dev/null \
      && grep -qx "TeamIdentifier=$rex_team" <<<"$rex_details"; then
    ok "Rex has a valid signature, by team $rex_team"
  else
    bad "Rex is not validly signed by team $rex_team" "codesign --verify --deep --strict $rex_app; codesign --display --verbose=2 $rex_app"
  fi

  if rex_assessment="$(spctl --assess --type execute -vv "$rex_app" 2>&1)" \
      && grep -qx "source=Notarized Developer ID" <<<"$rex_assessment"; then
    ok "Gatekeeper accepts Rex as notarized"
  else
    bad "Gatekeeper does not accept Rex as notarized" "spctl --assess --type execute -vv $rex_app"
  fi
else
  bad "Rex not installed" "script 10 installs it"
fi

# The rex command is a link into the app bundle, which chezmoi manages. A
# client on another Mac reaches this one by running rex over ssh, and Rex's
# ssh lookup finds it in ~/.local/bin.
if [ -L "$rex_link" ] && [ "$(readlink "$rex_link")" = "$rex_cli" ]; then
  if [ -x "$rex_link" ]; then
    ok "~/.local/bin/rex links to the rex inside Rex.app"
  else
    bad "~/.local/bin/rex links into Rex.app, and nothing runnable is there" "$rex_cli"
  fi
else
  bad "~/.local/bin/rex is not the link into Rex.app" "chezmoi manages it: chezmoi apply"
fi

# What `ssh <host> rex ...` runs: see bare_env, above.
bare_rex="$(bare_env 'command -v rex')"
if [ "$bare_rex" = "$rex_link" ]; then
  ok "rex found on PATH in a shell that is not a login shell"
else
  bad "rex on PATH in a shell that is not a login shell is not ~/.local/bin/rex" "found: ${bare_rex:-nothing}"
fi

# `rex version` starts no server.
rex_version="$("$rex_link" version 2>/dev/null | head -1 || true)"
if [[ "$rex_version" =~ ^rex\ [0-9] ]]; then
  ok "rex runs ($rex_version)"
else
  bad "rex does not run" "'$rex_link version' printed: ${rex_version:-nothing}"
fi

# The seven settings script 10 keeps: it writes them when it installs Rex,
# and on every later apply writes again any that has changed. `defaults read`
# prints a boolean as 1 or 0, and fails for a key that is not set, which
# reads here as the app's default.
rex_updates="$(defaults read com.superlogical.rex RexAppUpdateAutomation 2>/dev/null || true)"
if [ "$rex_updates" = "install" ]; then
  ok "Rex installs its updates unasked"
else
  bad "Rex's update setting is not 'install'" "found: ${rex_updates:-not set}. Script 10 sets it: chezmoi apply, then reopen Rex."
fi

# The channel those updates come from. Script 10 does not write this key: not
# set is the app's default, Stable. Preview and Snapshot are builds for
# testers, which the setting above would install unasked.
rex_channel="$(defaults read com.superlogical.rex RexAppUpdateChannel 2>/dev/null || true)"
if [ -z "$rex_channel" ] || [ "$rex_channel" = "stable" ]; then
  ok "Rex updates from the stable channel"
else
  bad "Rex does not update from the stable channel" "found: $rex_channel. Set it in the app: Settings > General > App Version > Update Channel."
fi

# The app rewrites its hook in ~/.claude/settings.json and its skill to match
# this setting. The repo has the form it writes when the setting is on.
# On is also the app's default, but a key that is not set fails here: script
# 10 writes it, so a missing key means the script's write did not happen.
rex_naming="$(defaults read com.superlogical.rex rex.agents.names-sessions 2>/dev/null || true)"
if [ "$rex_naming" = "1" ]; then
  ok "Rex's \"Let agents name sessions\" is on, as the hook and the skill in the repo have it"
else
  bad "Rex's \"Let agents name sessions\" is not on" "found: ${rex_naming:-not set}. If it is off, the app will rewrite ~/.claude/settings.json and the rex skill. Script 10 sets it: chezmoi apply, then reopen Rex."
fi

# The other five are preferences: the layout, the icon and the font. Nothing
# in the repo depends on the first four. The font has to be a Nerd Font for
# the prompt's symbols to draw.
while IFS='|' read -r rex_key rex_want; do
  rex_found="$(defaults read com.superlogical.rex "$rex_key" 2>/dev/null || true)"
  if [ "$rex_found" = "$rex_want" ]; then
    ok "Rex's $rex_key is $rex_want"
  else
    bad "Rex's $rex_key is not $rex_want" "found: ${rex_found:-not set}. Script 10 sets it: chezmoi apply, then reopen Rex."
  fi
done <<'REX_SETTINGS'
Workspace.tabStyle|vertical
Workspace.sidebarPosition|left
Workspace.appIcon|vibe
Workspace.appIconVisibility|menuBarOnly
Workspace.terminalFontName|MesloLGS NF
REX_SETTINGS

# ~/.config/rex/init.lua, which chezmoi manages. `rex config check` loads the
# file without a server and exits 1 when the file has an error.
if "$rex_link" config check >/dev/null 2>&1; then
  ok "Rex finds no error in init.lua"
else
  bad "Rex finds an error in init.lua" "rex config check"
fi

# --- Identity --------------------------------------------------------------

section "Identity"

name="$(scutil --get ComputerName 2>/dev/null || echo '')"
for key in ComputerName HostName LocalHostName; do
  val="$(scutil --get "$key" 2>/dev/null || echo '')"
  if [ -n "$val" ]; then
    ok "$key = $val"
  else
    bad "$key is not set"
  fi
done
[ -n "$name" ] || bad "ComputerName is empty"

# --- Remote access over SSH ------------------------------------------------

section "Remote access over SSH"

# Set again here, and not only under chezmoi above, so that this section does
# not depend on that one having run.
SRC="$(chezmoi source-path 2>/dev/null || echo "$HOME/.local/share/chezmoi")"
sshd_dropin=/etc/ssh/sshd_config.d/00-mac-dev-config.conf

if [ -f "$sshd_dropin" ] && cmp -s "$sshd_dropin" "$SRC/sshd-mac.conf"; then
  ok "$sshd_dropin matches sshd-mac.conf"
else
  bad "$sshd_dropin is missing or differs from sshd-mac.conf" "script 07 installs it"
fi

# Power Protect's own sudoers file, where it is installed. Its package writes
# the file with mode 644, which sudo reads but `visudo -c` fails on, and
# script 06 sets it to 440. Only its mode is checked: whether Power Protect is
# installed at all is script 06's business.
power_protect_rule=/etc/sudoers.d/amphetamine_PowerProtect
if [ -f "$power_protect_rule" ]; then
  if [ "$(/usr/bin/stat -f '%u %Lp' "$power_protect_rule" 2>/dev/null)" = "0 440" ]; then
    ok "$power_protect_rule is root's, with mode 440"
  else
    bad "$power_protect_rule is not root's with mode 440" "$(/usr/bin/stat -f 'owner %Su, mode %Lp' "$power_protect_rule" 2>/dev/null): script 06 sets it"
  fi
fi

# The rule that lets the root reads here run without a password. It is read
# back through the rule itself: the installed file is closed to the account,
# and the rule's last line allows this one read. --no-cache, so that a
# password typed earlier does not stand in for the rule.
sudo_rule=/etc/sudoers.d/verify-reads
if [ ! -r "$SRC/sudoers-verify-reads" ]; then
  bad "sudoers-verify-reads not found" "$SRC/sudoers-verify-reads"
else
  rule_status=0
  rule_installed="$(root_read --no-cache /bin/cat "$sudo_rule")" || rule_status=$?
  rule_expected="$(sed "s/@ACCOUNT@/$(id -un)/g" "$SRC/sudoers-verify-reads")"
  if [ "$rule_status" -eq "$ROOT_READ_ASKED" ]; then
    caution "$sudo_rule not read" "sudo asked for a password, so the rule is missing or is not the repo's: script 11 installs it"
  elif [ "$rule_status" -ne 0 ]; then
    bad "$sudo_rule is missing" "script 11 installs it"
  elif [ "$rule_installed" != "$rule_expected" ]; then
    bad "$sudo_rule differs from sudoers-verify-reads" "script 11 installs it"
  elif [ "$(/usr/bin/stat -f '%u %Lp' "$sudo_rule" 2>/dev/null)" != "0 440" ]; then
    bad "$sudo_rule is not root's with mode 440" "$(/usr/bin/stat -f 'owner %Su, mode %Lp' "$sudo_rule" 2>/dev/null): script 11 installs it"
  else
    ok "$sudo_rule matches sudoers-verify-reads, and is root's"
  fi
fi

# Script 11 stages the rule as verify-reads.new and moves an earlier copy
# aside as verify-reads.old, and leaves neither. One still there means an
# install was killed outright, and the next one will put a .old back over
# whatever is installed. sudo reads neither file: a name with a dot is skipped.
rule_left=""
for f in "$sudo_rule.old" "$sudo_rule.new"; do
  if [ -e "$f" ]; then
    rule_left="$rule_left $f"
  fi
done
if [ -z "$rule_left" ]; then
  ok "nothing left beside $sudo_rule by an install that was killed"
else
  bad "left by an install of the rule that was killed:$rule_left" "\"The sudo rule for verify.sh\" in the README says what to do"
fi

# sudo's configuration as a whole. Script 11 installs the rule even where
# another file already draws a complaint, because that is not the rule's
# fault. Here is where such a complaint is reported: `visudo -c` has to accept
# everything sudo reads. --with-stderr, because its complaints go there.
visudo_status=0
visudo_said="$(root_read --no-cache --with-stderr /usr/sbin/visudo -c)" || visudo_status=$?
if [ "$visudo_status" -eq "$ROOT_READ_ASKED" ]; then
  caution "sudo's configuration not checked" "sudo asked for a password, so the rule is missing or is an earlier one: script 11 installs it"
elif [ "$visudo_status" -eq 0 ]; then
  ok "visudo -c accepts sudo's whole configuration"
else
  bad "visudo -c objects to sudo's configuration" "$(grep -v ': parsed OK$' <<<"$visudo_said" | head -3 | tr '\n' ' ')"
fi

# What sshd will do, not what the file says: another drop-in could set a
# keyword first. sshd -T reads the host keys, so it needs root. Lowercased
# before comparing, because which case sshd prints its keywords in depends on
# the version.
sshd_status=0
sshd_settings="$(root_read /usr/sbin/sshd -T -C "user=$(id -un),host=client,addr=192.168.0.2")" || sshd_status=$?
if [ "$sshd_status" -ne "$ROOT_READ_ASKED" ]; then
  effective="$(tr '[:upper:]' '[:lower:]' <<<"$sshd_settings")"
  wrong=""
  for want in \
    'authenticationmethods publickey' \
    'pubkeyauthentication yes' \
    'passwordauthentication no' \
    'kbdinteractiveauthentication no' \
    'permitrootlogin no' \
    'disableforwarding yes' \
    'authorizedkeysfile .ssh/authorized_keys' \
    'allowusers james@192.168.0.0/16' \
    'allowusers james@100.64.0.0/10' \
    'allowusers certuser@192.168.64.0/24'; do
    grep -qxF "$want" <<<"$effective" || wrong="$wrong [$want]"
  done
  allow_n="$(printf '%s\n' "$effective" | grep -c '^allowusers ' || true)"
  [ "$allow_n" -eq 3 ] || wrong="$wrong [three allowusers entries, not $allow_n]"
  if [ -z "$effective" ]; then
    bad "sshd -T printed nothing" "the configuration may not parse: sudo sshd -t"
  elif [ -z "$wrong" ]; then
    ok "sshd accepts public keys only, from the LAN and the tailnet, with root login and forwarding off"
  else
    bad "sshd's effective settings are missing:$wrong"
  fi
else
  caution "sshd's effective settings not read" "sudo asked for a password: script 11 installs the rule that lets this run without one, or run 'sudo -v' first"
fi

# launchd has the service only while Remote Login is on.
if launchctl print system/com.openssh.sshd >/dev/null 2>&1; then
  ok "Remote Login is on"
else
  bad "Remote Login is off" "script 07 turns it on"
fi

# Every key line carries `restrict`, and there is at least one. A line without
# it would be a key that can forward ports; no line at all means the machine's
# name has no key in private_authorized_keys.tmpl and nobody can log in.
keys_file="$HOME/.ssh/authorized_keys"
if [ -f "$keys_file" ]; then
  key_lines="$(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$keys_file" || true)"
  key_n="$(printf '%s' "$key_lines" | grep -c . || true)"
  loose_n="$(printf '%s' "$key_lines" | grep -c -v -E '^restrict(,pty)? (ssh-|ecdsa-|sk-)' || true)"
  if [ "$key_n" -eq 0 ]; then
    bad "no key in ~/.ssh/authorized_keys" "private_authorized_keys.tmpl has no key for this machine's name"
  elif [ "$loose_n" -gt 0 ]; then
    bad "$loose_n line(s) in ~/.ssh/authorized_keys without restrict or restrict,pty"
  else
    ok "$key_n key(s) in ~/.ssh/authorized_keys, each with restrict"
  fi
else
  bad "~/.ssh/authorized_keys missing" "chezmoi writes it from private_authorized_keys.tmpl"
fi

# --- Tailscale -------------------------------------------------------------

section "Tailscale"

ts_plist=/Library/LaunchDaemons/com.tailscale.tailscaled.plist
ts_daemon=/usr/local/bin/tailscaled
ts_formula=/opt/homebrew/opt/tailscale/bin

for want in 'brew "tailscale"' 'cask "tailscale-app"'; do
  if [ -f "$BREWFILE" ] && grep -qxF "$want" "$BREWFILE"; then
    ok "~/.Brewfile declares $want"
  else
    bad "~/.Brewfile does not declare $want" "a 'brew bundle dump' drops the entry this Mac does not run; put it back"
  fi
done

if [ "$TAILSCALE_VARIANT" = app ]; then
  # The app itself is a Brewfile entry, and the check above covers it.
  if [ -e "$ts_plist" ] || launchctl print system/com.tailscale.tailscaled >/dev/null 2>&1 \
     || launchctl print system/sh.brew.tailscale >/dev/null 2>&1; then
    bad "the Tailscale daemon is installed on a Mac that runs the app" "sudo tailscaled uninstall-system-daemon"
  else
    ok "this Mac runs the Tailscale app, and no daemon is installed"
  fi

  # The formula is left out of `brew bundle check` here, so nothing else would
  # notice it. opt/<name> is the link Homebrew keeps for an installed formula.
  if [ -e "$ts_formula" ]; then
    bad "the tailscale formula is installed on a Mac that runs the app" "brew uninstall --formula tailscale"
  else
    ok "the tailscale formula is not installed"
  fi
else
  if [ -d /Applications/Tailscale.app ]; then
    bad "Tailscale.app is installed on a Mac that runs the daemon" "brew uninstall --cask tailscale-app, then restart"
  else
    ok "this Mac runs the Tailscale daemon, and the app is not installed"
  fi

  # launchd keeps a job after its process has exited, so having the job is
  # not enough: it has to be running.
  ts_job="$(launchctl print system/com.tailscale.tailscaled 2>/dev/null || true)"
  if [ -z "$ts_job" ]; then
    bad "launchd does not have com.tailscale.tailscaled" "script 09 installs it"
  elif grep -q '^[[:space:]]*state = running' <<<"$ts_job"; then
    ok "launchd has com.tailscale.tailscaled, and it is running"
  else
    bad "launchd has com.tailscale.tailscaled, and it is not running" "launchctl print system/com.tailscale.tailscaled"
  fi

  # RunAtLoad starts the daemon at boot and not again. KeepAlive is what has
  # launchd start it after it exits, and script 09 adds it to the plist. This
  # reads what launchd loaded, not the plist: a key in the file does nothing
  # until the job is loaded again, and the file is not readable without sudo.
  # No job at all is reported once, above.
  if [ -n "$ts_job" ]; then
    if grep -Eq '^[[:space:]]*properties = (.*\| )?keepalive( \||$)' <<<"$ts_job"; then
      ok "launchd starts com.tailscale.tailscaled again when it exits"
    else
      bad "launchd does not start com.tailscale.tailscaled again when it exits" "script 09 adds KeepAlive on the next apply"
    fi
  fi

  if launchctl print system/sh.brew.tailscale >/dev/null 2>&1; then
    bad "the daemon is running under brew services" "script 09 says how to move it"
  fi

  ts_have="$("$ts_daemon" --version 2>/dev/null | head -1)"
  ts_want="$("$ts_formula/tailscaled" --version 2>/dev/null | head -1)"
  if [ -n "$ts_want" ] && [ "$ts_have" = "$ts_want" ]; then
    ok "$ts_daemon is version $ts_want, the formula's"
  else
    bad "$ts_daemon is version '${ts_have:-missing}', and the formula is '${ts_want:-missing}'" "script 09 copies it on the next apply"
  fi

  # Signing in needs a person and a browser, so no rebuild does it. A VM is
  # never signed in, and NeedsLogin is the one state excluded there. No answer,
  # or any other state, is a daemon that is not working, and fails everywhere.
  ts_state="$("$ts_formula/tailscale" status --json 2>/dev/null \
               | sed -n 's/^[[:space:]]*"BackendState":[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)"
  case "$ts_state" in
    Running)
      ok "Tailscale is signed in and running"
      ;;
    NeedsLogin)
      if [ "$SKIP_MAS" = "1" ]; then
        excluded "Tailscale is not signed in" \
                 "signing in needs a person and a browser -- verify on real hardware"
      else
        bad "Tailscale is not signed in" "sudo tailscale up"
      fi
      ;;
    "")
      bad "the Tailscale daemon does not answer 'tailscale status'" "launchctl print system/com.tailscale.tailscaled"
      ;;
    *)
      bad "Tailscale is in state '$ts_state', not Running" "sudo tailscale up"
      ;;
  esac
fi

# --- Summary ---------------------------------------------------------------

printf '\n\033[1m%s\033[0m\n' "Summary"
printf '  %s passed, %s failed, %s warnings, %s excluded\n' \
  "$(green "$PASS")" \
  "$([ "$FAIL" -gt 0 ] && red "$FAIL" || echo 0)" \
  "$([ "$WARNED" -gt 0 ] && amber "$WARNED" || echo 0)" \
  "$(dim "$EXCLUDED")"

if [ "$FAIL" -gt 0 ]; then
  printf '%s\n' "$(red 'Verification failed.')"
else
  printf '%s\n' "$(green 'All checks passed.')"
fi

# The line below is the last thing this script prints, and certify.sh requires
# it to be the last line of the log, with a failed count of 0. A verification
# that dies partway through must never be mistaken for one that passed --
# exactly the "reported success, did nothing" failure that this whole exercise
# exists to catch.
printf 'VERIFY-COMPLETE %s passed %s failed %s warnings %s excluded\n' \
  "$PASS" "$FAIL" "$WARNED" "$EXCLUDED"

[ "$FAIL" -eq 0 ] || exit 1
exit 0
