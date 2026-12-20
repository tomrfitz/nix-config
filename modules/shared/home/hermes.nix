# Hermes Agent (NousResearch), the CLI only, through upstream's home-manager
# module (flake.nix lists it for fortis). State lives in ~/.hermes.
#
# services.hermes-agent stays off: its activation writes ~/.hermes/.managed and
# config.yaml, after which Hermes refuses to save its own config (`hermes
# model`, `hermes auth`). programs.hermes-agent alone installs the CLI and
# exports HERMES_HOME, with no activation of its own.
#
# Providers are set up in Hermes, not here. The package is upstream's
# `minimal` (its `all` extra already carries the Google and OpenAI clients)
# plus the anthropic group, so adding any of the three needs no rebuild. For
# Anthropic, a named provider (`claude-credits`, api_mode anthropic_messages)
# reads key_env CLAUDE_CREDITS_API_KEY, which Hermes fills at startup from its
# own 1Password source (`secrets.onepassword.env`, an op:// reference). The
# custom name keeps the built-in `anthropic` provider, and any Claude Code
# started from Hermes' shells, from picking it up; never export
# ANTHROPIC_API_KEY. Not key_cmd: `op` run from Hermes' processes can't reach
# the 1Password app. Steps: ~/Documents/notes/agent-harnesses.org, Hermes Agent.
{
  config,
  lib,
  pkgs,
  hermesSource,
  ...
}:
let
  cfg = config.services.hermes-agent;
  yq = lib.getExe pkgs.yq-go;
in
{
  programs.hermes-agent = {
    enable = true;
    # cfg.package is upstream's `default`, which ships voice, messaging and
    # cloud-sandbox groups this CLI doesn't use; dropping them gives `minimal`.
    package = cfg.package.override (prev: {
      defaultDependencyGroups = [ ];
      extraDependencyGroups = [ "anthropic" ];
      # packages.nix passes no version, so the install stamp says 0.0.0 and
      # plugins gate on it (`google` needs >=0.23.6). Read it from the input's
      # pyproject.toml so it moves with each lock bump.
      # REVISIT(upstream): drop once packages.nix passes the release version;
      # upstream stamps it only in CI and closed the PR unmerged; ref:
      # https://github.com/NousResearch/hermes-agent/pull/147100; checked:
      # 2026-12-20
      version = (lib.importTOML "${hermesSource}/pyproject.toml").project.version;
      # On darwin, pnpm's clone probe leaves an empty v11/links in the shared
      # pnpm store, so its fixed-output hash differs from the pinned Linux one
      # and every frontend (TUI, web, desktop) fails to build. Upstream's fix
      # drops the directory before archiving; apply it to nix/lib.nix's fetch.
      # REVISIT(upstream): drop this callPackage override once PR 150967 is
      # merged; ref: https://github.com/NousResearch/hermes-agent/pull/150967;
      # checked: 2026-12-20
      callPackage =
        fn: args:
        prev.callPackage fn (
          args
          // lib.optionalAttrs (baseNameOf fn == "lib.nix") {
            fetchPnpmDeps =
              a:
              prev.callPackage ({ fetchPnpmDeps }: fetchPnpmDeps) { } (
                a
                // {
                  preFixup = ''
                    rmdir "$storePath/v11/links" 2>/dev/null || true
                  '';
                }
              );
          }
        );
    });
    # Electron on this same runtime and ~/.hermes: `hermes-desktop` on PATH,
    # no .app bundle. The hermes-desktop cask bundles a second, self-updating
    # Hermes instead.
    desktop.enable = true;
  };

  # The one declared key, merged into Hermes' writable config.yaml (as pi.nix
  # does for pi): never borrow Claude Code's or Codex CLI's login, which would
  # put one rotating refresh token in two clients (agent/credential_sources.py).
  # Written only when it isn't already the boolean false (Hermes reads a quoted
  # "false" as true); yq keeps the rest of the file and its comments, and
  # replaces an `auth` that isn't a map. If the file can't be fixed (malformed
  # YAML), activation fails rather than leave the safeguard off. Anchors, merge
  # keys and duplicate keys, which Hermes never writes, aren't handled. A profile
  # (`hermes -p NAME`) has its own config.yaml: set it there too.
  home.activation.hermesConfig =
    let
      isFalse = ''.auth.adopt_external_logins | (tag == "!!bool" and . == false)'';
      setFalse = ''.auth |= (select(tag == "!!map") // {}) | .auth.adopt_external_logins = false'';
    in
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      f="${cfg.hermesHome}/config.yaml"
      if [ ! -e "$f" ]; then
        run install -d -m 700 "${cfg.hermesHome}"
        run install -m 600 /dev/null "$f"
      fi
      # yq's exit status counts too: a later broken document can follow a good one.
      hermesNoAdopt() { v=$(${yq} '${isFalse}' "$f" 2>/dev/null) && [ "$v" = true ]; }
      if ! hermesNoAdopt; then
        run ${yq} -i '${setFalse}' "$f" || true
        if [ -z "''${DRY_RUN:-}" ] && ! hermesNoAdopt; then
          echo "hermes: could not set auth.adopt_external_logins: false in $f; fix the file and switch again" >&2
          exit 1
        fi
      fi
    '';
}
