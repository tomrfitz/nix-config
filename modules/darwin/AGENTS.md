# AGENTS.md — modules/darwin

How the Macs limit their charge and how the headless `lenis` runs
and is reached.
Repo-wide rules are in the root `AGENTS.md`.

## Charge limiters

`fortis` uses BatFi (cask), which needs a GUI session.
A Mac that lists `modules/darwin/system/batt.nix` in `flake.nix`
(`lenis`, headless) runs [batt](https://github.com/charlie0129/batt) instead,
and `homebrew.nix` drops BatFi there. batt is a Homebrew formula
(not in nixpkgs, checked 2026-11-10);
nix-darwin runs its daemon
(`org.nixos.batt`, log `/var/log/batt.log`)
in place of the formula's `sudo brew services start batt`.
Never start both.

- The limit is `settings.limit` in `batt.nix`.
  Every daemon start writes it over `/etc/batt.json`,
  so `batt limit N` and `batt disable --for=1d` last
  until the next start. batt's own default is 80%.
- A brew upgrade leaves the old daemon running until a restart
  or `sudo launchctl kickstart -k system/org.nixos.batt`.
- On a first switch launchd loads the daemon before brew installs batt;
  the start script polls for the binary
  (`wait4path` rechecks only when the mount table changes,
  so it never saw the install and the daemon hung on lenis, 2026-11-10).
- batt's docs say to turn off Optimized Battery Charging in System Settings.
- macOS 27 needs batt 0.9 or later,
  which sets the limit through macOS's own charge limit (upper limit only).
  0.8.0 starts, reports `Control mode: unsupported` and limits nothing.
  After a daemon start macOS takes about a minute to apply the target; above it,
  the Mac drains the battery to the target while plugged in.

## Headless Macs

`lenis` is always on and driven from `fortis`
(Rex, SSH, Screen Sharing), with its lid open and the display asleep.
It lists `modules/darwin/system/headless.nix`
and `modules/darwin/home/headless.nix` in `flake.nix`:

- It installs four casks
  (1Password, ChatGPT, Claude and RustDesk; `homebrew.casks` in `headless.nix`),
  no App Store apps, no window manager and none of `desktop.nix`
  (Zed, Zen, Ghostty, Zotero and its MCP server, GUI apps, fonts):
  it keeps only what it uses without a screen,
  and an app comes back by being named there, when missed.
  `EDITOR` is `emacsclient -t`.
- It never sleeps and restarts after a freeze.
  `power.sleep.computer` runs `systemsetup`,
  which left the battery profile at one minute,
  so `headless.nix` also runs `pmset -a sleep 0`:
  lenis idle-slept during a power interruption and then stayed asleep on AC,
  surfacing only in background wakes, until something declared user activity
  (2026-11-11; `caffeinate -u -t 20` over SSH during one of those wakes gave the
  full wake, as a keypress would).
  Without AC it now runs until the battery is empty.
  This MacBook has no restart-after-power-failure setting
  (`pmset -g cap` lists no `autorestart`);
  an Apple silicon laptop starts when power is connected.
- sudo on lenis needs the user, and inside a Rex shell it hangs for good:
  don't run it there.
  Two commands need no password:
  `sudo launchctl kickstart system/org.nixos.auto-rebuild`
  (a switch from remote `main`, as at 06:30)
  and `sudo launchctl kickstart -k system/org.nixos.batt`.
- Tailscale is nixpkgs' `tailscaled` as a root daemon (`services.tailscale`),
  not the app, which
  [runs only after a login](https://tailscale.com/kb/1065/macos-variants).
  It can't use exit nodes and has no GUI;
  nix-darwin points `ts.net` lookups at MagicDNS (`/etc/resolver/ts.net`).
  Rex keeps its own tailnet node (`<host>-rex`), separate from both.
- GitHub and commit signing use lenis's own key
  (`modules/darwin/home/headless.nix`, listed in `flake.nix`):
  behind a locked screen 1Password's agent refuses to sign.
  Every other ssh destination still goes through 1Password.
- It has `~/Documents/notes` through iCloud and `$NOTES`,
  but not the notes repo step or the `notes-sync` agent
  (`modules/darwin/home/headless.nix` turns both off):
  from the 06:30 daemon, git's first read under `~/Documents` waited on macOS's
  Documents-folder prompt and hung the switch for 13 hours (2026-11-11).
  Activation that runs unattended must stay out of `~/Documents`,
  `~/Desktop` and `~/Downloads`.
- It leaves out `modules/darwin/home/file-handlers.nix`
  and the Rex Open helper app that module points file types at:
  nobody opens files on its screen, and `duti -s` hung there,
  probably on macOS's prompt to confirm the change
  (it blocked the 06:30 switch for 17 days, 2026-12).
- A launchd agent locks the screen at login (`lock-at-login`).
- Set by hand, since nix-darwin can't: Screen Sharing,
  Rex as a login item and Optimized Battery Charging off.
  `lenis` and Rex's node `lenis-rex` are tagged nodes on the tailnet.

sshd takes keys only on every Mac (`security.nix`);
the key is the one in `flake.nix`, served from `/etc/ssh`.
The application firewall lets sshd through.
Between the Macs Tailscale relays, which is too slow for Screen Sharing:
use `vnc://lenis.local` when both are on the same LAN.
