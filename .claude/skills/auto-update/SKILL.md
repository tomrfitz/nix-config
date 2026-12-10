---
name: auto-update
description: The lock-bump and auto-update pipeline's key files, how to check a run and how to diagnose a failure. Use when a host lags main, a bump PR or CI run fails, or before editing .github/workflows, scripts/auto-update.sh, scripts/build-uncached.sh, auto-update.nix or auto-rebuild.nix.
---

# Auto-update pipeline

The schedule is in the root `AGENTS.md` (Automation).

**Key files:**

- `.github/workflows/update-flake-lock.yml` — the bump PR
  (DeterminateSystems' action),
  opened as the `tomrfitz-lock-bump` GitHub App
  (variable `LOCK_BUMP_CLIENT_ID`, secret `LOCK_BUMP_PRIVATE_KEY`;
  contents and pull requests read/write, installed on this repo only).
  A PR opened with `GITHUB_TOKEN` would hold its runs
  until someone with write access clicked "Approve and run"
  (GitHub's rule for github-actions[bot] since 2026-06;
  the repo's first-time-contributor setting covers only forks)
- `.github/workflows/check.yml` + `scripts/build-uncached.sh` — the checks,
  the Cachix build (secret `CACHIX`, the cache's auth token,
  held by the `cachix` environment, which only pushes to main enter;
  a cold run takes ~20 min) and the bump PR's merge.
  Only allowlisted, free derivations get built:
  unfree vendor repackages must stay out of a public cache,
  and caching a download saves the Mac nothing.
  The script's unfree guard fails the darwin job, before building,
  when anything an allowlisted build would produce is unfree
  (the error names it; narrow the allowlist),
  or when evaluating with `allowUnfree = false` changes the system derivation.
  A merge made with `GITHUB_TOKEN` starts no push run on main,
  which the PR's run already covered
- `scripts/auto-update.sh` — trfwsl's pipeline
  (phases 0–4; it no longer bumps or pushes; its deploy key is read-only,
  re-added that way 2026-12-02)
- `modules/nixos/system/auto-update.nix` — systemd services/timers + msmtp
- `modules/darwin/system/auto-rebuild.nix` — root launchd daemon on each Mac
  (unattended; user sudo is Touch ID-only).
  Log: `/var/log/auto-rebuild.log`.
  It fires at 06:30 Mac-local time,
  or on the next wake if the Mac slept through it
  (a run lost to a shutdown is not retried;
  a run on an unchanged `main` makes no new generation).
  Its plist runs `/etc/auto-rebuild`, never a store path:
  activation unloads a daemon whose plist changed,
  which kills the switch running that activation,
  and the daemon is gone until an interactive switch
  (lenis, 2026-11-13, when a bump moved nh).
  After editing the daemon's `serviceConfig`, switch each Mac interactively.
  It has no Full Disk Access,
  so only interactive switches write the sandboxed apps' preferences
  (Safari, Mail; `settings.nix`), and the daemon logs a warning instead

**Manual trigger:** `sudo systemctl start auto-update` on trfwsl

**Check status:** `systemctl status auto-update.timer` /
`journalctl -u auto-update`;
`journalctl -u auto-update -o short-iso | grep '==>'` shows how far each run
got.
On the Mac, each run in `/var/log/auto-rebuild.log` starts with a dated `==>`
line, the log has ANSI codes (`sed 's/\x1b\[[0-9;]*m//g'`), and
`launchctl print system/org.nixos.auto-rebuild` counts runs since boot only
("Could not find service" means it is unloaded: see the plist note above).

**Diagnose a build failure from the Mac:**
`nix eval --raw --no-write-lock-file --override-input nixpkgs github:NixOS/nixpkgs/<rev> .#nixosConfigurations.trfwsl.config.system.build.toplevel.drvPath`,
then `nix-store -q --requisites <drv> | rg <name>`;
`nix path-info --store <cache-url> <outpath>` tells whether a cache has it.

**Failure notification:** email to `tomrfitz@gmail.com` via msmtp/Gmail relay
(sops secret `mail/app-pass`).
It needs trfwsl's network, which most failed runs lacked.
The lock itself is watched from GitHub's side:
`.github/workflows/auto-update-watchdog.yml` fails,
and GitHub mails whoever last edited its cron line,
once `flake.lock` has gone 10 days without changing on main
(the bump workflow failing, or its PRs left unmerged);
the SessionStart hook reports the same gap.
While the pipeline is off on purpose,
`gh workflow disable auto-update-watchdog.yml`
(re-enabling routes its mail to whoever re-enables it).

**A failing bump PR** (often a formatter bump, such as a new rumdl rule):
land the fix on `main`, then close and reopen the PR.
Re-running the failed check doesn't pick up the fix,
because a re-run tests the same merge commit as the original run.
Check's `notify` job comments on a failing bump PR and mentions `@tomrfitz`
(the bot triggers those runs, so GitHub's own failure mail reaches no one);
when a host lags `main`, check `gh pr list` and the PR's checks first.
