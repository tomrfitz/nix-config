{
  config,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  inherit (import ./browser-policies.nix) sharedPolicies;
  cfg = config.programs.zen-browser;
  profile = cfg.profiles.default;
  profilesIni = "${cfg.configPath}/profiles.ini";
  # On its first launch Zen skips a profile that has never run (no
  # compatibility.ini) and makes its own, unless installs.ini already gives
  # this install the declared one. The section is Firefox's hash of the app's
  # path, /Applications/Twilight.app.
  installsIni = "${cfg.configPath}/installs.ini";
  installsSeed = pkgs.writeText "zen-installs.ini" ''
    [9EBD2AC824310766]
    Default=Profiles/${profile.path}
    Locked=1
  '';
  # Zen re-adds its bundled search engines, visible, whenever it rewrites
  # search.json; declaring them hidden keeps the list to the four below.
  hiddenEngines =
    lib.genAttrs
      [
        "google"
        "bing"
        "ddg"
        "amazondotcom-us"
        "ebay"
        "wikipedia"
        "perplexity"
      ]
      (_: {
        metaData.hidden = true;
      });
  # Sarasa for every language group, in that script's orthography, so a
  # lang-tagged CJK page gets its own Han forms. Serif is Iosevka Etoile where
  # it has the script; it has no CJK. fontconfig never reaches Zen on darwin,
  # so these prefs are the only route there.
  etoileGroups = [
    "x-western"
    "x-cyrillic"
    "el"
  ];
  fontPrefs =
    lib.concatMapAttrs
      (group: orthography: {
        "font.default.${group}" = "sans-serif";
        "font.name.sans-serif.${group}" = "Sarasa UI ${orthography}";
        "font.name.monospace.${group}" = "Sarasa Fixed ${orthography}";
        "font.name.serif.${group}" =
          if lib.elem group etoileGroups then "Iosevka Etoile" else "Sarasa UI ${orthography}";
      })
      {
        x-western = "SC";
        x-cyrillic = "SC";
        el = "SC";
        zh-CN = "SC";
        zh-TW = "TC";
        zh-HK = "HC";
        ja = "J";
        ko = "K";
      };
in
{
  programs.zen-browser = {
    enable = true;
    # The cask, not the flake's signed package: that lands in ~/Applications,
    # and 1Password connects only to browsers in /Applications.
    package = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin null;
    # The policies are live on darwin too: home-manager writes them to macOS
    # defaults (EnterprisePoliciesEnabled) even with package = null. Switches
    # upgrade the brew cask, but only as often as you switch, so leave Zen's own
    # updater on there for the days in between.
    policies =
      sharedPolicies // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin { DisableAppUpdate = false; };
    # Linux only: on darwin the cask talks to the 1Password app directly, and
    # since the 2026-09 home-manager bump listing it here would pull the 540 MiB
    # nix 1Password GUI into the closure for nothing.
    nativeMessagingHosts = lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [ pkgs._1password-gui ];

    # To reset this profile, move its whole directory aside and sign in to Sync
    # again. Deleting prefs.js alone also drops extensions.webextensions.uuids:
    # every extension gets a new moz-extension:// origin and loses its storage.
    profiles.default = {
      id = 0;
      name = "default";
      path = "default";
      isDefault = true;
      # The "Profile Groups" database this profile uses (the one Zen created on
      # 2026-09-21). Unset, Zen can orphan its group and start a new one when
      # profiles.ini is rewritten; nine orphans had piled up.
      storeId = "c609abfd";

      # ── Settings ─────────────────────────────────────────────────────
      settings = {
        # privacy
        "signon.rememberSignons" = false;
        "extensions.formautofill.addresses.enabled" = false;
        "extensions.formautofill.creditCards.enabled" = false;
        "network.dns.disablePrefetch" = true;
        "network.http.speculative-parallel-limit" = 0;
        "network.prefetch-next" = false;
        "privacy.globalprivacycontrol.enabled" = true;
        "privacy.bounceTrackingProtection.mode" = 1;

        # zen UI
        "zen.theme.use-system-colors" = true;
        "zen.theme.gradient.show-custom-colors" = true;
        "zen.theme.content-element-separation" = 0;
        "zen.view.compact.enable-at-startup" = true;
        "zen.welcome-screen.seen" = true;
        "zen.workspaces.separate-essentials" = false;

        # navigation
        "browser.ctrlTab.sortByRecentlyUsed" = true;
        "browser.download.dir" = "${config.home.homeDirectory}/Downloads";
      }
      // fontPrefs;

      userChrome = builtins.readFile ../../../config/zen-userchrome.css;
      userContent = builtins.readFile ../../../config/zen-usercontent.css;

      # ── Search engines ─────────────────────────────────────────────
      search = {
        force = true;
        default = "Kagi";
        privateDefault = "Kagi";
        engines = {
          Kagi = {
            urls = [ { template = "https://kagi.com/search?q={searchTerms}"; } ];
            icon = "https://kagi.com/favicon.ico";
            definedAliases = [ "@k" ];
          };
          "Nix Packages" = {
            urls = [
              {
                template = "https://search.nixos.org/packages";
                params = [
                  {
                    name = "type";
                    value = "packages";
                  }
                  {
                    name = "channel";
                    value = "unstable";
                  }
                  {
                    name = "query";
                    value = "{searchTerms}";
                  }
                ];
              }
            ];
            icon = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";
            definedAliases = [ "@np" ];
          };
          "Nix Options" = {
            urls = [
              {
                template = "https://search.nixos.org/options";
                params = [
                  {
                    name = "channel";
                    value = "unstable";
                  }
                  {
                    name = "query";
                    value = "{searchTerms}";
                  }
                ];
              }
            ];
            icon = "${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";
            definedAliases = [ "@no" ];
          };
          "Home Manager" = {
            urls = [
              {
                template = "https://home-manager-options.extranix.com";
                params = [
                  {
                    name = "query";
                    value = "{searchTerms}";
                  }
                  {
                    name = "release";
                    value = "master";
                  }
                ];
              }
            ];
            definedAliases = [ "@hm" ];
          };
        }
        // hiddenEngines;
      };

      # ── Containers ─────────────────────────────────────────────────
      containersForce = true;
      containers = {
        Personal = {
          id = 1;
          icon = "circle";
          color = "blue";
        };
        Work = {
          id = 2;
          icon = "briefcase";
          color = "orange";
        };
        Banking = {
          id = 3;
          icon = "dollar";
          color = "green";
        };
        Shopping = {
          id = 4;
          icon = "cart";
          color = "pink";
        };
        Facebook = {
          id = 8;
          icon = "fence";
          color = "toolbar";
        };
        Private = {
          id = 12;
          icon = "fingerprint";
          color = "purple";
        };
        "Private Container" = {
          id = 13;
          icon = "chill";
          color = "purple";
        };
      };

      # ── Spaces and pins ────────────────────────────────────────────
      # Ids derive from the attribute path, so renaming a space or pin keeps its
      # state; reference one as `profile.spaces.<name>.id`. Pins live in their
      # space, and a folder holds its children, which inherit its space.
      spacesForce = true;
      pinsForce = true;
      spaces =
        let
          personal = profile.containers.Personal.id;
          # The homelab's tailnet host: the Windows apps until trflab is up.
          # A bare MagicDNS name, which the tailnet's search domain completes,
          # keeps the tailnet's name out of this public repo.
          lab = "http://tomrfitz-pc";
        in
        {
          Home = {
            icon = "🏠";
            container = personal;
            position = 1000;
            pins = {
              # ── Essentials ──
              Calendar = {
                url = "https://calendar.google.com/calendar/u/0/r";
                container = personal;
                position = 0;
                isEssential = true;
              };
              "Folding@home" = {
                url = "https://v8-4.foldingathome.org/machines";
                container = personal;
                position = 1;
                isEssential = true;
              };
              ActivityWatch = {
                url = "http://localhost:5600/#/activity/${hostName}/view/";
                container = personal;
                position = 2;
                isEssential = true;
              };

              # ── Regular pins ──
              Bluesky = {
                url = "https://bsky.app/";
                container = personal;
                position = 3;
              };
              GitHub = {
                url = "https://github.com/";
                container = personal;
                position = 4;
              };
              Reddit = {
                url = "https://www.reddit.com/";
                container = personal;
                position = 5;
              };
              Twitch = {
                url = "https://www.twitch.tv/";
                container = personal;
                position = 6;
              };
              Twitter = {
                url = "https://x.com/";
                container = personal;
                position = 7;
              };
              YouTube = {
                url = "https://www.youtube.com/";
                container = personal;
                position = 8;
              };
            };
          };

          Games = {
            icon = "🏓";
            container = personal;
            position = 2000;
            pins = {
              # ── Folders ──
              IC = {
                container = personal;
                position = 10;
                pins = {
                  "IC Stats" = {
                    url = "https://ic.byteglow.com/stats";
                    container = personal;
                    position = 0;
                  };
                  "IC Spoilers" = {
                    url = "https://emmotes.github.io/";
                    container = personal;
                    position = 0;
                  };
                  "IC Formations" = {
                    url = "https://docs.google.com/spreadsheets/d/1HDlLICXJvrs5jX609Cnud27UtNIoC-lPnIE3uLKJNe4/edit?gid=615343479#gid=615343479";
                    container = personal;
                    position = 0;
                  };
                  "IC Observe" = {
                    url = "https://docs.google.com/spreadsheets/d/1yZ6nKKcUPOQT9jsq6Gw5qoxSf_azWLUm3rEry28f9n8/edit?gid=949133861#gid=949133861";
                    container = personal;
                    position = 0;
                  };
                  "IC Kas" = {
                    url = "https://docs.google.com/document/d/1IKIrkOHXYRpJ2-_HPQeE04Pqd_jIEUDhxGvMNMPGaTk/edit?tab=t.pxjgqjfm0743";
                    container = personal;
                    position = 0;
                  };
                  "IC Mehen" = {
                    url = "https://docs.google.com/document/d/1XG31IPkB4EuE06sETZBDVfX_OTC6mLlaa7YdNrMTR8Q/edit?tab=t.0#heading=h.6o78l5dqj4bn";
                    container = personal;
                    position = 0;
                  };
                };
              };
              TFT = {
                container = personal;
                position = 20;
                pins = {
                  "tactics.tools" = {
                    url = "https://tactics.tools/";
                    container = personal;
                    position = 0;
                  };
                  TFTAcademy = {
                    url = "https://tftacademy.com/tierlist/comps";
                    container = personal;
                    position = 0;
                  };
                  MetaTFT = {
                    url = "https://www.metatft.com/comps";
                    container = personal;
                    position = 0;
                  };
                };
              };

              # ── Regular pins ──
              "Melvor Wiki" = {
                url = "https://wiki.melvoridle.com/w/What_to_level_first#Laid_Back";
                container = personal;
                position = 14;
              };
              "SWGOH Store" = {
                url = "https://store.galaxy-of-heroes.starwars.ea.com/";
                container = personal;
                position = 15;
              };
              "OP.GG" = {
                url = "https://op.gg/";
                container = personal;
                position = 16;
              };
            };
          };

          # ── Homelab ── only what runs on Windows today. trfwsl's fuller list (Jellyfin,
          # Jellyseerr, Immich, Bookshelf, Bazarr, Calibre, Tandoor, Spliit) is in
          # `git show 183ad2a:modules/shared/home/zen.nix` for trflab.
          Lab = {
            icon = "🖥️";
            container = personal;
            position = 3000;
            pins = {
              Plex = {
                url = "${lab}:32400/web/";
                position = 0;
              };
              Tautulli = {
                url = "${lab}:8181/";
                position = 1;
              };
              Sonarr = {
                url = "${lab}:8989/";
                position = 2;
              };
              Radarr = {
                url = "${lab}:7878/";
                position = 3;
              };
              Lidarr = {
                url = "${lab}:8686/";
                position = 4;
              };
              Readarr = {
                url = "${lab}:8787/";
                position = 5;
              };
              Prowlarr = {
                url = "${lab}:9696/";
                position = 6;
              };
              SABnzbd = {
                url = "${lab}:8080/";
                position = 7;
              };
            };
          };
        };

      # ── Keyboard shortcuts ─────────────────────────────────────────
      keyboardShortcuts = [
        {
          id = "zen-compact-mode-toggle";
          key = "s";
          modifiers.meta = true;
        }
        {
          id = "key_toggleReaderMode";
          disabled = true;
        }
      ];
    };
  };

  # macOS Zen needs write access to profiles.ini (install hashes, lock flags)
  # and loops on "Changes not saved" when it is a read-only store link, so on
  # darwin the generated file is installed as a writable copy, and only when
  # its content changed. Linking it and copying over the link, as before, left
  # a regular file in HM's way: every activation moved it to a .hm-backup, and
  # a content change with that backup present failed the activation. The
  # nix-wrapped Zen on Linux reads the link fine.
  # REVISIT(upstream): link it on darwin too once the module pins the profile
  #   for the cask's app path as well. Its fix (#429) keeps the link read-only
  #   and adds [Install<hash>] pins only when it supplies the signed package;
  #   with package = null they are left out.
  #   ref: https://github.com/0xc000022070/zen-browser-flake/issues/285,
  #   https://github.com/0xc000022070/zen-browser-flake/pull/429; checked: 2026-12-17
  home.file.${profilesIni}.enable = !pkgs.stdenv.hostPlatform.isDarwin;
  home.activation.zenProfilesIni = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
    lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      target=${lib.escapeShellArg profilesIni}
      generated=${config.home.file.${profilesIni}.source}
      if [ -L "$target" ] || ! cmp -s "$generated" "$target"; then
        run rm -f "$target"
        run install -m 644 "$generated" "$target"
      fi
      installs=${lib.escapeShellArg installsIni}
      if [ ! -e "$installs" ]; then
        run install -m 644 ${installsSeed} "$installs"
      fi
    ''
  );
}
