# mac-dev-config

Configuration for two Macs, Neuromancer and cortex, used for Ruby, Go
and JRuby development. Managed with [chezmoi](https://chezmoi.io).

Companion to [jcouball/windows-dev-config](https://github.com/jcouball/windows-dev-config)
(Windows 11) and [jcouball/ubuntu-dev-config](https://github.com/jcouball/ubuntu-dev-config)
(Ubuntu). This repo is scoped to one operating system deliberately, so no file
is templated by operating system. The cost is that `.gitconfig`,
`topgrade.toml` and `~/.claude/CLAUDE.md` exist in more than one repo and will
drift. The benefit is that nothing here needs a conditional.

The three are worked on together in
[jcouball/dev-config](https://github.com/jcouball/dev-config), the workspace
they are cloned into. Issues that span more than one of them are filed there.

| | |
| --- | --- |
| Hosts | Neuromancer: Apple M2 Max, macOS Golden Gate 27.2.1 |
| | cortex: Apple M4, macOS Golden Gate 27.2.1 |
| Shell | zsh + powerlevel10k |
| Terminal | Rex (installed by script 10, as [Rex](#rex) says) |
| Package manager | Homebrew: formulae, casks, VS Code extensions and App Store apps |
| Runtimes | mise, 5 runtimes |
| Rebuild | certified on a clean VM, except the App Store layer; each run is a `certified/` tag |

---

## Contents

- **Do something**
  - [Rebuild from nothing](#rebuild-from-nothing): the emergency procedure
  - [Playbooks](#playbooks): everyday tasks, grouped by the layer that owns them
    - [Layer 2 — applications and core tools](#layer-2--applications-and-core-tools)
      - [Install an application](#install-an-application)
      - [Uninstall an application](#uninstall-an-application)
      - [Install an App Store app](#install-an-app-store-app)
      - [Hold a version back](#hold-a-version-back)
    - [Layer 3 — language runtimes](#layer-3--language-runtimes)
      - [Upgrade a language version](#upgrade-a-language-version)
      - [Add a new runtime](#add-a-new-runtime)
      - [Pin a runtime for one project](#pin-a-runtime-for-one-project)
      - [Retire a runtime](#retire-a-runtime)
    - [Layer 4 and the editor](#layer-4-and-the-editor)
      - [Install a global CLI tool](#install-a-global-cli-tool)
      - [Install a VS Code extension](#install-a-vs-code-extension)
      - [An extension appeared that you did not declare](#an-extension-appeared-that-you-did-not-declare)
    - [chezmoi](#chezmoi)
      - [Change a managed config](#change-a-managed-config)
      - [Start managing a new file](#start-managing-a-new-file)
      - [Stop managing a file](#stop-managing-a-file)
      - [Update everything](#update-everything)
      - [Find out what drifted](#find-out-what-drifted)
      - [Pull changes made elsewhere](#pull-changes-made-elsewhere)
    - [Upgrading macOS](#upgrading-macos)
      - [Minor update (26.6.1 → 26.7)](#minor-update-2661--267)
      - [Major upgrade (26 → 27)](#major-upgrade-26--27)
    - [Main and stable](#main-and-stable)
      - [The hooks](#the-hooks)
    - [Re-certify the rebuild](#re-certify-the-rebuild)
      - [Record a run and move stable](#record-a-run-and-move-stable)
      - [The certified run](#the-certified-run)
    - [The base image](#the-base-image)
      - [Why not copy and paste](#why-not-copy-and-paste)
- **Understand it**
  - [System tools vs project runtimes](#system-tools-vs-project-runtimes)
  - [The stack](#the-stack): the layers, and who owns what
  - [Repository layout](#repository-layout): every file, and two path traps
  - [Which shell](#which-shell)
  - [Remote access over SSH](#remote-access-over-ssh): key-only logins from the
    LAN and the tailnet
    - [After a restart](#after-a-restart)
    - [The sudo rule for verify.sh](#the-sudo-rule-for-verifysh)
    - [Tailscale](#tailscale)
    - [Rex](#rex)
    - [Full Disk Access in a Rex terminal](#full-disk-access-in-a-rex-terminal)
    - [Set up a client](#set-up-a-client)
    - [Add a Mac](#add-a-mac)
    - [Replace a key](#replace-a-key)
    - [Revoke a key](#revoke-a-key)
    - [Change the primary development machine](#change-the-primary-development-machine)
    - [Change sshd's settings](#change-sshds-settings)
    - [Turn Remote Login off](#turn-remote-login-off)
  - [Recreating this repo from scratch](#recreating-this-repo-from-scratch): not the machine
  - [How often to run what](#how-often-to-run-what)
- **Why it is the way it is**
  - [Ownership decisions](#ownership-decisions)
  - [Static check](#static-check): what a pull request has to pass, and what
    that does not show
  - [Certification](#certification): what a clean machine found
  - [Secrets](#secrets)
  - [Deliberately not managed](#deliberately-not-managed)
  - [Small gotchas](#small-gotchas)

---

## Rebuild from nothing

**The emergency procedure.** On a freshly installed Mac, with nothing else
installed and no prerequisites beyond macOS itself:

```bash
# 1. Homebrew. Its installer pulls in the Command Line Tools on the way.
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

# 2. chezmoi.
eval "$(/opt/homebrew/bin/brew shellenv)"
brew install chezmoi

# 3. Everything else.
chezmoi init --apply --branch stable jcouball/mac-dev-config
```

`stable` is the branch that holds the last certified commit;
[Main and stable](#main-and-stable) says how it moves.

Step 3 asks one question, what this machine is called, and then does the rest:
the Brewfile, the runtimes, every config file, the JDK link, and Remote Login
restricted to keys.

If step 3 stops because a download failed, run `chezmoi apply`. Every script is
written to be run again, and a download fails for reasons that have nothing to
do with this repo.

**Sign in to iCloud and the App Store first**, if you want the App Store apps.
They are separate sign-ins and only the second satisfies `mas`. Skipping it
costs nothing else. The run completes, and the 14 App Store entries can be
picked up later with `brew-bundle-this-mac --file="$HOME/.Brewfile"`.

Afterwards, do by hand the parts a script cannot do:

1. **Sign in to 1Password.** The SSH keys in step 3 come from it. See
   [Secrets](#secrets).
2. **Sign in to Telegram** by scanning its QR code from the phone app.
3. **Copy in the SSH keys this Mac logs in with.** The rebuilt Mac accepts
   logins at once, because its public key is in this repo. To log in to the
   other machines it needs their private keys from 1Password. See
   [Set up a client](#set-up-a-client).
4. **Sign in to Tailscale.** The rebuild installs it, and the Mac is not on
   the tailnet until someone signs in. See [Tailscale](#tailscale).
5. **Sign in to VS Code with GitHub and turn on Settings Sync.** It brings
   back the settings, which this repo does not manage. The rebuild has already
   installed the extensions from `.Brewfile`.
6. **Grant the terminal that runs `topgrade` App Management or Full Disk
   Access.** A rebuild restores neither. Both are grants made by hand in
   System Settings. The steps for Rex are in
   [Full Disk Access in a Rex terminal](#full-disk-access-in-a-rex-terminal).

### Why three commands and not one

There was a `provision.sh` here, fetched with `curl | sh`. It is gone, and the
reason is worth keeping.

A hosted bootstrap script has to be delivered by `raw.githubusercontent.com`,
which caches for about five minutes. Fix the script, push, rebuild, and the
machine fetches the previous version, so it fails for the reason you just
eliminated, with a log byte-identical to the last run. That cost a full
certification cycle.

`chezmoi init` clones over git, which has no cache. What the machine gets is
always what was last pushed. The bootstrap also stops depending on a script this
repo hosts. The only `curl` left points at Homebrew's own installer, which is
Homebrew's to keep working, not yours.

It also matches [windows-dev-config](https://github.com/jcouball/windows-dev-config),
whose bootstrap has the same shape: install chezmoi, then `chezmoi init --apply`.
So the two repos are rebuilt the same way on both platforms.

The cost is one command becoming three. In an emergency that is arguably the
better trade, because three short commands you can retype from memory beat one
long URL that has to be transcribed exactly.

This path is certified. It was run end to end on a clean macOS VM, as a user
who is not `james`, from nothing but a fresh macOS install. See
[Certification](#certification) for what that took and what it cannot cover.

---

## Playbooks

The rule underlying all of them: **the repo must never lag the machine.**
Whenever you install, remove or re-pin something, the corresponding file goes
back into the repo in the same sitting.

### Layer 2 — applications and core tools

#### Install an application

```bash
brew install <formula>            # or: brew install --cask <cask>
brew bundle dump --global --force
chezmoi re-add ~/.Brewfile
# then commit it on a branch and open a pull request: see "Main and stable"
```

`brew bundle dump` rewrites `~/.Brewfile` from what is installed, so the
snapshot and the machine cannot disagree. The descriptive comment above each
entry, which is most of what makes that file readable, is included by default
now. `--describe` still works but is deprecated.

**A dump drops one Tailscale entry.** The Brewfile declares `brew "tailscale"`
and `cask "tailscale-app"`, and each Mac installs one of them, as
[Tailscale](#tailscale) says. A dump writes what is installed, so it leaves
the other out. Put the line back before `chezmoi re-add`. Script 99 fails the next
apply while either line is missing, and names it.

**A dump drops `trusted: true` from the arbitre cask.** Its tap is named
with a URL (`tap "jdx/arbitre", "https://github.com/jdx/arbitre"`),
because the tap's repository is not named `homebrew-arbitre`. Homebrew
records the trust under that URL
(`https://github.com/jdx/arbitre/arbitre` in `trust.json`), and a dump
does not match it to the cask, so it writes
`cask "jdx/arbitre/arbitre"` alone. Put `, trusted: true` back before
`chezmoi re-add`. arbitre is a fork of actionlint. Before version 3 it was
called jactionlint.

#### Uninstall an application

```bash
brew uninstall <formula>          # or: brew uninstall --cask <cask>
brew bundle dump --global --force
chezmoi re-add ~/.Brewfile
# then commit it on a branch and open a pull request: see "Main and stable"
```

A normal apply removes nothing. Deleting a line from the Brewfile never
uninstalls anything; it only stops a rebuild reinstalling it. To remove what is
no longer declared, run `brew bundle cleanup --global`, and read the list
before confirming.

#### Install an App Store app

```bash
mas install <id>
brew bundle dump --global --force
chezmoi re-add ~/.Brewfile
```

Find the id with `mas search <name>`. These are the entries a VM rebuild cannot
verify. See [Certification](#certification).

#### Hold a version back

```bash
brew pin <formula>
brew list --pinned
brew unpin <formula>
```

Casks cannot be pinned. For those, exclude them from topgrade instead.

### Layer 3 — language runtimes

These playbooks are this repo's steps around mise: which file changes, and how
the change gets back to the repo. The mise commands themselves, with what each
option is for, are in the [mise cheat sheet](https://github.com/jcouball/dev-config/blob/main/mise.md),
which every machine shares.

#### Upgrade a language version

To move every runtime to its newest release:

```bash
mise upgrade --bump --dry-run    # prints what would change
mise upgrade --bump
chezmoi re-add ~/.config/mise/config.toml
# then commit it on a branch and open a pull request: see "Main and stable"
```

`--bump` is required. Every runtime is pinned to an exact version, and without
the flag `mise upgrade` leaves an exact pin alone, so it does nothing here. The
cheat sheet's
[Upgrade the pinned runtimes](https://github.com/jcouball/dev-config/blob/main/mise.md#upgrade-the-pinned-runtimes)
has the other options.

To move one runtime, or to choose the version:

```bash
mise use -g ruby@4.1.0
chezmoi re-add ~/.config/mise/config.toml
```

Both commands install the version and rewrite `~/.config/mise/config.toml`, so
that file must go back to the repo. It is the declaration a rebuild replays.
Editing the version in `dot_config/mise/config.toml` and running `chezmoi apply`
does the same from the source side.

#### Add a new runtime

```bash
mise use -g deno@2.6.1
chezmoi re-add ~/.config/mise/config.toml
```

Give an exact version. `mise upgrade`, and so topgrade, moves a tool that is set
to `latest`.

#### Pin a runtime for one project

```bash
cd ~/src/my-project
mise use ruby@4.0.6
```

No `-g`. The file it writes belongs to the project's repo, never to this one.
mise reads a project's `.tool-versions` as well as its `mise.toml`, so a project
that already has one needs only `mise install`.

#### Retire a runtime

```bash
mise uninstall ruby@4.0.6        # one version
mise unuse -g deno               # the tool altogether
chezmoi re-add ~/.config/mise/config.toml
```

### Layer 4 and the editor

#### Install a global CLI tool

```bash
npm i -g prettier
gem install rubocop
```

These live inside the runtime mise installed, so re-pinning that runtime loses
them. A tool you want on the whole machine belongs in `.Brewfile` instead, as
Copilot's `copilot-cli` cask does.

A Python tool goes in with `uv`, not with `pip`:

```bash
uv tool install poetry
```

Don't `pip install` a tool into a Python that mise installed. Every command the
tool and its dependencies bring then comes ahead of `/usr/bin` on the `PATH`.
That is how Poetry's dependency `xattr` came to shadow `/usr/bin/xattr` on
cortex, when asdf managed Python, and broke a script here that called `xattr`
by its bare name. `uv tool install` gives the tool an environment of its own
and puts only the tool's own commands in `~/.local/bin`.

#### Install a VS Code extension

```bash
code --install-extension <publisher.name>
brew bundle dump --global --force
chezmoi re-add ~/.Brewfile
```

Homebrew's Brewfile records VS Code extensions as `vscode` lines, so they are
part of the same snapshot as everything else and a rebuild installs them.
Settings Sync is on as well and carries extensions, so one installed on another
machine appears here before the Brewfile has its line. Add the line anyway:
`verify.sh` warns about an installed extension the Brewfile does not list.

To remove an extension, uninstall it and delete its line in the same sitting.
If the line stays, the next `brew bundle` installs the extension again and
Settings Sync carries it back to the other machines.

#### An extension appeared that you did not declare

`verify.sh` warns when something is installed that `.Brewfile` does not list.
Usually it means an extension pack gained a member upstream, an extension
pulled in a dependency, or Settings Sync brought one that was installed on
another machine. Decide which you want, then make the repo agree:

```bash
# adopt it
brew bundle dump --global --force
chezmoi re-add ~/.Brewfile
# then commit it on a branch and open a pull request: see "Main and stable"

# or refuse it
code --uninstall-extension <publisher.name>
```

This is not a new chore. It is the same "the repo must never lag the machine"
rule as everywhere else. The check exists only so you find out on your schedule
and not during a rebuild. It runs as part of `verify.sh`, which the cadence
table already puts at monthly.

**Keeping extension packs is fine.** `vscjava.vscode-java-pack` declares six
members and all six are wanted. Dropping it would mean uninstalling it, which
takes its members with it, and reinstalling each by hand to arrive at the same
six extensions without upstream curation. Packs are not what causes the install
races either. The certified run collided on `shellcheck`, a plain formula. The
only hazard is a pack gaining a member unannounced, and that is what this check
catches.

### chezmoi

#### Change a managed config

```bash
chezmoi re-add ~/.zshrc
# or, from the source side:
chezmoi edit ~/.zshrc --apply
```

#### Start managing a new file

```bash
chezmoi add ~/.some-config
# then commit it on a branch and open a pull request: see "Main and stable"
```

#### Stop managing a file

```bash
chezmoi forget ~/.some-file
```

`forget` drops it from the repo and leaves your copy alone. `destroy` deletes
both, so be sure.

#### Update everything

```bash
topgrade --dry-run
topgrade
```

Run it in a terminal that has App Management or Full Disk Access, or the
upgrade of a cask whose app `root` owns fails. Neither comes with a terminal.
Each is a grant made by hand under System Settings > Privacy & Security, and
a rebuilt Mac has none. A Rex terminal has Full Disk Access once the grants in
[Full Disk Access in a Rex terminal](#full-disk-access-in-a-rex-terminal)
are made.

#### Find out what drifted

```bash
chezmoi status
chezmoi diff
./certification/verify.sh    # the stronger version: checks outcomes, not files
```

#### Pull changes made elsewhere

```bash
chezmoi update --dry-run
chezmoi update
```

### Upgrading macOS

#### Minor update (26.6.1 → 26.7)

This is already covered. topgrade's `only` list includes `system`, so the
weekly sweep takes it. Afterwards, if new terminals start complaining about
`xcrun`, the Command Line Tools came unregistered:

```bash
sudo xcode-select --reset
xcrun --show-sdk-path        # should print a path
```

This needs no re-certification, because the bootstrap path did not change.

#### Major upgrade (26 → 27)

In order:

```bash
brew update && brew upgrade && brew doctor
sudo xcode-select --install            # usually needed again
mise install --force ruby python
./certification/verify.sh
```

1. **Homebrew publishes bottles per major OS.** Until they land, formulae build
   from source, slowly. Casks carrying system extensions often need a reinstall
   rather than an upgrade.
2. **The Command Line Tools usually need reinstalling**, which breaks `xcrun`,
   and therefore `SDKROOT`, and therefore every new shell until fixed.
3. **Reinstall Ruby and Python.** mise downloads both already built, but a gem or
   a Python package with a C extension was compiled on this Mac against the old
   SDK. Reinstalling the runtime clears those out, so install them again after.
4. **Rosetta does not survive.** The upgrade from 26 to 27 removed it. Nothing
   this repo installs needs it, so the repo no longer installs it either.
   Install it by hand only if you add an Intel-only app, and plan to replace
   that app, because macOS 28 keeps only a limited Rosetta meant for older
   games.
5. Update the macOS version in the host table at the top of this file.
6. **Re-certify, and rebuild the base VM.**

That last point is the one that is easy to skip. A guest cannot be newer than
its host, so the existing base image still boots but no longer represents the OS
you would reinstall onto. **A major host upgrade is a change to the bootstrap
path even though no file in this repo changed.** It changes Setup Assistant,
the available bottles, and the SDK the runtimes compile against. It triggers
re-certification as editing a provisioning script would.

### Main and stable

A change merges to `main`. Between `main` and a machine that is not being
worked on is a certification.

| Branch | Holds | Moved by |
| --- | --- | --- |
| `main` | every merged change, certified or not | a pull request |
| `stable` | the last commit that was certified | `certification/record.sh`, and nothing else |

`main` is often ahead of `stable`, and that is the normal state, not a fault,
because several changes can merge and be certified together.

```bash
git fetch origin
git log --oneline origin/stable..origin/main    # merged, not yet certified
```

Which branch a Mac's chezmoi source follows depends on what the Mac is being
used for, not on which Mac it is:

| Role | Source follows | Gets | For |
| --- | --- | --- | --- |
| Following | `stable` | certified commits only | a Mac nobody is changing the configuration on, and a rebuild |
| Developing | `main`, or a branch of a change in progress | whatever has merged, and its own edits | the Mac the configuration is being changed on |

```bash
# start developing on this Mac
chezmoi git -- fetch origin && chezmoi git -- switch main && chezmoi update

# go back to following
chezmoi git -- fetch origin && chezmoi git -- switch stable && chezmoi update
```

The fetch comes first because the source may never have seen the branch. A
source cloned before `stable` existed has no `stable` to switch to until it
has fetched.

Either Mac can take either role. A Mac that is being developed on runs
uncertified configuration whatever its source follows, because an edit exists
there before any commit does. So `stable` is not for that Mac. It is for the other
one, and for [Rebuild from nothing](#rebuild-from-nothing), which clones
`stable`.

**Changing something on the developing Mac** ends the same way whatever was
changed, and every playbook that says to commit on a branch means this.
`chezmoi re-add` and `chezmoi add` write to the source's working tree and
commit nothing, and `main` takes changes only through a pull request:

```bash
chezmoi re-add ~/.zshrc
chezmoi cd
git switch -c fix/<what>
git add -A                      # chezmoi add makes new files, which commit -a leaves out
git commit -m "<what and why>" && git push -u origin fix/<what>
gh pr create
# after the merge:
git switch main && chezmoi update
```

While the pull request is open the source is on its branch, so the source and
the home directory agree and `chezmoi status` is empty.

**A following Mac is for pulling.** A change made there shows as drift until it
has merged, been certified, and come back through `stable`. Switch the Mac to
developing first.

A ruleset stops `stable` being deleted or moved backwards. Nothing on GitHub
can check that a commit pushed to it was certified. `record.sh` is what keeps
that true. It moves `stable` only to a commit it has just tagged, in the same
push as the tag.

#### The hooks

That leaves one accident GitHub accepts: a commit made in a source that has
`stable` checked out, and then pushed. Two git hooks in `.githooks/` stop it
in the clone:

| Hook | Stops | Lets through |
| --- | --- | --- |
| `pre-commit` | a commit while `main` or `stable` is checked out | any other branch, and a detached `HEAD`, which is what a rebase commits with |
| `pre-push` | a push to `stable`, from any local branch, of a commit with no `certified/` tag | a commit that has the tag in this clone or gets it in the same push, which is what `record.sh` pushes |

git runs a versioned hook only in a clone whose `core.hooksPath` names the
directory. Script 08 sets that in the chezmoi source on every apply, and
`verify.sh` checks it. `clone-repos.sh` in
[dev-config](https://github.com/jcouball/dev-config) sets it in the working
clone. In any other clone:

```bash
git config core.hooksPath .githooks
```

The hooks are a guard against accidents, not a control. Each lives in one
clone, and `--no-verify` skips it. The rulesets are the control.

### Re-certify the rebuild

A pull request does not need a certification run to merge. It needs review, and
whatever shows the change itself works: a script run against stand-ins, a test
of the logic, an apply in a scratch directory. The pull request says what was
done.

Certify `main` when there is something on it to put on the Macs:

```bash
./certification/certify.sh
```

That clones the pristine base VM, boots it, runs the bootstrap from this README
against `main`, and then verifies. Transcripts land in `certification/logs/`.
Without a log, failures have to be inferred from wreckage. The bootstrap log
ends with the commit and the tree the VM built, and a copy of the `verify.sh`
that checked the VM is kept beside the logs.

`certify.sh` keeps the Mac awake for the run. When Amphetamine is running, it
starts a two-hour Amphetamine session and ends the session when it exits, or
uses a session that is already running and leaves that one as it found it.
When it cannot hold sleep off, a run with the lid open goes ahead and a run
with the lid shut stops.

Each line of output in a transcript starts with the time it arrived. The run
ends with a table of the time each step took and its share of the total, which
is in the bootstrap log too. `brew bundle` is one step in it. It prints the
"Installing" lines first, so the last package it names is not the slow one.
The lines after them say when each download finished and when each package
was installed, because script 02 runs `brew bundle` with `--verbose`.

**What needs a run before it reaches `stable`:** anything a rebuild runs or
reads. That is a provisioning script, `.Brewfile`, the mise config,
`.chezmoi.toml.tmpl`, `.chezmoiignore`, a managed config file, and `verify.sh`.
A tightened check counts exactly as a changed script does, because the previous
run passed a test that no longer exists. A major macOS upgrade needs a run too,
with no commit at all.

**What does not:** the README, `CLAUDE.md`, `record.sh`, `prepare-base-vm.sh`,
`certify.tests.sh`, and the files under `.github`. A commit
that changes only those can sit on `main` until the next run takes it along.
`certify.sh` is tested by `certification/certify.tests.sh` up to the point where
a VM boots, and from there by the next run it makes.

**One run can cover several changes.** It certifies the tip of `main`, and
everything merged since the last tag is in that commit. When a run of several
changes fails, the logs usually name the script. If they do not, certify the
changes one at a time. `--branch` certifies any pushed branch, and `main` can be
certified at an earlier commit by pushing that commit to a branch.

**To try one change in the VM before it merges**, name its branch:

```bash
./certification/certify.sh --branch <branch>
```

This is worth the wait for a new provisioning script or a change to the three
bootstrap commands, where a clean machine finds what nothing else does. The VM
clones the branch from GitHub, and `verify.sh` comes from the local checkout,
copied at the start of the run. So the script stops before booting the VM
unless all three of these hold:

- the branch is pushed,
- the local checkout is at the commit the branch has on GitHub, and
- `certification/verify.sh` has no uncommitted changes.

Run it once, after review, on the commit that will merge, because a new commit
on the branch means a new run. A passing branch run can be recorded for the
merged commit when the tree on `main` after the merge is the tree the VM built.
That holds when the branch contained `main`'s tip and nothing else landed in
between; the run says whether the branch contains `main`'s tip. `record.sh`
makes the comparison, and it is what decides.

`--branch main` is held to the same three. A run with no option also builds
`main`, and only warns when the checkout is at another commit or `verify.sh`
has uncommitted changes. When `--branch main` stops, nothing is pushed to
`main` to make it pass: check out `main` and pull, or certify the change from
its own branch.

**To try a change to a managed file, a check or the Brewfile without rebuilding**,
apply its branch onto the VM the last full run left:

```bash
./certification/certify.sh --apply-branch <branch>
```

It stops unless that VM exists, starts it if it is shut down, fetches and
checks out `<branch>` in its chezmoi source, and runs `chezmoi init`,
`chezmoi apply`, `chezmoi status` and `verify.sh` with the same skip lists a
full run uses. It takes the same three checkout checks as `--branch`, prints
the same check lines and `CHECKS PASSED -- NOT A CERTIFICATION` or
`CHECKS FAILED`, leaves the VM as it is, and writes no log that `record.sh`
would accept.

**To check a change to `verify.sh` alone**, `./certification/certify.sh --verify-only`
runs the new checks against the VM the last run left. It stops unless that VM
exists, and starts it if it is shut down. It takes about a minute.
Its verdict is `CHECKS PASSED -- NOT A CERTIFICATION` or `CHECKS FAILED`, never
`CERTIFIED`. It cannot be recorded, because it rebuilds nothing.

**To keep the VM a run left**, add `--no-replace`. A full run deletes the VM
of the run before it. With `--no-replace` the run stops when that VM exists and
changes nothing. Delete the VM by hand when it is no longer wanted:
`tart stop neuromancer-cert; tart delete neuromancer-cert`.

The three config repos' certification scripts take `--branch`, `--verify-only`
and `--no-replace`, print the same check lines and verdicts, and make the same
tag; `--apply-branch` is only here, where a full branch run takes about ten
minutes.
[The certification script interface](https://github.com/jcouball/dev-config/blob/main/certification-interface.md)
says what they share.

#### Record a run and move stable

A run gives the VM result only. To record it, apply the commit on the
developing Mac and run `record.sh` there, in the checkout `certify.sh` ran in:

```bash
chezmoi update
./certification/record.sh       # --dry-run shows the tag and makes nothing
```

`record.sh` reads the VM result from the run's logs, then stops unless all of
these hold:

- this Mac is Neuromancer or cortex,
- the run was CERTIFIED,
- the commit to certify is on `main` and has no `certified/` tag yet,
- `stable` is behind that commit, at it, or ahead of it,
- its tree is the tree the VM built,
- the `verify.sh` that checked the VM is the one at that commit,
- the chezmoi source on this Mac is at that commit, with nothing uncommitted,
  both before `verify.sh` runs and after it,
- the tag and `stable` can be pushed from this session, and
- `verify.sh` passes here with 0 warnings and 0 excluded, which is the
  real-hardware half. A warning or an excluded check there is a check that was
  not made.

The source has to be on `main` for that. A source on `stable` cannot be at a
commit that `stable` does not have yet, and the script says so. Commit a
`chezmoi re-add` to a branch, or set it aside, before recording.

It then shows the tag, creates it on the commit, and pushes the tag and
`stable` together, so both arrive or neither does. It certifies the tip of `main`
unless `--commit` names another commit, and reads the newest full run unless
`--log` names another bootstrap log. An older commit recorded with `--commit`
gets its tag and leaves `stable` where it is. If the trees differ, certify
`main` and record that run.

Then run `chezmoi update` on each Mac that follows `stable`.

Nothing is committed, so no pull request is needed to record a certification.
Write a defect the run found into [What a clean machine found](#what-a-clean-machine-found);
that part is still a change to this file.

Verify **outcomes, not exit codes**. A script returning zero has proved nothing.
That is the argument of [Certification](#certification), and it is why
`certify.sh` verifies even when the bootstrap exits non-zero.

#### The certified run

Each certification is an annotated tag on the commit it certifies, named
`certified/<date>-<short commit>`. The tag's message holds the result:

```bash
git fetch --tags
git tag -l 'certified/*' --sort=-creatordate | head -1    # the latest
git tag -n99 -l 'certified/*'                             # all of them, with results
```

```text
Certified 0248e29 on 2026-11-23

Clean-machine result: 51 passed, 0 failed, 0 warnings, 2 excluded
Real-hardware result: 51 passed, 0 failed, 0 warnings, 0 excluded

Machine:      VM, macOS 27.0.1, 6 CPU / 8 GB / 100 GB, user certuser
Host:         Neuromancer, macOS 27.2.1
Built from:   branch fix/homebrew-path-in-ssh-commands at 2b947d7
Tree:         1eb83e81fa018a022927a871678fbc6dac43537e
```

Tags made before 2026-12-05 say `VM result:` and `Guest:` on the two lines
that now say `Clean-machine result:` and `Machine:`, the words the other two
config repos' tags use.

What changed between two certifications is in the commits between their tags:
`git log <older tag>..<newer tag>`. A tag has one more line, `Triggered by:`,
when `record.sh` was given `--reason "<one line>"`. That is for a trigger no
commit records: a macOS upgrade, a new base VM, or a second run of a commit
that has not changed.

Certification is two halves, and a tag records both. `certify.sh` proves
the procedure against a machine with nothing on it. `verify.sh` run here,
without `SKIP_MAS`, proves what the VM run excludes,
so nothing is excluded on that side, and nothing is taken on trust.

`certification/record.sh` makes the tag, and makes it only when both halves
are about the same commit; it then moves `stable` to that commit.
[Record a run and move stable](#record-a-run-and-move-stable) says when to run
it. A tag that exists therefore always means a full
certification. `Built from` names what the VM cloned: `main`, or the branch
and the commit it was at before a rebase merge gave the change a new commit.

The real-hardware half comes from the Mac that recorded the certification,
which is the one being developed on at the time; the `Host` line says which.
A commit has one tag, from one Mac. On the other Mac, after `stable` has moved
and `chezmoi update` has run, `verify.sh` should give the same counts.

The tags are not signed. A ruleset on `certified/*` stops one being deleted or
moved, so a record cannot change after it is made. To correct a wrong tag,
turn the ruleset off first, on purpose.

The certifications made before `record.sh` existed were tagged by hand from
the table this section used to hold. Their messages have the same fields, say
`not recorded` where the table did not have a value, and end with a line saying
they were tagged by hand. The two oldest are VM runs with no real-hardware
half. The three newest also give cortex's result. The count of checks
changes from tag to tag as `verify.sh` gains or drops checks; that is
expected, and is why a tightened check triggers re-certification.

The exclusions are the 14 App Store apps, `zoom` and `tart`, which an Apple
Silicon VM structurally cannot do, and signing in to Tailscale, which a VM can
do and an unattended run cannot: a person has to approve the login in a browser.
(`postgresql@17`'s service was another until the formula was removed from
`.Brewfile`.) They are
reported as `SKIP`, never `WARN`, because a warning you are expected to ignore
on every run teaches you to ignore warnings. This README makes the same
argument about false chezmoi drift. `WARN` means look at it; `SKIP` means a declared,
permanent limitation of the run with nothing to be done about it here.

### The base image

Build it once and keep it. Reverting costs seconds, and rebuilding this
environment costs an hour.

tart is declared in `.Brewfile`, so a rebuilt Mac can re-certify itself without
an undeclared prerequisite in the recovery path. The certification VM does not
install it: `certify.sh` skips it there, and
[What certification cannot cover](#what-certification-cannot-cover) says why.
A real Mac installs it, and `verify.sh` on real hardware checks it.

```bash
# --disk-size MUST be set here. It cannot be fixed later: `tart set --disk-size`
# grows the virtual disk but not the APFS container inside it, and the container
# cannot be grown afterwards either, because macOS puts the Recovery partition
# *after* the data container -- so the new space is on the far side of it and
# `diskutil apfs resizeContainer` fails with -69519.
#
# The default 50 GB yields ~41 GiB usable, and `brew bundle` exhausts it partway
# through, reporting 113 failed package installs rather than "the disk is full".
tart create --from-ipsw=latest --disk-size 100 neuromancer-base

# CPU and memory *can* be changed later; only the disk cannot.
# --display units are POINTS for macOS guests, not pixels, so 1920x1080 is a
# logical display larger than a 14" MacBook Pro's own screen and the window will
# not fit. 1280x800 fits any laptop; --display-refit then lets the guest follow
# the window as you resize it.
tart set neuromancer-base --cpu 6 --memory 8192 \
                          --display 1280x800 --display-refit

ssh-keygen -t ed25519 -N '' -f ~/.ssh/id_ed25519_neuromancer_certvm \
  -C 'mac-dev-config certification VM'

tart run neuromancer-base
```

Complete Setup Assistant, naming the account **`certuser`, not `james`**.
Several of the defects in
[What a clean machine found](#what-a-clean-machine-found) are only visible to
a user who is not you, and
`.gitconfig` was broken for every other account for years. `certify.sh` expects
that name; override with `CERT_USER` if you pick another.

**Decline everything optional.** The base image should be as close to bare macOS
as possible. Anything switched on is machine state that is not in this repo, and
it widens the gap between "clean machine" and the machine certification runs
on.

| Setup Assistant asks | Answer | Why |
| --- | --- | --- |
| **FileVault** | **No** | It is unnecessary, and it breaks the harness. FileVault requires pre-boot authentication, and `certify.sh` boots the clone with `--no-graphics` and waits for SSH. An encrypted guest sits at an unlock screen nobody can type into, never brings up the network, and times out every run. On a real Mac, turn it on. |
| **Location Services** | No | Nothing in the Brewfile or the scripts uses it. Declining means macOS asks for a time zone by hand. **Set it correctly.** Every step of the bootstrap is an HTTPS download, and a badly wrong clock fails TLS validation with certificate errors rather than anything that says "your clock is wrong". `sudo sntp -sS time.apple.com` fixes it after the fact. |
| **Apple ID** | No | The App Store cannot be signed into in a VM at all, and iCloud has nothing to sync here. |
| **Automatic updates** | No | The base image must be a fixed macOS version. If it updates itself, a failing run might be failing because macOS moved rather than because the repo did, and the clean image you revert to is no longer the one you certified against. Clones inherit the setting too, so a run could pull a multi-gigabyte OS update while competing for the same disk and bandwidth as every package in `.Brewfile`. On the real Mac, topgrade's `system` step does this deliberately instead. |
| **Siri, analytics, Screen Time, Apple Pay, Find My** | No | Background services that add noise and state, and buy nothing. |

Everything after that is one command, because typing into a VM window is
miserable and error-prone. Boot the base image with this repo's
`certification/` directory shared in:

```bash
cp ~/.ssh/id_ed25519_neuromancer_certvm.pub certification/
tart run --dir=cert:"$PWD/certification":ro neuromancer-base
```

Then, in the VM's Terminal:

```bash
"/Volumes/My Shared Files/cert/prepare-base-vm.sh"
```

That installs the public key, grants passwordless sudo, and turns on Remote
Login. Those are the three things `certify.sh` needs to drive the VM
unattended, and none of them is part of the rebuild being certified. It
verifies each one rather than assuming, and stops if Remote Login needs the GUI
toggle. On a fresh install it does, because `systemsetup` requires Full Disk
Access that a new Terminal.app does not have.

The public key is also in
`private_dot_ssh/private_authorized_keys.tmpl`, on the line for the account
`certuser`. The apply replaces the VM's `~/.ssh/authorized_keys` with that
file, and `certify.sh` logs in again afterwards. So a new certification key
has to go in the template in the same change, or the run locks itself out of
the VM partway through and ends with `verify.sh` unable to connect.

Then **shut down and never boot `neuromancer-base` again.** `certify.sh` clones
it; booting the base itself lets it drift, at which point it is no longer a
clean machine.

Display changes only take effect at the next boot. `tart set` accepts them on a
running VM and exits zero, which looks like it worked. To resize a VM that is
already running, change the resolution inside the guest instead, under System
Settings > Displays.

#### Why not copy and paste

tart does support clipboard sharing, but on a macOS guest it requires
`tart-guest-agent` installed inside the VM, which is itself something you
would have to get in there first. The directory share above works from first
boot with no agent, no networking and no clipboard. `tart run --vnc` is the
other option. Screen Sharing supports copy and paste, but it needs Remote Login
already on, so it cannot help with the step that turns Remote Login on.

Apple's licence permits two macOS VMs on a Mac host. The clone is APFS
copy-on-write, so it costs seconds and almost no disk.

---

## System tools vs project runtimes

The comment at the top of `dot_config/topgrade.toml` states the rule:

> I use Topgrade to manage overall system and core tools, not the dependencies
> for individual software projects. This prevents a global update from
> accidentally breaking a project that depends on specific package versions.

**System and core tools** can be swept forward in bulk. **Project runtimes** are
pinned, and are never upgraded by a command that also upgrades your browser.
When adding something new, which of the two it is decides which layer owns it.

### Why `mac-dev-config` and not `dotfiles`

"dotfiles" names the mechanism, not the scope, and it is only half true here.
Plenty of what this repo manages is not dot-prefixed, and plenty of it is not a
file at all: the computer name, the runtimes mise installs, the JDK link.
`mac-dev-config` names the operating system and the role, not a host, because
the repo configures more than one Mac. It matches `windows-dev-config` and
`ubuntu-dev-config` so the three read as one system, and it stays
tool-agnostic, so it survives if chezmoi is ever replaced.

The repo was first called `dotfiles`. That name still redirects for
`git clone` and for web traffic. The `raw.githubusercontent.com` URL in the
bootstrap one-liner of the time was the part that mattered, though, and it
is served by a different, heavily-cached host whose behaviour on renamed
repositories GitHub does not document.

Measured immediately after that rename, the old raw URL returned `200`:

```console
$ curl -fsIL -o /dev/null -w '%{http_code}\n' \
    https://raw.githubusercontent.com/jcouball/dotfiles/main/README.md
200
```

That is encouraging but not conclusive, because a response that recent is
indistinguishable from a cache hit. Treat the old URL as unreliable, use the
new one everywhere, and if you ever want a real answer, re-run that `curl` well
after a cache lifetime has passed.

One rule regardless: **never create a new repository called `dotfiles`.** Doing
so permanently breaks the redirect for everything that still points at the old
name, including any copy of the old bootstrap line you are reading in an
emergency.

---

## The stack

| Layer | Tool | Owns |
| --- | --- | --- |
| 0 | git + gh | **Transport.** If a setting exists only on the machine and not here, it is not managed and will be lost. |
| 1 | chezmoi | **Declaration and orchestrator.** Config file contents, and the manifest of what should be installed. Its scripts call the layers below; it installs nothing itself. |
| 2 | Homebrew (+ `mas`) | **Applications and stable CLI tools.** Formulae, casks, VS Code extensions and App Store apps, all from `.Brewfile`. |
| 3 | mise | **The five runtimes.** go, node, python, ruby and rust, pinned exactly in `.config/mise/config.toml` and never swept. |
| 4 | npm · gem · cargo · pip | **Libraries and runtime-scoped tools.** Subordinate to layer 3. Re-pin a runtime and these go with it. |
| 5 | topgrade | **Owns nothing.** Dispatches layers 2 and 4 plus macOS updates, VS Code, gh extensions and chezmoi. |

### How the layers call each other

```text
        github.com/jcouball/mac-dev-config
                       │
                       │  chezmoi update
                       ▼
                    chezmoi                 renders files, runs scripts
                       │
                       │  scripts invoke
          ┌────────────┼────────────┐
          ▼            ▼            ▼
       Homebrew       mise     npm · gem · cargo
      apps & CLI    runtimes       libraries
          ▲            ▲            ▲
          └────────────┼────────────┘
                       │
                    topgrade                updates, never installs
```

Top-down is provisioning. Bottom-up is maintenance. The rule that keeps it
coherent is that **topgrade never introduces anything new.** If a tool appears
on this machine that isn't in the repo, something was installed without being
declared.

### Ownership rules

| Situation | Owner | Recorded in |
| --- | --- | --- |
| GUI app or stable CLI tool | Homebrew | `dot_Brewfile` |
| App Store app | `mas`, via Homebrew | `dot_Brewfile` (`mas` lines) |
| VS Code extension | Homebrew | `dot_Brewfile` (`vscode` lines) |
| Language runtime, version matters | mise | `dot_config/mise/config.toml` |
| Library inside a runtime | npm / gem / cargo | nowhere; it goes with the runtime |
| Config file contents | chezmoi | the `dot_*` file itself |

---

## Repository layout

```text
README.md                          this document (ignored, not deployed)
CLAUDE.md                          how an agent works in this repo (ignored)
LICENSE.txt                        MIT (ignored)
sshd-mac.conf                      sshd settings; script 07 installs it (ignored)
sudoers-verify-reads               the sudo rule for verify.sh; script 11 installs it (ignored)
.chezmoi.toml.tmpl                 asks the machine's name once, at init
.chezmoiignore                     keeps the ignored files out of the home directory
.gitattributes                     * text=auto eol=lf
.gitignore                         .DS_Store
.lychee.toml                       how the static check has lychee read links: offline, headings checked
.markdownlint.yml                  the rules the static check has markdownlint apply
.githooks/pre-commit               stops a commit on main or stable
.githooks/pre-push                 stops a push to stable of a commit that was not certified
.github/static-check.sh            the static check: render, lint, validate, and check Markdown, applying nothing
.github/static-check.tests.sh      its tests: a mistake of each kind makes it fail
certification/certify.tests.sh     tests of certify.sh's options and of its checks before a VM boots
.github/workflows/continuous_integration.yml   runs the check on every pull request

dot_Brewfile                       the formulae, casks, VS Code extensions and App Store apps
dot_config/mise/config.toml        the five pinned runtimes
.chezmoiremove                     files chezmoi deletes: ones this repo used to manage

dot_zshenv                         always sourced: JAVA_HOME, path_helper; Homebrew, mise's shims, ~/.local/bin when not a login shell
dot_zprofile                       login shells: Homebrew, mise's shims, ~/.local/bin
dot_zshrc                          interactive shells: mise activate, p10k, completions, aliases
dot_p10k.zsh                       the prompt (generated by `p10k configure`)
empty_dot_zlogin                   deliberately empty
dot_profile / dot_bash_profile / dot_bashrc    bash equivalents

dot_gitconfig                      identity, editor, aliases
dot_gitignore / dot_gitignore_global
private_dot_ssh/private_config     SSH config; the private keys are not managed
private_dot_ssh/private_authorized_keys.tmpl   the public key that opens this Mac
dot_config/topgrade.toml           update policy
dot_homebrew/brew.env              HOMEBREW_NO_ANALYTICS; dumps leave out Go, Cargo and npm
dot_pip/pip.conf
dot_pip/pip.conf.external          a second copy of pip.conf
dot_config/The Clock(Neuromancer) backup.tclk   a settings backup from The Clock on Neuromancer
dot_local/bin/executable_clear-cask-tool-quarantine   clears Homebrew's quarantine flag from arbitre and goreleaser
dot_local/bin/executable_brew-bundle-this-mac    `brew bundle`, without the Tailscale entry this Mac does not run
dot_local/bin/symlink_rex          ~/.local/bin/rex, a link to the rex inside Rex.app
dot_config/rex/init.lua            Rex's config file, which sets nothing yet
empty_dot_irbrc

dot_claude/settings.json           Claude Code: plugins, model, permission mode
dot_claude/CLAUDE.md               Claude Code: communication preferences, and how to work on each machine
dot_claude/skills/rex/SKILL.md     Claude Code: the Rex skill, which asks the installed rex for its guide

.chezmoiscripts/
  run_onchange_00_set_computer_name.sh.tmpl                        computer, host and local host names
  run_onchange_after_02_brew_bundle_install.sh.tmpl                everything in .Brewfile
  run_onchange_after_04_mise_install.sh.tmpl                       the runtimes, then checks that none is missing
  run_onchange_after_05_link_openjdk.sh.tmpl                       makes Homebrew's openjdk visible to macOS
  run_onchange_after_06_install_amphetamine_power_protect.sh.tmpl  Amphetamine Power Protect, laptops only
  run_onchange_after_07_sshd_remote_login.sh.tmpl                  key-only sshd, then Remote Login on
  run_after_08_git_hooks_path.sh.tmpl                              points the source's git at .githooks
  run_after_09_tailscale_daemon.sh                                 the Tailscale daemon, on a Mac with no battery
  run_after_10_install_rex.sh                                      Rex, from its publisher's disk image, when it is missing; its settings and a config reload, on every apply
  run_onchange_after_11_verify_sudo_rule.sh.tmpl                   the sudo rule that lets verify.sh read sshd's settings with no password
  run_after_99_brew_bundle_check.sh                                fails the apply if a .Brewfile entry is missing

certification/
  .gitignore                       keeps logs/ and the copied public key out of git
  certify.sh                       host side: clone a VM, rebuild it, verify it
  prepare-base-vm.sh               guest side, once: ssh access and passwordless sudo for the base image
  verify.sh                        guest side: assert outcomes, not exit codes
  record.sh                        host side: tag the certified commit with the result
  logs/                            transcripts (gitignored)
```

### Two path traps

**Anything in the source root without a leading dot becomes a target.**
`README.md`, `CLAUDE.md`, `LICENSE.txt`, `sshd-mac.conf`, `sudoers-verify-reads`
and `certification/` would all be written into the home directory; all six are
in `.chezmoiignore`. This is not
hypothetical. `README.md` was missing from that list for a long time, and
`~/README.md` was a copy of this file without anyone noticing. Dot-prefixed
source entries are ignored by chezmoi automatically, which is why real
dotfiles need the `dot_` prefix.

**The `after_` attribute is required, not stylistic.** chezmoi applies targets in
ASCII order of target name, and a script's target name includes its
`.chezmoiscripts/` prefix. So the numeric prefixes on the script filenames order
the scripts relative to each other and nothing else. What decides whether a
script runs before or after a managed file is how the file's name sorts against
`.ch`:

| Target | First letters | vs `.chezmoiscripts/` |
| --- | --- | --- |
| `.Brewfile` | `.B` (0x42) | **before**, so script 02 sees it |
| `.chezmoiscripts/…` | `.ch` (0x63 0x68) | |
| `.config/mise/config.toml` | `.co` (0x63 0x6f) | **after**, so script 04 does not see it |

That is not a theory. Applying a stripped-down copy of this repo to an empty
destination, with one script carrying `after_` and one without:

```text
NO-AFTER script: mise config exists? NO;  .Brewfile exists? YES
AFTER script:    mise config exists? YES; .Brewfile exists? YES
```

Every script that reads a chezmoi-managed file therefore uses `run_..._after_`,
which runs it once every file has been written. See
[Certification](#certification) for what this cost before it was fixed.

---

## Which shell

Keep the two ideas separate. The **terminal** is the window, and the **shell**
is what runs in it.

**zsh is the shell**, macOS's default, with
[powerlevel10k](https://github.com/romkatv/powerlevel10k) for the prompt. The
bash files exist because scripts and older tooling still land in bash, not
because anything is run there interactively.

**Rex is the terminal.** Script 10 installs it and keeps five of its settings,
the terminal font among them. [Rex](#rex) says how.

### Which zsh file, and why

This is the part that is easy to get wrong, because the three files are sourced
in different circumstances and by different kinds of shell:

| File | Sourced by | Holds |
| --- | --- | --- |
| `.zshenv` | every zsh, including non-interactive ones | `JAVA_HOME`, `path_helper`. Things a script invoked by an app must see. In a zsh that is not a login shell, also what `.zprofile` holds. Sets `PAGER` and `GIT_PAGER` in a non-interactive zsh. |
| `.zprofile` | login shells | Homebrew's `shellenv`, mise's shims, `~/.local/bin`. |
| `.zshrc` | interactive shells | The prompt, completions, aliases, options. Runs `brew shellenv` again and then `mise activate`, which goes in front of it. |

mise's shims are set in `.zprofile` rather than `.zshrc` deliberately. A
non-interactive shell, such as a git hook, a `Makefile` or an editor task,
never reads `.zshrc`, and without the shims on `PATH` it gets the system Ruby
instead of the pinned one, which fails in confusing ways much later.

That covers a shell a login shell started, because it inherits the login
shell's `PATH`. It does not cover `ssh cortex <command>`, because sshd runs the
command as `zsh -c`, which is not a login shell and reads `.zshenv` only. So `.zshenv`
does the same three things as `.zprofile` when the shell is not a login shell.
Without that, `ssh cortex 'chezmoi status'` fails with `command not found`,
while an interactive `ssh cortex` works. A login shell is left to `.zprofile`
because `/etc/zprofile` runs `path_helper` after `.zshenv` and would move the
system directories back in front. The two blocks are copies; change them
together.

`.zshrc` still has to touch `PATH`, for two reasons. `path_helper` in `.zshenv`
moves the system directories to the front in every zsh, so `.zshrc` runs
`brew shellenv` again to put Homebrew back ahead of them. That in turn puts
Homebrew ahead of the shims, so the next line runs `mise activate`. Without it,
`python3` is Homebrew's copy, installed as a dependency of other formulae, and
not the version pinned in the mise config.

`mise activate` puts each runtime's own directory on the `PATH` instead of the
shims, and changes them on `cd` into a project that has its own versions. A
command then starts without going through a shim. It works from the prompt, so
it is only for interactive shells. Everything else uses the shims.

A command run through Rex or ssh does not page its output, because `.zshenv` sets
`PAGER` and `GIT_PAGER` to `cat` in a non-interactive shell. An interactive shell
still pages.

**Everything that touches Homebrew or the Command Line Tools is guarded.** Those
files are written by chezmoi during the very first apply, before Homebrew and
the runtimes exist, so an unguarded `eval "$(brew shellenv)"` or
`xcrun --show-sdk-path` errors on every shell you open during provisioning.

---

## Remote access over SSH

Each Mac can be reached over ssh from the other, and from any machine on the
LAN or the tailnet that holds its key. A session logs in as `james`, an
administrator, so a login is close to full control of the machine. Three
things limit who gets one,
the same three [ubuntu-dev-config](https://github.com/jcouball/ubuntu-dev-config)
and [windows-dev-config](https://github.com/jcouball/windows-dev-config) use:

- **Keys only.** [sshd-mac.conf](sshd-mac.conf) is installed as
  `/etc/ssh/sshd_config.d/00-mac-dev-config.conf`. It allows public keys alone,
  so the account password does not open a session, and it refuses root.
- **Keys from this repo.** chezmoi writes `~/.ssh/authorized_keys` from
  [private_dot_ssh/private_authorized_keys.tmpl](private_dot_ssh/private_authorized_keys.tmpl).
  Each line must start with `restrict` or `restrict,pty`; script 07 fails the
  apply on any other.
- **LAN and tailnet only.** macOS has no ufw, so sshd does this itself.
  `AllowUsers` admits `james` from `192.168.0.0/16`, the LAN, and from
  `100.64.0.0/10`, the tailnet, and nobody else. The addresses are IPv4, so a
  login over IPv6 is refused. The `Host` blocks in
  [private_dot_ssh/private_config](private_dot_ssh/private_config) set
  `AddressFamily inet` for that reason, because a `.local` name and a tailnet
  name both resolve to an IPv6 address as well.

**The tailnet is the Tailscale network the machines are signed in to.** Each
has an address in `100.64.0.0/10` and a name there: `neuromancer`, `cortex`,
`sophon`, `rama`. The `Host` blocks for neuromancer, cortex and sophon use
those names, so `ssh cortex` works from anywhere Neuromancer has a network.

- **It needs Tailscale running at both ends,** on the LAN too. With it off at
  either end, name the LAN address: `ssh -o HostName=cortex.local cortex`.
- **`100.64.0.0/10` is not Tailscale's alone.** Carriers use it for shared
  addresses. On a network that hands those out, a neighbour's login gets as
  far as the key check, which is where a login from the LAN gets.
- **This repo installs Tailscale and does not sign it in.**
  [Tailscale](#tailscale) has both halves.
- **The tailnet is left open between the machines.** Its access rules, in
  the Tailscale admin console, say which device may reach which ports. They
  are not managed here and are left at the default, which allows everything,
  on purpose, because only the owner's devices are signed in to it. So each of
  them reaches every port a Mac listens on, and for ssh the key is what stands
  between a device on the tailnet and a login.

Forwarding is off. `DisableForwarding yes` covers ports, the agent, X11, and
tunnels, and no key option can turn it back on. Use `scp` or `sftp` to move
files; both still work.

Script 07 installs the drop-in, checks it with `sshd -t` and `sshd -T`, puts
the previous file back if either fails, and only then turns Remote Login on. It
uses `launchctl`, not `systemsetup -setremotelogin on`, which needs Full Disk
Access for the terminal. Nothing is reloaded, because launchd starts a new sshd
for each connection, and each reads the configuration and the key file afresh.

There is one key for each Mac, named for the Mac it opens:

| Key | Opens | Private half is on |
| --- | --- | --- |
| `id_ed25519_neuromancer` | Neuromancer | Neuromancer, and 1Password |
| `id_ed25519_cortex` | cortex | Neuromancer, and 1Password |

Both private halves are kept on the primary development machine, which is
Neuromancer. Another machine normally holds none. It is given copies by hand
only while it is the primary development machine, and they come off when it
stops being that. cortex's `Host neuromancer` block names
`~/.ssh/id_ed25519_neuromancer`, so cortex can open Neuromancer once a copy of
that key is there.
[Set up a client](#set-up-a-client) has the steps.

To take a key away from a machine, run `ssh-add -d` on the key file and then
delete the file. Deleting the file alone is not enough, because ssh hands a key
to the machine's ssh-agent when it is first used (`AddKeysToAgent yes`), and the agent
keeps its copy for as long as it runs.

Run `ssh-add -d` in a session that can reach the agent the key was given to.
On a Mac that is a terminal at its desktop. An ssh session into a Mac has no
agent, so `ssh-add` there answers "Could not open a connection to your
authentication agent" while the desktop's agent may still hold the key. That
answer says only that this session has no agent. Delete the file without
`ssh-add -d` only when the key was never used from a session that has one.

The template picks the line by the machine's name, so each Mac accepts its own
key and no other. A copy of a private key on a machine that travels should
have a passphrase, so a stolen copy of the file is useless on its own. A copy
on a machine that stays at home has none, so it works after a restart with
nobody there to type one. Nothing here can enforce either.

**A sleeping Mac does not answer.** Nothing here keeps one awake.

**`AllowUsers` also names `certuser`**, from `192.168.64.0/24`, the network
tart gives its VMs. That is the certification VM's account. No Mac has it, so
on a Mac the entry admits nobody.

### After a restart

FileVault is on, so after a restart the disk stays locked until someone enters
the account password. Until then a key login is refused. The Mac can be
unlocked over ssh, from a terminal on the LAN. Nothing on the Mac runs while
the disk is locked, Tailscale included, so it is not on the tailnet and the
`.local` name has to be given:

```text
$ ssh -o HostName=cortex.local cortex
This system is locked. To unlock it, use a local
account name and password. Once successfully
unlocked, you will be able to connect normally.
(james@cortex.local) Password:
System successfully unlocked.
You may now use SSH to authenticate normally.
```

Type the Mac account password. The session does not return after the last
line. Press Ctrl-C and run the same command again, which logs in with the key.

What brings the Mac back onto the tailnet depends on which Tailscale it runs:

| Mac | Runs | `ssh cortex` by its tailnet name works |
| --- | --- | --- |
| no battery (cortex) | the daemon | a minute or two after the unlock, with nobody logged in |
| MacBook (Neuromancer) | the app | once someone has logged in at the desktop |

**From outside the LAN, unlock through a machine that is on it.** The unlock
asks for the account password and no key, so the machine in between needs
nothing of cortex's:

```bash
ssh -t rama ssh james@cortex.local
```

Tested from rama on 2026-11-25, with Neuromancer on another network.

- **The password unlocks the disk and opens no session.** This is the one
  prompt the keys-only setting does not cover.
- **It needs a terminal.** A command that cannot ask for the password, such as
  one a script runs, gets `Permission denied`.
- **The disk stays unlocked until the next restart.** Logging out at the
  desktop does not lock it again, so a key login works with nobody logged in.
- **It needs the network before login.** Apple supports this on a Mac with
  Apple silicon running macOS 26 or later, with Remote Login on, over Ethernet
  or a Wi-Fi network that is open or uses WPA2 with a password.

Tested on cortex on 2026-11-23, running macOS 27.2.1 on Ethernet.

This is also how to reach cortex after a power cut. It is set to start up when
power returns ("Start up automatically after a power failure" in System
Settings > Energy; `pmset -g` shows `autorestart 1`). That setting was made by
hand and nothing in this repo sets it. Once it has started, unlock it as above.

### The sudo rule for verify.sh

sudo asks for the account's password, with one exception.
[sudoers-verify-reads](sudoers-verify-reads) is installed as
`/etc/sudoers.d/verify-reads`, and lets the account run these commands as root
without one:

| Command | What `verify.sh` reads with it |
| --- | --- |
| `sshd -T -C user=<account>,host=client,addr=192.168.0.2` | The settings sshd will apply to a login, whatever the files say |
| `visudo -c` | Whether sudo's whole configuration is sound |
| `cat /etc/sudoers.d/verify-reads` | The rule itself, to compare with the repo's |

They are there so that the full check can be made by something with no
terminal to type a password at: an agent, or `record.sh` run by one. Before the
rule, the sshd check was a warning in such a session, and `record.sh` refuses
a run with a warning. So `verify.sh` and `record.sh` ask for no password.
Where the rule is not answering, `record.sh` says so and asks as it used to.

**Each command changes nothing and prints settings, not secrets.** `sshd -T`
reads the host keys to start, which is why it needs root, and prints none of
them.

**The arguments are fixed.** sudo runs each command with exactly the arguments
in the file. `sshd -T` with any other option asks for the password, and so
does `visudo` with anything but `-c`. A rule that named `sshd` alone would let
the account run `sshd -f <file>` as root, which reads a file of the caller's
choosing.

**Nothing else changes.** Every other sudo command asks for the password,
`chezmoi apply` and `chezmoi update` included, whenever a script that needs
root runs. A rule wide enough to cover what those scripts do would be root
without a password for anything running as the account.
[dev-config issue 18](https://github.com/jcouball/dev-config/issues/18) looks
at a way to do that safely.

**The install is built not to leave sudo broken.** A sudoers file that does not parse
can stop sudo working, and then nothing run through sudo could remove it. So
script 11 does the whole install in one root shell. It writes the file under a
name sudo does not read and has `visudo -c` accept it. It moves any earlier
copy of the rule aside and asks `visudo -c` what it objects to with no rule in
place. Then it renames the new file into place and asks again. The rule stays
if the whole configuration passes, or if the second check fails exactly as the
first did: the same exit status and the same complaints. A check that was
itself killed counts as no answer. Otherwise the same shell puts back what was
there before, and prints both answers.

It does not ask for a clean answer, because another file there may already
draw a complaint: Amphetamine Power Protect installs its own with mode 644,
which classic `visudo -c` fails on though sudo reads the file.

That shell also puts things back if it is stopped partway, by a failing step
or a signal, and ignores further signals until it has finished doing so. If it
is killed outright, it cannot, and the next run puts back the copy it had
moved aside before doing anything else.

That is the one case with no guarantee. The next run goes through sudo, so it
works only if sudo still runs with whatever the killed shell left in place. If
sudo refuses, put the copy back from a root shell that does not depend on
sudo. In a root shell on the running system, if there is one:

```bash
mv /etc/sudoers.d/verify-reads.old /etc/sudoers.d/verify-reads
```

With no `verify-reads.old` there, the machine had no rule before, so remove
`/etc/sudoers.d/verify-reads` instead.

In macOS Recovery, `/etc` is Recovery's own and not the Mac's. Unlock and mount
the Mac's Data volume first, which Disk Utility does, and use the folder under
it, `/Volumes/<Data volume>/private/etc/sudoers.d`, for the same move or
removal. This path has not been tried.

**`verify.sh` reports what the install leaves alone.** The install puts the
rule in even where another file already draws a complaint from `visudo -c`.
`verify.sh` runs `visudo -c` on the whole configuration and fails on any
complaint, whoever's file it is about. It also fails while a
`verify-reads.old` or `verify-reads.new` is in `/etc/sudoers.d`, which only an
install that was killed outright leaves.

**`verify.sh` reads the installed file back** and compares it with the repo's,
ignoring any password typed earlier in the session, so a pass means the rule
itself answered. It also checks that the file is root's, with mode 440.

**If the rule goes missing,** `verify.sh` fails its check and `record.sh` asks
for the password. `chezmoi apply` alone does not put it back, because script
11 runs again only when the rule's text changes. Clear its record first:

```bash
chezmoi state delete --bucket=entryState \
  --key="$HOME/.chezmoiscripts/11_verify_sudo_rule.sh"
sudo -v && chezmoi apply
```

### Tailscale

The tailnet is what makes the Macs reachable from outside the LAN. Tailscale
comes two ways on macOS, and which one a Mac runs depends on whether it has a
battery:

| Mac | Runs | Installed from | Starts |
| --- | --- | --- | --- |
| MacBook (Neuromancer) | the app | `cask "tailscale-app"` | when someone logs in at the desktop |
| no battery (cortex, the certification VM) | the daemon, `tailscaled` | `brew "tailscale"` | at boot |

A Mac with no battery is one that is reached with nobody at it, so it has to
come back onto the tailnet without a desktop login. The daemon does that. It
has no menu bar item, cannot use an exit node, and is updated by Homebrew and
not by itself. A MacBook keeps the app, which has all three.

The Brewfile declares both entries, and a plain `brew bundle` installs both.
**Use `brew-bundle-this-mac` wherever `brew bundle` would install or check.**
It is `brew bundle` with the entry this Mac does not run added to Homebrew's
skip list (`HOMEBREW_BUNDLE_BREW_SKIP` or `HOMEBREW_BUNDLE_CASK_SKIP`), and it
passes its arguments on:

```bash
brew-bundle-this-mac --file="$HOME/.Brewfile"
```

Scripts 02 and 99 run it. `verify.sh` applies the same rule itself, and fails
if the variant left out is installed, so the skip hides nothing. `brew bundle
dump` and `brew bundle cleanup` are used as they are, because neither installs.

**Script 09 installs the daemon** with `tailscaled install-system-daemon`. That
copies the binary to `/usr/local/bin/tailscaled`, owned by root, and loads
`/Library/LaunchDaemons/com.tailscale.tailscaled.plist`.

- **Not `sudo brew services start tailscale`.** That hands the formula's files
  to root, and the next `brew upgrade` cannot remove them without sudo.
- **The copy does not follow an upgrade of the formula.** Script 09 runs on
  every apply, compares the two versions, and installs again when they differ.
  That restarts the daemon, and a session that came in over the tailnet stalls
  for the seconds it takes.
- **The plist it writes has no `KeepAlive`,** so launchd would start the daemon
  at boot and not again after it exits. Script 09 adds the key with
  `PlistBuddy` after each install and loads the job again, because launchd
  reads a plist only when it loads the job. So an install starts the daemon
  twice, seconds apart. On a Mac whose job has no `KeepAlive` yet, the next
  apply adds it and loads the job again with no install, and a session that
  came in over the tailnet stalls for that too.
- **A daemon that exits is back within about 10 seconds.** launchd waits that
  long between two starts of a job. `verify.sh` checks that launchd lists
  `keepalive` for the job. Script 09 still installs again when the job is
  loaded and not running.

**Signing in is done by hand, once for each Mac.** It needs a browser.

- **The daemon:** `sudo tailscale up` prints an address. Open it on any machine
  and approve the login.
- **The app:** open Tailscale, approve the VPN configuration and the system
  extension, sign in, and turn on "Launch at login" in its settings.
- **Both:** in the [admin console](https://login.tailscale.com/admin/machines),
  turn off key expiry for the Mac. With it on, the Mac leaves the tailnet after
  180 days and has to be signed in again at its console.

A Mac that was signed in before a rebuild comes back as a new machine. Delete
the old entry in the admin console first, or the new one is named `cortex-1`
and `ssh cortex` reaches nothing.

**To move a Mac from the app to the daemon,** work at its console, because the
Mac is off the tailnet from the first step to the last.

```bash
brew uninstall --cask tailscale-app
sudo shutdown -r now
# after the restart:
sudo -v && chezmoi apply
sudo tailscale up
```

Tailscale's documentation says to remove the app and restart before another
variant is installed. Script 09 stops the apply while the app is still there.

**To take the daemon off:** `sudo tailscaled uninstall-system-daemon`.

**Check a machine that has restarted with `ssh <name> hostname`, not
`tailscale ping`.** From the Mac app, `tailscale ping` to a machine that has
just restarted fails until some other connection is made to it. See
[dev-config#7](https://github.com/jcouball/dev-config/issues/7).

### Rex

[Rex](https://www.superlogical.com/rex/) is a terminal with a server behind
it. The server holds the sessions, so a terminal keeps running when its window
closes, and a terminal opened on another machine keeps running when this Mac
disconnects or sleeps. It is the terminal on both Macs and the way to work on
the other machines.

**Both Macs get the same install**, so either can be the one typed at or the
one reached. rama and sophon have the server only.

**Script 10 installs the app**, because Rex has no Homebrew cask and is not in
the App Store. It downloads the publisher's disk image and copies `Rex.app` to
`/Applications` when none is there. Before copying, it checks that the app's
signature is valid, that the signing team is Superlogical's (`AG92C3PT77`),
and that Gatekeeper calls it notarized. curl does not quarantine a download,
so Gatekeeper would not look at the app by itself. After that the app updates
itself, and the script leaves an installed Rex alone. If a cask appears, the
script is replaced by a line in `.Brewfile`.

**`rex` is a link.** chezmoi manages `~/.local/bin/rex`, a link to the `rex`
inside the app bundle, so the command follows the app through its updates.
`~/.local/bin` is on `PATH` in every shell, and it is where Rex's ssh lookup
finds `rex` on a Mac it connects to.

**Machines connect over ssh, and nothing else.** A client runs
`rex -S ssh://cortex ...`, which logs in with the key and `Host` block it
already has and runs `rex` there. The first connection starts a server, which
runs until it is stopped or the Mac restarts, with or without sessions and
with nobody logged in at the desktop. Nothing starts it at boot, because
`rex server install` does not support macOS. No Rex network listener is
turned on, so there is nothing for the firewall or the tailnet to allow.

**Script 10 keeps five settings**, which are seven keys in the app's
preferences (`com.superlogical.rex`). It writes them when it installs the
app, before the app is first opened, and the app keeps what it finds there.
On every later apply it reads them and writes again any that has changed.

- The app installs its updates unasked (`RexAppUpdateAutomation` is
  `install`). In the app this is "Install updates automatically" on, which
  relaunches Rex when its window is not showing. The switch is under
  Settings > General, behind the info button beside "Update Channel". The
  channel is left at Stable, which is `RexAppUpdateChannel` not set or
  `stable`. Script 10 does not write that key, and `verify.sh` fails on a
  Mac that follows another channel. The script downloads the stable release.
- "Let agents name sessions" is on (`rex.agents.names-sessions` is true), so
  an agent labels its session after the task it is working on. This one has
  to agree with the repo. When it starts, and when the setting changes, the
  app rewrites its session-start hook in `~/.claude/settings.json` and its
  skill, `~/.claude/skills/rex/SKILL.md`, to match the setting. The repo has
  both in the form the app writes when the setting is on. With the setting
  off, the app changes both files and the next `chezmoi apply` asks about
  them. To stop agents naming sessions, four things change in one pull
  request: the two files, copied from a Mac after the setting is turned off
  there (each gains `--feature-session-naming=false` on one line); the value
  script 10 writes, to false; and the value `verify.sh` expects, to 0. Turn
  the setting off on the other Mac once that is applied.

- The tabs are in a column at the left of the window, not in a row along the
  top (`Workspace.tabStyle` is `vertical` and `Workspace.sidebarPosition` is
  `left`). This is a preference and nothing depends on it. Unlike the first
  two, writing it before a first launch has not been tried. If a new install
  opens with the tabs along the top, set it in the app.
- The app's icon is "Vibe", and it shows in the menu bar and not in the Dock
  (`Workspace.appIcon` is `vibe` and `Workspace.appIconVisibility` is
  `menuBarOnly`). Also a preference, and also untried before a first launch.
  Both are under Settings > General.
- The terminal font is `MesloLGS NF` (`Workspace.terminalFontName`), the Nerd
  Font this repo installs, which the prompt's symbols need. Untried before a
  first launch as well. If the prompt shows boxes where its symbols should
  be, set it under Settings > Terminal > Typography.

A setting changed in the app goes back at the next `chezmoi apply`. The
script prints a line for each key it corrects, with the value it found, and
nothing when all seven are right. `verify.sh` checks all seven. To change one
for good, change the value in script 10 and in `verify.sh`.

A write does not reach a running Rex, which reads its settings when it
starts. After a correction, quit and reopen it. That was tried on 2026-12-04
with `Workspace.tabStyle` and Rex 1.0.1. The new value changed nothing while
the app ran, the app did not write the key back when it quit, and it used the
new value at its next start. The other six keys were not tried.

**Set by hand, once on each Mac, after opening the app:** the other machines,
each with "Add Remote Host…" from the command palette: `ssh://cortex` or
`ssh://neuromancer`, `ssh://rama` and `ssh://sophon`. The app stores them on
this Mac's Rex server, where `rex hosts list` shows each as `stored` and
`rex -S rama ...` reaches rama by its label.

**`~/.config/rex/init.lua` is managed and sets nothing.** A `rex.host` line in
it would declare a host, and the server lists one, but the app does not: tried
on Neuromancer on 2026-12-29 with app 1.0.2, before and after reopening the
app. The server reads the file when it starts and at `rex config reload`,
which script 10 runs on every apply. `verify.sh` checks the file with
`rex config check`.

**Leave "Remote Control" off.** It is under Settings > General > Client Info.
With it on, the app performs actions sent through any server it is connected
to, and it is connected to the other three machines. Tried on 2026-12-05 with
the switch on and Neuromancer's Rex server at 1.0.1: a process on rama sent
`client.palette.toggle` to the app on Neuromancer through rama's own server,
and the app accepted it.
With the switch off the app refuses the same action. The actions the app
offers include `pane.send_key` and `pane.paste`, which type into a pane, so
with the switch on a machine that holds no key for this Mac could run
commands on it. Those two were not tried. Nothing here needs the switch:
`rex new`, `run`, `capture`, `cp` and `kill` work with it off. Script 10 does
not keep this setting, because no preference key for it was found.

The app keeps its state in `~/Library/Application Support/rex`. That and the
rest of its preferences are not managed here.

**Never run `rex skill setup`.** It writes the agent skill and edits
`~/.claude/settings.json`, which chezmoi manages. The app does the same each
time it starts, and writes what the repo has while the setting above is on.
Both results are in this repo already: the skill is
[dot_claude/skills/rex/SKILL.md](dot_claude/skills/rex/SKILL.md), the file
that command writes, unchanged, and its session-start hook is in
[dot_claude/settings.json](dot_claude/settings.json).

### Full Disk Access in a Rex terminal

A command run in a Rex terminal can read macOS's protected folders only when
the Rex server behind the terminal has Full Disk Access. The same grant lets
the command replace an app in `/Applications`, because Full Disk Access
includes App Management.

`topgrade` needs App Management and no more. With `greedy_cask` on, Homebrew
upgrades the apps that update themselves, and by the cask question in
[Homebrew's FAQ](https://docs.brew.sh/FAQ) it needs App Management or Full
Disk Access to replace an app that another user owns. Google Chrome is one.
`root` owns `/Applications/Google Chrome.app` on both Macs. By the same
answer, an app the account owns upgrades without either grant. `sudo` does
not get around the check.

Full Disk Access is what is granted here, because Rex terminals are also
wanted for commands that read the protected folders. App Management alone
was not tried for either entry in the table below. Someone who wants only
the upgrades should try that first, because it is the narrower grant, and with
`sshd-keygen-wrapper` the difference reaches every ssh login.

Rex Server needs no Screen & System Audio Recording grant: on Neuromancer it
has been switched off since 2026-12-05.

Which grant the server uses depends on what started it, so a Mac that is
both typed at and reached from other machines needs two. Both are set by
hand, once on each Mac, under System Settings > Privacy & Security > Full
Disk Access:

| Server started by | How `ps` shows it | Grant it needs |
| --- | --- | --- |
| The Rex app on this Mac | a path through `Rex Server.app` | Rex Server |
| A connection from another machine | a bare `rex server run` | `sshd-keygen-wrapper` |

`sshd-keygen-wrapper` is the entry macOS uses for anything started from an
ssh login, and it is in the list already, switched off. If Rex Server is not
in the list, add it with `+` from
`~/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app`.
macOS ties the grant to the app's identifier (`com.superlogical.rex.server`)
and signing team, not to the path, so it should carry over when the app
installs a newer server. That has not been seen across an update yet.

A grant to Rex, the app in `/Applications`, does nothing for a terminal. The
app's own "Grant System Permissions…" dialog says otherwise.

After a restart the server is the second kind whenever Rex is open on
another machine. Nothing starts Rex at boot, and the Rex app on the other
machine redials its remote hosts by itself, so it starts the server here once
the disk is unlocked. Opening the Rex app on this Mac afterwards attaches to
that server and does not replace it.

**To check a terminal,** run these in it:

```bash
ps -axo command | grep "rex server run"
ls ~/Library/Safari
```

The first says which kind of server is running. The second lists files when
Full Disk Access applies and prints `Operation not permitted` when it does
not.

**Restart the server after changing a switch.** Run "Restart Server…" from
the command palette of the Rex app on this Mac, with Rex quit on the other
machines so that none of them starts the server first. Every trial below
restarted the server after a change, so whether a running server picks one
up is not known. The `sshd-keygen-wrapper` switch was only tried with a
restart of the Mac after it.

**The cost of `sshd-keygen-wrapper`** is that every ssh login to this Mac has
Full Disk Access, not only a Rex session. A login can read Mail, Messages,
Safari's data and the Time Machine backups, and can replace apps. Logins are
key-only, so the grant adds to what a stolen key or an agent working over ssh
can reach. Without the grant, Full Disk Access after a restart needs someone
at the Mac, who quits Rex on the other machines and then starts the server
from the Rex app here.

All of this was tried on cortex on 2026-12-04, with macOS 27.2.1 and Rex
1.0.1:

- With no grant, `topgrade` in a Rex terminal failed on `google-chrome` with
  "your terminal does not have App Management permissions". The same run in
  Warp, the terminal these Macs had then, which had Full Disk Access,
  succeeded.
- With the app-started server, Rex Server on and Rex off gave access. Rex on
  and Rex Server off did not, with `sshd-keygen-wrapper` on both times.
- With a connection-started server, Rex and Rex Server on and
  `sshd-keygen-wrapper` off gave no access.
- With Rex Server and `sshd-keygen-wrapper` on and Rex off, cortex was
  restarted and unlocked over ssh. A Rex session from Neuromancer, with
  nobody logged in at cortex's desktop, had access.

On Neuromancer both grants are on as well. Only the app-started server was
tried there, and it had access. A connection-started server could not be
tried, because no other machine holds a key that logs in to Neuromancer.

**A cask upgrade that fails this way leaves the app empty.** Homebrew moves
the app's contents to a backup before it finds it cannot finish, and cannot
move them back, so `/Applications/<name>.app` is left holding an empty
`Contents` directory. Each further attempt adds another backup directory
under `/opt/homebrew/Caskroom/<cask>/<version>/`. To repair it, run
`brew upgrade --cask <cask>` in a terminal that has App Management or Full
Disk Access. That installs the new version and removes the old version's
directory, backups included.

### Set up a client

The public keys are already in the repo, so a client needs only its own copy
of the private half. Nothing changes on the Mac being logged in to.

On the client, save the private key from the item of the same name in
1Password to `~/.ssh`, here for cortex, and make it readable by its owner
alone. ssh refuses a private key file that others can read.

```bash
chmod 600 ~/.ssh/id_ed25519_cortex
```

On a machine that travels, the copy needs a passphrase. If it has none, give it
one. On a machine that stays at home, the copy has none. If it has one, take it
off. Type the old passphrase, then press Enter at both prompts for a new one.
The command is the same either way:

```bash
ssh-keygen -p -f ~/.ssh/id_ed25519_cortex
```

A Mac set up from this repo already has the `Host` blocks. On another client,
add one to `~/.ssh/config`. `UseKeychain` is for a Mac, and stores the
passphrase in the Keychain so commands run without a prompt; leave it out
elsewhere.

```text
Host cortex
  HostName cortex
  User james
  IdentityFile ~/.ssh/id_ed25519_cortex
  IdentitiesOnly yes
  ForwardAgent no
  AddressFamily inet
  AddKeysToAgent yes
  UseKeychain yes
```

Check from the client: `ssh cortex 'scutil --get ComputerName'` prints
`cortex`. For a copy with a passphrase, the first login asks for it once and
stores it.

### Add a Mac

Make a key named for the new Mac. `ssh-keygen` asks for a passphrase; give it
one.

```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519_<name> -C id_ed25519_<name>
```

Store the private key in 1Password as an SSH Key item of the same name. In a
checkout of this repo, add an `else if` branch for the machine's name to
`private_dot_ssh/private_authorized_keys.tmpl`, holding
`restrict,pty` and the contents of `~/.ssh/id_ed25519_<name>.pub`, and add a
`Host` block to `private_dot_ssh/private_config`. The name is compared in lower
case with the computer name chezmoi asked for at `chezmoi init`. Open a pull
request and merge it. The developing Mac gets the change at its next
`chezmoi update`. A Mac that follows `stable`, the new Mac included, gets it
only after the change has been certified and recorded. See
[Record a run and move stable](#record-a-run-and-move-stable). Then run
`chezmoi update` on each of them.

A Mac whose name has no branch gets a key file with no key, so Remote Login is
on and nobody can log in. Script 07 warns, and `verify.sh` fails, until the branch
exists.

### Replace a key

Make the new key as in [Add a Mac](#add-a-mac), under the same name, and
replace the private key in the 1Password item. In a checkout of this repo,
replace the key on that Mac's line in
`private_dot_ssh/private_authorized_keys.tmpl`, then open a pull request and
merge it.

The old key stays authorized on a Mac until that Mac has the change. The
developing Mac has it at its next `chezmoi update`. A Mac that follows
`stable` has it only after the change has been certified and recorded, and
`chezmoi update` has run there. If the old key cannot wait for that, make the
Mac a developing one:

```bash
chezmoi git -- fetch origin && chezmoi git -- switch main && chezmoi update
```

Leave it on `main` until the change has been certified and recorded. Switching
back sooner applies `stable`'s copy of the template, which still has the old
key, so the old key would be authorized again and the new one removed. Switch
back once `stable` has the change. After `chezmoi git -- fetch origin`,
`chezmoi git -- log origin/stable` shows it.

Run that `chezmoi update` at the machine or over a session that is already
open, because the old key stops working once its line is gone. Then repeat
[Set up a client](#set-up-a-client) on each client.

### Revoke a key

Delete the key's line from `private_dot_ssh/private_authorized_keys.tmpl` and
run `chezmoi apply` on the Mac it opens. sshd reads the file on every login, so
the key stops working at once. A session the key already opened stays open
until it is closed or its sshd process is killed.

### Change the primary development machine

One machine at a time is the primary development machine: the one the
configuration repos are worked on from. Today it is Neuromancer. Any of the
four can take the role. What follows the role, on a Mac:

| What | While it has the role | While it does not |
| --- | --- | --- |
| The machines' ssh keys, `id_ed25519_<machine>` | a copy of each | none |
| `gh` | logged in | logged out, unless it records certifications |
| The chezmoi source | follows `main` | follows `stable` |

`gh` holds the account's GitHub login, which can write to every repository the
account can. So it is logged in only where the work needs it, like the keys.
A Mac that is not the primary machine needs it for one thing:
`certification/record.sh` pushes over https, with the login `gh` gave git.

topgrade runs the same either way. Its `gh` extensions step reports `SKIPPED`
where `gh` is logged out.

The new machine takes the role before the old one gives it up, so the keys can
be copied from one to the other.

**When a Mac takes the role:**

1. Copy the private key of each machine to `~/.ssh`, from the machine that has
   the role now or from 1Password. [Set up a client](#set-up-a-client) has the
   permissions and the passphrase rule, and they are the same for rama's and
   sophon's keys.
2. At its desktop, run `gh auth login`. Choose HTTPS, and let it authenticate
   git. An ssh session cannot do this, because it cannot write to the
   Keychain.
3. Make it the developing Mac: [Main and stable](#main-and-stable).
4. Set up the workspace there:
   [jcouball/dev-config](https://github.com/jcouball/dev-config#set-up-the-workspace).

**When a Mac gives the role up:**

1. Take the machines' keys away: `ssh-add -d` on each file at the desktop,
   then delete the files. [Remote access over SSH](#remote-access-over-ssh)
   says why the order matters. The certification VM's key,
   `id_ed25519_<mac>_certvm`, is not one of them and stays.
2. At its desktop, run `gh auth logout`, unless it will record certifications.
   It also removes the copy of the login it gave git. Check that it did:

   ```bash
   printf 'protocol=https\nhost=github.com\n\n' \
     | git credential-osxkeychain get | grep -c '^password='
   ```

   It prints `0` when the copy is gone. gh 2.106.0 removes it; older versions
   left it behind ([cli/cli#13111](https://github.com/cli/cli/issues/13111)).
   If it prints `1`, erase the copy: run the same `printf` into
   `git credential-osxkeychain erase`.
3. Go back to following: [Main and stable](#main-and-stable).

**Then say where the role went.** Each of the three READMEs names the primary
development machine, in this section and wherever it says "which is
Neuromancer". Change those. Then update the 1Password secure note "Lost or
stolen machine, and drive disposal", which lists what each machine holds.

### Change sshd's settings

Edit `sshd-mac.conf`, then `chezmoi apply`. Script 07 installs the file and
makes the checks above. `certification/verify.sh` makes the same checks, so
change the settings it expects in the same commit. An edit made directly in
`/etc/ssh/sshd_config.d/00-mac-dev-config.conf` lasts until the next apply
that runs the script.

### Turn Remote Login off

System Settings > General > Sharing > Remote Login. Script 07 runs only when
`sshd-mac.conf`, the key template, the account or the machine's name changes,
so it does not turn Remote Login back on at the next apply. `verify.sh` reports
it as a failure while it is off.

---

## Recreating this repo from scratch

This is needed only to recreate the repo. A rebuild of the machine is the three
commands at the top.

1. **Install Homebrew and chezmoi.**
   `/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"`,
   then `brew install chezmoi gh`, then `gh auth login`. Neither will be on
   `PATH` in an already-running shell, so start a new terminal.
2. **Create the repo.** `gh repo create jcouball/mac-dev-config --public`
3. **Initialise.** `chezmoi init jcouball/mac-dev-config`
4. **Set line endings before the first commit.** `chezmoi cd`, then write
   `.gitattributes` containing `* text=auto eol=lf`.
5. **Capture the package set.** `brew bundle dump --global --force`,
   then `chezmoi add ~/.Brewfile`.
6. **Capture the runtimes.** `chezmoi add ~/.config/mise/config.toml`
7. **Add configs.** `chezmoi add ~/.zshrc ~/.zprofile ~/.zshenv ~/.gitconfig` …
8. **Add `.chezmoiignore`** before anything non-dot-prefixed exists in the source
   root, or you will deploy this README to your home directory.
9. **Review, then apply.** `chezmoi diff`, then `chezmoi apply -v`
10. **Push.** `chezmoi cd; git add -A; git commit; git push -u origin main`
11. **Certify.** Build the base VM and run `./certification/certify.sh`. Until
    that passes, the repo is a backup, not a rebuild.

---

## How often to run what

| When | Command | Why |
| --- | --- | --- |
| Immediately after editing any config by hand | `chezmoi re-add` | The one habit that makes this work. Skip it once and the repo no longer matches the machine. |
| Immediately after `brew install` / `uninstall` | `brew bundle dump --global --force` | Install, then re-snapshot. Commit both together. |
| Weekly | `topgrade` | Sweeps Homebrew, App Store, macOS, VS Code, gh extensions, and pulls this repo. |
| Weekly, before topgrade | `chezmoi status` | Catches files changed on disk that never made it back. |
| Monthly | `./certification/verify.sh` | The stronger audit. It proves the machine still matches the repo in outcome, not only in file contents. |
| Per project | `mise install` | Runtimes are project-scoped. Never on a schedule. |
| When `main` has something to put on the Macs | `./certification/certify.sh` | See [Re-certify the rebuild](#re-certify-the-rebuild). |
| After a certified run, with its commit applied on the developing Mac | `./certification/record.sh` | Tags the commit with the result and moves `stable` to it. See [Record a run and move stable](#record-a-run-and-move-stable). |
| After `stable` moves, on each Mac that follows it | `chezmoi update` | Brings in the newly certified commits. |

---

## Ownership decisions

### Runtimes belong to mise, applications belong to Homebrew

The line is version sensitivity. If a project can break because a tool moved
from 4.0.6 to 4.0.7, mise owns it and it is pinned in its config. If it
cannot, as with `ripgrep` and Chrome, Homebrew owns it and topgrade may
sweep it forward without asking.

Command-line tools follow the same line. shellcheck, lychee and arbitre come
from Homebrew, where the newest release is what the static check runs, even
though rama and sophon get them from mise. Ubuntu's packages lag and Windows has
no Homebrew. A project that needs a particular version of a tool pins it in its
own `mise.toml`, and mise installs it for that project.

The one place this gets subtle is Node. `.Brewfile` declares
`brew "node", link: false`. Some formulae depend on a Node being present, so it
is installed, but leaving it unlinked keeps it off `PATH` where it would shadow
the mise-managed version. **If `brew bundle check` ever reports "node needs to
be unlinked", that shadowing has come back.** `brew unlink node` fixes it.

### VS Code extensions are in the Brewfile and in Settings Sync

Homebrew's Brewfile records extensions as `vscode` lines, so they are part of
the same snapshot as everything else and a rebuild reproduces them before
anyone signs in to VS Code. Settings Sync is on as well, on all four machines,
and it carries extensions along with the settings. Read on 2026-12-05, each
machine had the same 49 extensions, the ones the Brewfile lists.

The two can disagree, and the Brewfile is where a disagreement is settled.
Settings Sync spreads an install to the other machines before the Brewfile has
its line, and `verify.sh` warns about that. An extension uninstalled while its
line is still in the Brewfile is installed again by the next `brew bundle`.
[Install a VS Code extension](#install-a-vs-code-extension) has the steps for
both.

Turning extension sync off and dropping the `vscode` lines were the other
choices. Neither was taken, because running both had produced no drift.

### `mas` for App Store apps, accepting that it cannot be certified

The 14 App Store apps are declared in `.Brewfile` like everything else, which
keeps one manifest rather than two. The price is that they are the only part of
a rebuild a VM cannot prove. See
[What certification cannot cover](#what-certification-cannot-cover).

---

## Static check

Every pull request to `main` has to pass a check that GitHub Actions runs on a
macOS runner. The `main` ruleset requires the job named "Static check". It
reads the repository and applies nothing, and it knows nothing about what any
script does.

The branch also has to be up to date with `main`. When `main` has moved since
the check ran, GitHub asks for the branch to be updated, and the check runs
again on the result.

| Step | What it looks at | What fails it |
| --- | --- | --- |
| render | every `*.tmpl`, with `chezmoi execute-template`, once as `neuromancer` and once as `cortex` | a template that does not render |
| bash -n | every shell script, the rendered ones included: `*.sh`, and a file whose first line names `sh` or `bash`; and bash's startup files, `dot_bashrc` and the like | a syntax error |
| zsh -n | every zsh file: `*.zsh`, a file whose first line names `zsh`, and zsh's startup files, `dot_zshrc` and the like | a syntax error |
| shellcheck | the same files | any finding, notes included |
| validate | every `*.toml`, `*.json`, `*.yml` and `*.yaml`, the rendered ones included, by having chezmoi read it | a file that does not parse |
| brew | `dot_Brewfile`, with `brew bundle list`, which installs nothing | a line Homebrew cannot read |
| links | every `*.md`, with [lychee](https://lychee.cli.rs), as `.lychee.toml` says | a link to a file that is not in the repo, or to a heading its file does not have |
| markdown | every `*.md` but the agent files, with [markdownlint](https://github.com/DavidAnson/markdownlint), as `.markdownlint.yml` says | any finding: a line over 90 characters outside a table or a code block, a code block with no language, a heading level skipped, and the rest of its rules |

Run it on a Mac before pushing, from the checkout being changed:

```bash
./.github/static-check.sh
```

It needs git, chezmoi, shellcheck, zsh, brew, lychee and markdownlint on the
`PATH` and stops if one is missing, so that a local run and the pull request's
run check the same things. `.Brewfile` has git, chezmoi, shellcheck, lychee and
markdownlint (as `markdownlint-cli`), and zsh is macOS's own.
Rendering reads the machine it runs on. A template may call a program, as
`.chezmoi.toml.tmpl` calls `scutil` and script 06's calls `stat`. That is why
the runner is a Mac.

Every template is rendered twice because `private_authorized_keys.tmpl` has a
branch for each Mac. Its third branch, for the user `certuser`, is rendered
only by a certification run.

An exception to a shellcheck finding is a `# shellcheck` comment beside the
line, with its reason, as `certification/verify.sh` has.

The markdown step leaves out the agent files: any `CLAUDE.md`, and everything
under `dot_claude`. They are copied between the config repos or written by a
tool, and their layout is not this repo's to change. Their links are still
checked.

The same job then runs `certification/certify.tests.sh`, the tests of
`certify.sh`. They cover the options it refuses and the checks it makes before
it boots or changes a VM, with stand-ins for tart and a temporary repository in
place of GitHub. They need no tart, VM or network, so they run on any Mac:

```bash
./certification/certify.tests.sh
```

**It does not replace the certification.** A passing check says the files are
well formed. It does not say a rebuild works, because it applies nothing, and a
GitHub runner is not a clean Mac.
[Re-certify the rebuild](#re-certify-the-rebuild) says what needs a run before
it reaches `stable`, and a change that passes here needs it as before.

**It does not replace testing the change either.** What it cannot find:

- **Anything that is only wrong when it runs.**
- **A package in `.Brewfile` that does not exist.** Homebrew reads the file
  here and looks nothing up.
- **Anything but a syntax error in a zsh file or a startup file.** Those get
  `zsh -n` or `bash -n` and no lint, because shellcheck does not read zsh, and
  a startup file has no first line to say which shell to lint it for.
- **A broken link to another repo or to a web page.** The links step follows
  no web address, so a heading renamed in ubuntu-dev-config can still break a
  link from this README.

**The pieces.** `.github/static-check.sh` is the check.
`.github/workflows/continuous_integration.yml` gets the newest release of
chezmoi, of shellcheck and of markdownlint, and lychee v0.24.2, and runs it, on pull
requests to `main` and by hand
(`gh workflow run "Continuous Integration" --ref <branch>`).
`.github/static-check.tests.sh` shows that each kind of mistake above makes
the check fail. `.lychee.toml` and `.markdownlint.yml` hold the settings of
the two Markdown steps. chezmoi does not apply a file or a directory in the
source whose name begins with a dot, so none of these reaches a Mac's home
directory.

---

## Certification

A clean `chezmoi diff` proves the repo describes this machine. It says nothing
about whether the repo can produce one. So the rebuild is run against a
throwaway macOS VM, as a user who is not `james`.

[Re-certify the rebuild](#re-certify-the-rebuild) says how to run one,
[The certified run](#the-certified-run) how the result is recorded, and
[The base image](#the-base-image) how to make the VM a run starts from.

The first certification took six runs. One repo defect was found by the very
first bootstrap that
executed; three more were found once it got further; and four were defects in
the harness itself, which is its own lesson. The table below is the whole
inventory.

### What a clean machine found

Every one of these was invisible on Neuromancer, and all of them sat in the
recovery path you would only exercise under pressure.

| Defect | Why the live machine masked it |
| --- | --- |
| **Parallel `brew bundle` installs raced each other**, failing with `ENOTEMPTY: directory not empty`, because an extension pack and its own members were unpacking into the same directory at once | one machine, installed once, over years; a rebuild does every package at speed and in parallel |
| **One failing cask aborted the entire rebuild.** Zoom's installer fails inside a VM; `brew bundle` exited non-zero, script 02 died under `set -e`, chezmoi stopped the apply, and scripts 03, 04 and 05 never ran, which left a machine with every application and no runtimes at all | on a real Mac every package installs, so the abort path was never taken |
| `pgrep oahd` reported a working Rosetta as "not installed" | the daemon runs only while something is being translated, and the live Mac is always translating something |
| **The asdf scripts ran before `~/.tool-versions` existed, installed nothing, and exited zero** | `run_once_` had already fired once, years ago, on a machine where the file happened to exist, so it could never run again, and never fail again |
| Both asdf scripts sourced `$(brew --prefix asdf)/libexec/asdf.sh`, which asdf 0.16 deleted | asdf was already on `PATH`, so the dead `source` line looked like it worked |
| `brew bundle` could never re-run, because `run_once_` meant a package added to `.Brewfile` was never installed | packages were added by hand at the same time, so the repo and the machine agreed by coincidence |
| `softwareupdate --install-rosetta` stopped on a licence prompt | Rosetta already installed, so the script exited early every time |
| `brew bundle` aborted entirely when the App Store was not signed in | always signed in |
| `README.md` was missing from `.chezmoiignore` and was deployed to `~/README.md` | harmless-looking, and invisible unless you list your home directory |
| `.gitconfig` hardcoded `excludesfile = /Users/james/...` | correct for exactly one user, the one who never noticed |
| `JAVA_HOME` pointed at a GraalVM install that no longer existed | nothing in daily use read it, so a dead path survived for years |
| `xcrun --show-sdk-path` and the powerlevel10k `source` were unguarded | both dependencies were long since installed |
| `.profile` sourced `~/.cargo/env` unguarded | Rust was installed before that file was ever read on a cold machine |
| `provision.sh` (since removed) appended `brew shellenv` to `~/.zprofile`, which chezmoi then overwrote | the line was already in `dot_zprofile`, so the wrong code produced the right result |
| `provision.sh` (since removed) skipped the apply entirely if `~/.local/share/chezmoi` existed | a second run was never needed, because the first had never failed |
| `wait_for_icloud_login` looped forever with no timeout | a human was always sitting there to sign in |
| `provision.sh --unattended` (since removed) refused to start on a correctly configured machine, because it probed with `sudo -n -v` | never run unattended; interactively `sudo -v` is correct, and the difference only shows up under NOPASSWD, where there is no credential to cache |
| **`graalvm/tap` could not be tapped at all**: current Homebrew rejects it with "invalid syntax in tap!", and `brew bundle check` failed on it. Nothing in `.Brewfile` came from it | the tap was cloned years ago, and Homebrew does not re-validate a tap that is already there |
| tart's formula in the abandoned `cirruslabs/cli` tap stopped loading on current Homebrew, so `brew bundle dump` silently dropped tart from `.Brewfile`. Tart now comes from `openai/tools` | tart was still installed and still ran; only the dump's diff showed the missing line |

### The one that justifies the exercise

This was found when asdf managed the runtimes and read `~/.tool-versions`. mise
has replaced it, and the same trap is there for its config file.

The asdf install script had no `after_` attribute, and the fault was not
theoretical. It **ran before chezmoi had written `~/.tool-versions`**.
`.chezmoiscripts/` sorts before `.tool-versions`, as it does before the mise
config. The table in [Repository layout](#two-path-traps) shows the order, and a
controlled apply confirms it.

So on a clean machine, `asdf install` read no configuration, found nothing to
install, and exited zero.

The run would finish clean, with no error, no warning and no missing step. The
machine would have had no Ruby, no Node, no Go, no Python and no Rust,
discovered whenever you next tried to work. Every other defect in the table
announces itself. This one reported success.

It was invisible here for an ordinary reason. `run_once_` meant it had
executed exactly once, long ago, on a machine where `~/.tool-versions` already
happened to exist. It could never run again, so it could never fail again.

There are two fixes, because one is not enough. The `after_` attribute makes
the ordering correct. The check at the bottom of script 04 makes it provable.
It asks mise what is missing and fails if any declared tool is, so the
script can no longer report success without having done anything. This is also
why `certify.sh` runs `verify.sh` even when the bootstrap exits non-zero, and
why `verify.sh` checks that `ruby` resolves to a mise shim and not only that
mise is installed.

### The raw CDN serves stale scripts

`raw.githubusercontent.com` caches for around five minutes. When the bootstrap
was a `provision.sh` hosted here, pushing a fix and re-running certification
immediately meant the VM fetched the previous version, so the run failed
for the reason just eliminated, with a bootstrap log byte-identical to the
one before it. That reads as "the fix did not work" rather than "the fix was not
there", and it cost a full cycle.

The workaround was to fetch by commit SHA, which is immutable. The actual fix
was to stop hosting a bootstrap script at all, because `chezmoi init` clones
over git, which has no cache. See
[Why three commands and not one](#why-three-commands-and-not-one).

### The harness fell for it too

This is worth recording, because it is the same defect in a different program.

The first complete run printed **✅ CERTIFIED** against a VM with no Homebrew,
no chezmoi and not one managed file. `certify.sh` had piped `verify.sh` into
`bash -s` over SSH, which makes stdin the script itself, so the first check
that read stdin (`script`, used to get a pty for the interactive-shell test)
consumed the rest of the file. bash hit EOF partway through, exited 0 because
the last command it had managed to run succeeded, and ssh reported success. The
harness believed it.

That is the failure the asdf script had, a zero exit from a program that never
did the work. It was written into this repo by someone who had spent the day
documenting that hazard.

There are two fixes, because one is never enough for this class of bug.
`verify.sh` is now copied to the guest and run as a file, so nothing can consume
it. And it prints `VERIFY-COMPLETE` as the last thing it does, which
`certify.sh` requires, so a run that dies partway through can no longer be
mistaken for a clean one. **A zero exit is
not evidence; positive proof of completion is.**

### What is not deterministic

A certified run proves the procedure works. It does not promise the next
rebuild produces the same machine, for the reasons below.

**Almost nothing is version-pinned.** One entry in `.Brewfile` carries a version
in the formula name, `openssl@3`, and that is all. The others install
whatever is current on the day. Only the runtimes in the mise config are pinned
exactly, which is the point, because versions matter for the runtimes a project
builds against, and not for `ripgrep`. A rebuild next month gives a working
machine with different bytes, and that is the intended trade.

**Parallel installs race, and which ones race is luck.** The first certified
runs each had first-pass failures, and almost entirely different sets:

| Run | Failed the parallel pass |
| --- | --- |
| `4a2974c` | `postgresql@17`, `shellcheck`, `tyriar.sort-lines`, `usernamehw.errorlens`, `vscjava.vscode-java-test` |
| `6ed8da6` | `postgresql@17`, `shellcheck`, `@github/copilot`, `ms-vscode-remote.remote-containers`, `ms-vscode.extension-test-runner` |
| `0b6a6b3` | `postgresql@17`, `@github/copilot`, `ms-vscode.remote-server` |

In the first two runs every entry except `postgresql@17` installed cleanly on
the serial retry; what the third run's retry did was not recorded.
`postgresql@17` is the structural VM limitation, not a race. The retry turns a
random failure into a random slowdown; it does not make the first pass
deterministic, and two collisions on the same entry in a row remain possible.

`shellcheck` appears in the first two. It is a plain formula with no extension pack
involved, which is the clearest evidence that packs are not the cause and
removing them would not have helped.

**The network is a dependency.** Homebrew's installer, the git clone, every
package download and every runtime mise fetches all have to succeed. Only
`brew bundle` retries. mise itself is whatever version Homebrew has that day, so
how a runtime gets installed can change between runs.

**`--from-ipsw=latest` moves.** The base image is fixed once built, because it
is never booted and automatic updates are declined, but rebuilding it later
gets a different macOS. Record which IPSW a base image was built from if that
matters.

What is deterministic, and deliberately so, is script ordering (explicit
`after_`, not luck), the base image itself, and chezmoi's script state (every
run is a fresh clone).

The practical consequence is that **certification has a shelf life.** It says
the procedure worked against the world as it was that day. That is why
re-certification is triggered by changes to the bootstrap path and by a major
macOS upgrade, which changes what the procedure runs against while the repo
stays the same.

### What certification cannot cover

**The Mac App Store cannot be signed into inside a VM.** This is a restriction
in Apple's Virtualization framework, not a limitation of the tooling, and it
applies to every virtualization product on Apple Silicon. Apple Account and
iCloud sign-in do work, provided host and guest both run macOS 15 or later.

So the 14 `mas` entries in `.Brewfile` are excluded from certification, via
`HOMEBREW_BUNDLE_MAS_SKIP`, whose ids `verify.sh` derives from `.Brewfile`
itself so there is no second list to drift. `verify.sh` reports them as
`SKIP` rather than silently passing over them. **They must be checked on real
hardware.**

Two more entries turned out to be structurally impossible in a VM, and are
named individually in `verify.sh`, because an exception you cannot enumerate
is indistinguishable from a bug you have stopped noticing:

| Entry | Why a VM cannot do it |
| --- | --- |
| **zoom** | The installer package's postinstall scripts fail. `installer` reports "An error occurred while running scripts from the package". It installs fine on real hardware. |
| **tart** | A VM cannot create VMs, because Apple Silicon has no nested virtualization. The install also logs errors over ssh, described below. It installs and runs on real hardware. |

Zoom hangs before it fails. The postinstall script launches `ZoomUpdater`,
which waits on a GUI session that will never appear, so `installer` sits at 0%
CPU for minutes with no output before erroring. `certify.sh` skips it with
`HOMEBREW_BUNDLE_CASK_SKIP=zoom` to save that time. `verify.sh` still lists it
as unverified, so it cannot be forgotten.

tart installs in the VM, but with errors nobody can act on. After unpacking
the formula, Homebrew changes the mode of the binary inside the signed
`tart.app`. macOS requires the App Management permission to change another
developer's app bundle, and refuses the request in an ssh session, which has
no desktop to show the prompt on. Homebrew prints `Pathname#chmod: Operation
not permitted` and "Failed to fix install linkage" and carries on. A run was
certified with those lines in its log every time. `certify.sh` now skips the
formula with `HOMEBREW_BUNDLE_BREW_SKIP=openai/tools/tart`, so that an error
in the log is one to read. The skip takes the full name as `.Brewfile` writes
it: `tart` alone skips nothing. `softnet`, which only tart depends on, stops
installing with it. `verify.sh` lists tart as unverified beside Zoom.

**The VM never turns Remote Login on.** `certify.sh` drives the VM over ssh, so
the base image has Remote Login on before the apply starts, and script 07
finds it on and skips that step. The run does prove the rest: the drop-in is
installed while the run is logged in, the key file is replaced by the
template's, and every connection `certify.sh` opens after the apply goes
through the new settings. Turning Remote Login on from off, without Full Disk
Access, is proved only by the first apply on a real Mac.

**Certification cannot see upgrade paths at all.** Every run starts from a
pristine image, so it only ever exercises a fresh install. A defect that only
affects a machine moving from an older state is invisible to it, by
construction and not by oversight.

That is not hypothetical. Adding `.chezmoi.toml.tmpl` introduced a
`computerName` key, and script 00 read it directly. On a fresh machine
`chezmoi init` always writes that key, so six certification runs passed. On this
Mac, whose chezmoi config predated the template, the key did not exist, and
chezmoi renders with `missingkey=error`, so the script did not skip. It failed
to render and stopped the whole apply. The script now uses `hasKey` and does
nothing when the key is missing.

The general rule is that **a from-scratch certification says nothing about
migration.** Anything that reads state written by an earlier version of this
repo needs testing on a machine that has that state, which means this one. Run
`./certification/verify.sh` here after pulling, not only in the VM.

Beyond that, anything hardware-bound (Touch ID, the printer utility) and any
cask whose installer wants a system extension may behave differently in a VM
than on real hardware. Certification proves the procedure, not every detail of
the result.

---

## Secrets

This repo is **public**. A value committed and deleted in the next commit is
still in the history, in every clone, and in GitHub's API. Rotation is the only
remedy.

| Situation | Mechanism |
| --- | --- |
| Mostly-public file, one secret field | **1Password at render time.** The template holds a reference; the value is fetched on apply. `{{ onepasswordRead "op://Private/npm/token" }}` |
| Whole file is secret | **age encryption.** `chezmoi add --encrypt ~/.gem/credentials` |
| SSH private keys, signing keys | **Don't manage it at all.** Encryption reduces exposure; it does not make a public repo an appropriate home for a private key. Provision by hand, per machine. |

`private_dot_ssh/private_config` is managed and public, because it is only the
SSH config. `private_dot_ssh/private_authorized_keys.tmpl` holds public keys,
which are safe to publish. The private keys (`id_ed25519_cortex` and the
others) are deliberately not in this repo, and `dot_gitignore` blocks
`.ssh/id_*` and `.ssh/*.pub` from ever being committed by accident.

For every host, the config forwards no agent and sets `StrictHostKeyChecking
accept-new`. A host seen for the first time is added to `known_hosts` without
a question, and a host whose key has changed is refused. When a machine has
been rebuilt its key is new, and ssh stops with "REMOTE HOST IDENTIFICATION
HAS CHANGED". Having confirmed the rebuild is the reason, remove the old key
with `ssh-keygen -R <name>` and connect again.

### The bootstrap ordering problem

1Password templates create an ordering problem. `chezmoi apply` needs `op`, but
`op` arrives via the Brewfile, which is the apply. The `op` CLI is also a
separate package from the desktop app and needs CLI integration enabled there
before it will unlock. A rebuild using secret templates is three steps:

```bash
brew install --cask 1password 1password-cli
op signin
chezmoi init --apply --branch stable jcouball/mac-dev-config
```

Weigh that against keeping secret-bearing files out entirely, which leaves
the bootstrap as it is.

### If something leaks

**Rotate first, clean up second.** Public repositories are scraped continuously
and automatically; assume any committed credential was harvested within minutes.
`git filter-repo` and a force-push are housekeeping, not remediation, and doing
them first wastes the window in which rotation matters. GitHub also retains
unreachable objects, so the old commit may remain fetchable by SHA afterwards.

### If a machine is lost or stolen

The steps for a lost or stolen machine, and for a drive or a machine that
leaves the house for repair, sale or recycling, are in the 1Password secure
note "Lost or stolen machine, and drive disposal". They are not here because
this repo is public.

---

## Deliberately not managed

- **Secrets and keys.** 1Password holds them, and nothing in this repo reads
  it: the keys are made or copied by hand. [Secrets](#secrets) says how a
  secret would be handled if a file needed one.
- **VS Code settings** (as opposed to the extension list). Settings Sync owns
  those. The Brewfile declares which extensions are installed, and Settings
  Sync carries them as well: see
  [VS Code extensions are in the Brewfile and in Settings Sync](#vs-code-extensions-are-in-the-brewfile-and-in-settings-sync).
- **macOS system preferences.** There is no `defaults write` bank here. They are
  reproducible in principle and miserable in practice: undocumented keys, values
  that change between releases, and settings that need a logout to take effect.
  The computer name is one exception, because a rebuild must not silently
  answer to the wrong hostname. Remote Login is the other, because the other
  machines drive this one over ssh.
- **Per-project dependencies.** Gemfiles, `package.json`, project-level
  `mise.toml` and `.tool-versions`. These belong to their repos.
- **App Store app data.** The apps are declared; their contents are not.
- **Signing in to Tailscale.** It needs a person and a browser. The repo
  installs the right variant and starts the daemon.
  [Tailscale](#tailscale) has the by-hand part.

---

## Small gotchas

- **`brew bundle check` reports outdated packages as unsatisfied.** Set
  `HOMEBREW_BUNDLE_NO_UPGRADE=1` when you want to know what is missing and not
  what is only out of date. `verify.sh` does this, or the missing entries are
  lost in a list of packages that only want upgrading.
- **Script 06 runs only when Power Protect's state changes.** If it skips
  taking ownership of `powerProtect.scpt` because sudo was not available, it
  warns once and does not try again on the next apply. To make it run again,
  clear its record and re-apply:

  ```bash
  chezmoi state delete --bucket=entryState \
    --key="$HOME/.chezmoiscripts/06_install_amphetamine_power_protect.sh"
  sudo -v && chezmoi apply
  ```

  Do not delete the whole `entryState` bucket for this, because that reruns
  every `run_onchange_` script, `brew bundle` included.

  Setting Power Protect's sudoers file to mode 440 is the exception. While
  that file has another mode, script 06 runs on every apply, so `sudo -v &&
  chezmoi apply` is enough.
- **A command-line tool that comes as a cask is killed in an ssh session
  until its flag is cleared.** Homebrew quarantines every cask it installs,
  arbitre and goreleaser among them, on every install and upgrade, and it
  removed `--no-quarantine` in version 6. Before the first
  run macOS asks at the desktop, naming the tool. For goreleaser the dialog
  reads "goreleaser is an app downloaded from the Internet. Are you sure you
  want to open it?" The dialog for arbitre is the same under its own name. A
  run over ssh has no desktop to ask at, so it exits 137, and the kernel logs
  "ASP: Security policy would not allow process".
  `~/.local/bin/clear-cask-tool-quarantine` removes the
  flag, but only from a file under Homebrew's Caskroom whose code signature
  verifies and whose signing team is the one the script names for that tool.
  Script 02 runs it after `brew bundle`, and a `post_commands` entry in
  `topgrade.toml` runs it after each topgrade run. `verify.sh` warns if either
  tool is still flagged. After any other install or upgrade (`brew upgrade
  --cask`, `brew reinstall --cask`, or a topgrade run interrupted before its
  post commands), run it by hand. A new tool of this kind needs a line in the
  script's list, with its signing team from
  `codesign --display --verbose=2 <file>`. The go-task cask clears its own
  flag, so `task` needs none.
- **Sign in to iCloud and the App Store separately.** They are different
  sign-ins, and only the second one satisfies `mas`.
- **`brew bundle dump` rewrites the whole file.** Re-add it to chezmoi in the
  same sitting, or the next `chezmoi apply` will quietly put the old one back.
- **VS Code extension packs are always double-declared, and can race.** A pack
  installs its members, `brew bundle dump` records everything installed, so the
  pack and each member end up in `.Brewfile`. `brew bundle` then installs in
  parallel and two processes can unpack the same extension into the same
  directory, failing with `ENOTEMPTY: directory not empty`. This is structural,
  not a mistake to be tidied away, because `vscjava.vscode-java-pack` declares
  six of its own members, and all six are wanted. Script 02 retries once with
  `HOMEBREW_BUNDLE_JOBS=1`, which cannot collide.
- **Uninstalling a pack uninstalls its members too.** Removing
  `vscode-remote-extensionpack` also removed `remote-containers` and
  `remote-server`, which had to be reinstalled. Check `code --list-extensions`
  after removing any pack.
- **`brew bundle` upgrades by default**, which is why script 02 exports
  `HOMEBREW_BUNDLE_NO_UPGRADE=1`. Without it, a one-line Brewfile edit turned
  `chezmoi apply` into a bulk upgrade of every outdated package. There were 19
  on the run that caught this, Docker Desktop and Chrome among them, while they
  were running. Installing what is declared is layer 1's job; upgrading is
  layer 5's. `topgrade` is how you ask for the second one.
- **`brew bundle dump` leaves out Go, Cargo and npm packages**, because
  `~/.homebrew/brew.env` sets `HOMEBREW_BUNDLE_DUMP_NO_GO`, `_NO_CARGO` and
  `_NO_NPM`. Those belong to layer 4. Without the settings a dump records the
  `go` and `gofmt` commands themselves as Go packages, because mise sets `GOBIN`
  to the directory they are in, and asking `cargo` makes mise check Rust again,
  which takes about ten seconds. Under asdf the dump failed outright: Homebrew
  runs those tools with a scrubbed `PATH`, and an asdf shim could not find
  `asdf` there.
- **Three provisioning scripts need sudo:** 00 (computer name), 05 (linking
  openjdk) and 06 (Power Protect's script). **Never run
  `sudo chezmoi apply`.** The scripts call `sudo` themselves for the one command
  that needs it. Running chezmoi as root breaks the Brewfile step, because
  Homebrew refuses to run as root, and risks chezmoi writing root-owned files
  into your home directory. Scripts 00 and 02 refuse to start as root for that
  reason. The correct command caches the credential first:

  ```bash
  sudo -v && chezmoi apply -v
  ```

- **A failed script stays pending only if it exits non-zero.** Script 02
  deliberately does not. It reports a failing `brew bundle` and exits 0, so that
  one bad package cannot abort the whole apply. The cost is that chezmoi records
  it as done and will not retry until `.Brewfile` changes. That is the trade,
  and it is why `verify.sh` decides and `chezmoi status` does not. A clean
  status has already, once, covered a Brewfile step that never ran.

- **A changed `.chezmoi.toml.tmpl` needs `chezmoi init`, not `chezmoi apply`.**
  chezmoi says so itself, with "config file template has changed, run chezmoi
  init to regenerate config file", and until you do, any template reading a new
  key fails to render. `chezmoi init` re-prompts for anything unanswered and leaves
  the rest alone.
- **`chezmoi init` does not pull on an already-initialised machine.** Running
  `chezmoi init --apply <repo>` where `~/.local/share/chezmoi` already exists
  applies the checkout that is already there, so a fix you have just pushed is
  silently not used. It cost a whole diagnostic cycle, because the run behaved
  exactly as before while running the same code as before. Use `chezmoi
  update`, which pulls and then applies. A real rebuild is unaffected, because
  a fresh machine has no old checkout.
- **`chezmoi re-add` writes to the chezmoi source directory**, which is
  `~/.local/share/chezmoi`, not whatever clone of this repo you happen to be
  editing in. Keeping a second working copy (say `~/github/jcouball/`) means
  `re-add` silently updates the other one, and a `git diff` where you are
  standing shows nothing at all. `chezmoi cd` goes to the source directory, and
  is the reason every playbook above is written that way.
- **`--global` resolves to `~/.Brewfile` only by fallback.** Homebrew looks at
  `$HOMEBREW_BUNDLE_FILE_GLOBAL`, then `$XDG_CONFIG_HOME/homebrew/Brewfile` if
  `XDG_CONFIG_HOME` is set, then `~/.homebrew/Brewfile`, and only then
  `~/.Brewfile`. `~/.homebrew/` does exist here, because `dot_homebrew/brew.env`
  puts it there, so if a `Brewfile` ever lands in it, every `dump` in this
  README silently starts writing to a file chezmoi does not manage. `brew bundle
  list --global | head` tells you which file is really being read.
- **There are two possible `brew.env` locations and both exist here.** The
  managed one, `~/.homebrew/brew.env`, is live (`brew config` confirms
  `HOMEBREW_NO_ANALYTICS: set`). A stale, unmanaged `~/.config/homebrew/brew.env`
  also exists, setting `HOMEBREW_NO_ANALYTICS` and `HOMEBREW_REQUIRE_TAP_TRUST`;
  it is inert only because `XDG_CONFIG_HOME` is unset. Set that variable and
  Homebrew reads that file instead, and also looks for `trust.json` in
  `~/.config/homebrew/`, where there is none, so every third-party tap entry
  stops loading until it is trusted again.
- **Formulae, casks and commands from third-party taps must be trusted.**
  Homebrew refuses to load them otherwise. `brew trust <tap>` (or
  `--formula`/`--cask`/`--command <name>`) records trust in
  `~/.homebrew/trust.json`, which chezmoi does not manage; `brew bundle dump`
  copies it into `.Brewfile` as `trusted: true`, and `brew bundle` on a new
  machine trusts those entries again. So after `brew install <tap>/<name>`, run
  `brew trust` before the dump, or the Brewfile line will be written without
  trust and fail to load on the next machine.
- **A pty is required to test an interactive shell.** `zsh -ic exit` without one
  cannot enable job control, and powerlevel10k's gitstatus emits six lines of
  alarming, meaningless output. `script -q /dev/null zsh -ic exit`
  gives it a pty and the noise disappears.
- **`chezmoi status` compares file contents only.** It reports a clean machine even
  when no Ruby is installed. `./certification/verify.sh` is the
  one that looks at outcomes.
