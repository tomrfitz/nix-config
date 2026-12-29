{
  config,
  lib,
  user,
  ...
}:
let
  # Every Mac installs this list except a headless one, which names its own
  # few casks (headless.nix). GlobalProtect and Honorlock have no cask and are
  # installed by hand.
  wanted =
    cask:
    let
      name = if lib.isString cask then cask else cask.name;
    in
    # batt.nix replaces BatFi
    !(name == "batfi" && config.launchd.daemons ? batt);
in
{
  # Homebrew itself, pinned by flake.lock: a fresh Mac gets it at the first
  # switch, and autoMigrate takes over an existing /opt/homebrew (it deletes
  # Homebrew's own git checkout and keeps what is installed). No taps are
  # declared, so casks come from Homebrew's API, which brew refreshes itself
  # and onActivation.autoUpdate refreshes during the switch. Pinning
  # homebrew/homebrew-core and homebrew/homebrew-cask as inputs (with
  # mutableTaps off, which also disables brew's auto-update) would pin casks
  # to the lock too, at the cost of fetching both large repos on every bump.
  nix-homebrew = {
    enable = true;
    inherit user;
    autoMigrate = true;
  };

  homebrew = {
    enable = true;
    # A switch installs and removes what the Brewfile lists but upgrades
    # nothing: some cask upgrades need sudo (WeChat's chgrp on its bundle),
    # which the unattended 06:30 switch cannot answer, and a failed upgrade
    # stops activation before home-manager. The interactive nr* aliases
    # (modules/shared/home/shell.nix) upgrade afterwards. autoUpdate stays on
    # so a newly listed cask installs at its latest version.
    onActivation.autoUpdate = true;
    onActivation.upgrade = false;
    onActivation.cleanup = "uninstall";
    # Stream brew's own output (downloads, installer steps); without it brew
    # bundle captures that and prints one line per package.
    onActivation.extraFlags = [ "--verbose" ];
    # Every cask is `greedy` in the Brewfile unless it opts out, so the
    # aliases' brew bundle also upgrades casks that update themselves. An
    # upgrade quits the running app and brew does not relaunch it; .pkg casks
    # ask for Touch ID.
    greedyCasks = true;
    # A cask from a third-party tap goes by its full name, user/tap/cask: brew
    # bundle then adds the tap and trusts only that cask. An entry in taps
    # would reach the headless Macs too. Tapping fails, and stops activation,
    # while /opt/homebrew/Library/Taps links into the store (TODO.md).

    brews = lib.filter wanted [
      "mole"
    ];

    casks = lib.filter wanted [
      # browsers
      # Only for Honorlock exams and Claude in Chrome, each in its own profile.
      # Cask, not nixpkgs: Chrome must update itself to stay within Honorlock's
      # minimum version.
      "google-chrome"
      "helium-browser"
      "orion" # Kagi's browser — paying member, keeping an eye on it
      "zen@twilight"

      # dev tools
      "ghostty"
      "xcodes-app"
      # Its upgrade step stops the Rex server, which ends every session, the one
      # running nrsr included; the app updates itself. A switch to a config
      # without this entry uninstalls Rex: push it before switching.
      {
        name = "rex-app@snapshot"; # the channel the app is set to
        greedy = false;
      }

      # agent apps on trial: casks for now, though nixpkgs has some of them
      "amp-app"
      "antigravity"
      "block-buzz" # Block's Buzz; the `buzz` cask is a transcription app
      "claude-duet"
      "cmux"
      "herdr-app"
      "opencode-desktop"
      "pi-roam"
      "stablyai/orca/orca" # in its vendor's tap only
      "t3-code"
      # Upgrading these two stops their daemons and the sessions they hold;
      # both update themselves.
      {
        name = "paseo";
        greedy = false;
      }
      {
        name = "stencil-tern"; # Tern
        greedy = false;
      }

      # communication
      "element"
      "signal"
      "wechat"
      "zoom"

      # productivity
      # Also the Codex app since OpenAI folded it in (codex-app is deprecated).
      # Cask, not nixpkgs: the nix build trails by months and can't self-update.
      "chatgpt"
      "claude"
      "google-gemini" # the Gemini Mac app; the `gemini` cask is MacPaw's cleaner
      # Microsoft AutoUpdate patches Office in place; a greedy upgrade would
      # reinstall the whole multi-GB .pkg for every version bump instead.
      {
        name = "microsoft-office";
        greedy = false;
      }

      # media
      "musicbrainz-picard"
      "plex"
      "plex-htpc" # sometimes the better ultrawide player

      # utilities
      "1password"
      "activitywatch"
      "karabiner-elements"
      "batfi"
      "daisydisk"
      "keyclu"
      "linearmouse"
      "lookaway"
      "maccy"
      "macs-fan-control"
      "macusb" # bootable USBs: Windows (splits install.wim), Linux, macOS
      "mullvad-vpn"
      # resolves cdn.mullvad.net where the local resolvers time out (a cask
      # that fails to download stops activation); see TODO.md
      "tailscale-app"
      "netnewswire"
      "ollama-app"
      "onyx" # the @beta cask requires macOS 27
      "pearcleaner"
      "pika"
      "shottr"
      "stats"
      "syntax-highlight"

      # editors / writing
      "zed"
      "zed-delta"

      # gaming
      "steam"

      # science / education
      "calibre"
      "zotero"

      # system / network
      "rustdesk"
      "folding-at-home"
      "google-drive"
      {
        name = "microsoft-auto-update"; # updates itself; see microsoft-office
        greedy = false;
      }
      # "pear" — moved to nix (pear-desktop in shared/home/desktop.nix)
      "sf-symbols"

      # misc
      "handy"

      # fonts (not in nixpkgs — Apple proprietary)
      "font-sf-mono"
      "font-sf-pro"
    ];

    # App Store apps: programs.mas (mas.nix).
  };

  # The active generation's Brewfile at a stable path, for the aliases'
  # upgrade step. A store path (what homebrew.global.brewfile exports) would
  # be baked into an already-running shell and, right after a switch, name the
  # previous generation's Brewfile, reinstalling a cask the switch just removed.
  environment.etc."homebrew/Brewfile".text = config.homebrew.brewfile;
}
