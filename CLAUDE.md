<!-- jcouball-github guardrails: begin sha256:f3d2a6edbe01 -->
Never commit or push to `main` or `master`. Create a topic branch
first (`git switch -c <type>/<short-description>`) and open a pull
request instead.
<!-- jcouball-github guardrails: end -->

The README is the authority for everything here. It is long: go to the section
named.

A pull request does not need a certification run to merge. It needs review and
evidence that the change itself works: a script run against stand-ins, a test
of the logic, an apply in a scratch directory. Say in the pull request what was
done.

A pull request also has to pass the static check that GitHub Actions runs. Run
it first with `./.github/static-check.sh`. It shows that the files are well
formed, and the evidence above is still what shows that the change works.
"Static check" in the README says what it covers. The same job runs the tests
of `certify.sh`, `./certification/certify.tests.sh`: run them after changing
`certify.sh`, and add a case for a new option or a new check it makes before a
VM boots.

Certification comes after the merge. `main` is certified when there is
something on it that the Macs should get, and one run can cover several merged
changes. "Re-certify the rebuild" in the README says what needs a run before it
reaches `stable`, the branch a rebuild clones, and what does not. A change to
only the README, this file, `certify.sh`, `certify.tests.sh`, `record.sh`,
`prepare-base-vm.sh` or `.github` does not.

A branch run before the merge (`./certification/certify.sh --branch <branch>`)
is worth making for a new provisioning script or a change to the bootstrap
commands. Make it once, after review, on the commit that will merge.

Certify on Neuromancer, which has the base VM, from a clone at the commit being
certified. The Mac has to stay awake for the whole run, about ten minutes.
`certify.sh` sees to that itself, through an Amphetamine session it starts and
ends. If it stops because the lid is shut and sleep is not held off, tell the
owner what it printed: the fix is the owner's to make.

`certify.sh`, `verify.sh` and `record.sh` need no password and no terminal.
After a CERTIFIED run, apply the commit on Neuromancer as the next paragraph
says, then run `record.sh` from the clone the run was made in, because it reads
the newest log beside the script. Record a CERTIFIED run without asking, and tell
the owner afterwards. Never report a run that did not happen. Nothing but
`record.sh` pushes to `stable`.

`chezmoi update` asks for the sudo password when a script that needs root
runs, and asks before it overwrites a file that was changed on the Mac. Look
first: `chezmoi git -- pull`, then `chezmoi status --exclude=none`. Without the
option, status hides the scripts that run on every apply.

- **A letter in the first column** marks a file changed on the Mac since chezmoi
  last wrote it. Do not start, and never choose to overwrite it: tell the owner
  which file it is.
- **A script** counts if it uses `sudo`, so read each one listed. Two need more
  than that:
  - Script 09 is always listed, and uses `sudo` only on cortex, when the
    Tailscale daemon has to be installed or loaded again. Count it only when its
    own tests say so there.
  - Script 02 does not call `sudo`, but Homebrew does, for a cask that comes as
    a package and for an App Store app. When 02 is listed, see what it would
    install:
    `HOMEBREW_BUNDLE_NO_UPGRADE=1 brew-bundle-this-mac check --verbose --file="$(chezmoi source-path)/dot_Brewfile"`.
    Count it if that names an App Store app, or a cask for which
    `brew info --cask <cask>` lists a `(Pkg)` or cannot answer.

If no file and no script stands in the way, run `chezmoi apply`: `chezmoi update`
would pull again, and apply commits you have not read. If a script counts, do
not start: give the owner `sudo -v && chezmoi update` to run.

Neuromancer's chezmoi source follows `main` and cortex's follows `stable`, so a
merged change reaches cortex only after it is certified and recorded, and
`chezmoi update` runs there.

Every apply ends with a check that what `~/.Brewfile` declares is installed,
App Store apps aside. A missing entry fails the apply, and an extra tap, formula
or cask does not. So never leave something uninstalled that a Mac's
`~/.Brewfile` still declares. On Neuromancer, "Uninstall an application" in the
README does both together. On cortex, uninstall it only after the change has
come through `stable` and `chezmoi update` has run there.
