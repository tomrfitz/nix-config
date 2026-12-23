{
  config,
  pkgs,
  lib,
  ...
}:
{
  imports = [
    ./zen.nix
    ./ghostty.nix
    ./vesktop.nix
    ./obsidian.nix
    ./zotero.nix
    ./lunchmoney.nix
  ];

  # ── GUI packages ──────────────────────────────────────────────────────
  home.packages =
    with pkgs;
    [
      obsidian

      slack
      # audacity

      prismlauncher
      chatterino2

      pear-desktop

      # fonts
      aporetic
      # Obsidian's appearance.json still names Atkinson; drop with Obsidian.
      atkinson-hyperlegible-mono
      atkinson-hyperlegible-next
      fira-code
      nerd-fonts.hack
      iosevka-bin
      (iosevka-bin.override { variant = "Aile"; })
      (iosevka-bin.override { variant = "Etoile"; })
      nerd-fonts.iosevka-term
      nerd-fonts.jetbrains-mono
      maple-mono.NF
      monaspace
      nerd-fonts.symbols-only
      noto-fonts-color-emoji
      sarasa-gothic
    ]
    ++ lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [
      picard # brew cask "musicbrainz-picard" on darwin (qtwayland dep)
      rustdesk # brew cask on darwin (badPlatforms)
      element-desktop # brew cask on darwin (actool/Xcode build dep)
      praat # linux-only
    ];

  # ── Zed ───────────────────────────────────────────────────────────────
  programs.zed-editor = {
    enable = true;
    package = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin null;
    # Each switch merges userSettings over the live settings.json (declared keys
    # win), which keeps keys set in Zed's UI. Change settings here, not in the
    # live file. A key Zed has since renamed comes back on every switch, and
    # Zed's migrator rewrites it each time, leaving a new settings_backup.json:
    # that file is the sign to update the key below.
    mutableUserSettings = true;

    extensions = [
      "color-highlight"
      "colored-zed-icons-theme"
      "dockerfile"
      "editorconfig"
      "flexoki-themes"
      "git-firefly"
      "html"
      "java"
      "latex"
      "make"
      # Runs the rumdl on PATH (packages.nix) before downloading its own.
      "rumdl"
      "material-icon-theme"
      "nix"
      "tombi"
      "toml"
      "typst"
      "powershell"
      "elisp"
      "sql"
    ];

    userSettings = {
      agent_servers = {
        # Claude Code over ACP: the agent path the Anthropic subscription covers.
        claude-acp = {
          type = "registry";
          default_config_options = {
            model = "opus[1m]";
            effort = "high";
          };
        };
        github-copilot.type = "registry";
      };
      load_direnv = "shell_hook";
      session = {
        trust_all_worktrees = true;
      };
      which_key = {
        enabled = true;
      };
      active_pane_modifiers = {
        inactive_opacity = 1.0;
        border_size = 0.0;
      };
      use_system_window_tabs = true;
      soft_wrap = "bounded";
      preferred_line_length = 80;
      lsp_document_colors = "inlay";
      colorize_brackets = false;
      centered_layout = {
        left_padding = 0.2;
      };
      lsp = {
        tombi = {
          binary.arguments = [
            "lsp"
            "-vv"
          ];
        };
        tinymist = {
          settings.exportPdf = "onSave";
          initialization_options.preview.background.enabled = true;
        };
      };
      notification_panel.default_width = 300.0;
      outline_panel = {
        folder_indicator = "icon";
        dock = "right";
      };
      collaboration_panel.dock = "right";
      semantic_tokens = "combined";
      # Zed's own agent runs on the Max plan's API credits (anthropic-api-key.nix),
      # with the key entered in Zed's LLM Providers settings, which keep it in the
      # macOS keychain. Never ANTHROPIC_API_KEY: the Claude Agent above would pick
      # it up and leave the plan. Zed lists the models from the API, so new IDs
      # need no available_models entry. Each task gets the model pi uses for the
      # same role (pi.nix), except the inline assistant.
      agent =
        let
          claude =
            model: extra:
            {
              provider = "anthropic";
              inherit model;
            }
            // extra;
        in
        {
          default_width = 400.0;
          tool_permissions.default = "allow";
          default_model = claude "claude-opus-5-6" {
            enable_thinking = true;
            effort = "high";
          };
          # 5.6 always thinks; saying so makes Zed send drop_block, so a changed prompt
          # or tool list mid-run isn't a 400.
          subagent_model = claude "claude-sonnet-5-6" { enable_thinking = true; };
          # Not 5.6: Zed 1.33 forces a tool call here, which 5.6 answers with a 400.
          # REVISIT(upstream): move to Sonnet 5.6 once Zed's supports_forced_tool_use
          # excludes it; ref:
          # https://github.com/zed-industries/zed/blob/main/crates/anthropic/src/anthropic.rs;
          # checked: 2026-12-22
          inline_assistant_model = claude "claude-sonnet-5-5" { effort = "medium"; };
          commit_message_model = claude "claude-haiku-5-5" { };
          thread_summary_model = claude "claude-haiku-5-5" { };
          favorite_models = map (m: claude m { }) [
            "claude-fable-5-1"
            "claude-opus-5-6"
            "claude-sonnet-5-6"
            "claude-haiku-5-5"
          ];
          use_modifier_to_send = false;
          default_profile = "write";
          dock = "left";
        };
      ui_font_size = lib.mkForce 14.0;
      tasks.prefer_lsp = true;
      tab_bar.show = true;
      always_treat_brackets_as_autoclosed = true;
      show_signature_help_after_edits = true;
      audio = {
        "experimental.auto_microphone_volume" = true;
        "experimental.rodio_audio" = true;
      };
      diagnostics.inline.enabled = true;
      indent_guides = {
        coloring = "indent_aware";
        background_coloring = "disabled";
      };
      toolbar.code_actions = true;
      scroll_beyond_last_line = "one_page";
      minimap = {
        max_width_columns = 80;
        show = "auto";
        current_line_highlight = "all";
      };
      tabs = {
        show_diagnostics = "errors";
        file_icons = true;
        git_status = true;
        show_close_button = "hover";
      };
      title_bar = {
        show_branch_status_icon = true;
        show_menus = false;
      };
      project_panel = {
        hide_hidden = false;
        hide_root = true;
        git_status = true;
        folder_indicator = "icon";
        file_icons = true;
        entry_spacing = "comfortable";
        dock = "right";
      };
      git_panel = {
        tree_view = true;
        collapse_untracked_diff = false;
        sort_by_path = true;
        status_style = "label_color";
        default_width = 300.0;
        dock = "right";
      };
      icon_theme = {
        mode = "system";
        light = "Colored Zed Icons Theme Light";
        dark = "Colored Zed Icons Theme Dark";
      };
      disable_ai = false;
      calls.mute_on_join = true;
      # Zeta, Zed's own model: unlimited on the Zed Student plan.
      edit_predictions = {
        provider = "zed";
        mode = "subtle";
        allow_data_collection = "no";
      };
      format_on_save = "on";
      tab_size = 4;
      base_keymap = "VSCode";
      theme = {
        mode = "system";
        light = "Flexoki Light";
        dark = "Flexoki Dark";
      };
      telemetry = {
        diagnostics = false;
        metrics = false;
      };
      buffer_font_family = lib.mkForce "Sarasa Fixed SC";
      ui_font_family = lib.mkForce "Sarasa Fixed SC";
      terminal.font_family = lib.mkForce "Sarasa Fixed SC";
      bottom_dock_layout = "right_aligned";
      inlay_hints = {
        show_background = false;
        show_type_hints = true;
        show_parameter_hints = true;
        show_other_hints = true;
        toggle_on_modifiers_press.shift = true;
      };
      languages = {
        Markdown = {
          soft_wrap = "none";
        };
        Nix = {
          soft_wrap = "bounded";
          preferred_line_length = 100;
          tab_size = 2;
          language_servers = [
            "nixd"
            "!nil"
          ];
          formatter.external = {
            command = "nixfmt";
            arguments = [
              "--quiet"
              "--"
            ];
          };
        };
        "Shell Script" = {
          formatter.external = {
            command = "shfmt";
            # Indent and simplify come from .editorconfig (found via --filename).
            arguments = [
              "--filename"
              "{buffer_path}"
            ];
          };
        };
        TOML = {
          formatter.language_server.name = "tombi";
        };
        YAML = {
          formatter = "language_server";
        };
        Java = {
          formatter.external = {
            command = "clang-format";
            arguments = [ "--assume-filename={buffer_path}" ];
          };
        };
        SQL = {
          formatter.external = {
            command = "sql-formatter";
            # Same style file dprint's exec plugin uses (written by dprint.nix).
            arguments = [
              "--language"
              "transactsql"
              "--config"
              "${config.xdg.configHome}/sql-formatter/config.json"
            ];
          };
        };
        LaTeX = {
          # tex-fmt itself, as dprint's exec plugin runs it, not texlab's
          # formatting: texlab defaults to latexindent and passes --wraplen
          # over tex-fmt.toml. Zed also treats .cls and .sty as LaTeX, so save
          # a vendored class file with `workspace: save without format`.
          formatter.external = {
            command = "tex-fmt";
            arguments = [ "--stdin" ];
          };
        };
        Python = {
          language_servers = [
            "ty"
            "ruff"
            "!basedpyright"
            "!pyrefly"
            "!pyright"
            "!pylsp"
          ];
        };
      };
    };
  };

  # ── GUI terminals ─────────────────────────────────────────────────────
  programs.alacritty = {
    enable = true;
    settings = {
      general.live_config_reload = true;
      window = {
        decorations = "Buttonless";
        dynamic_padding = true;
        opacity = lib.mkForce 0.2;
        blur = true;
        resize_increments = true;
        dynamic_title = true;
      };
      hints.enabled = [
        {
          command = if pkgs.stdenv.hostPlatform.isDarwin then "open" else "xdg-open";
          hyperlinks = true;
          post_processing = true;
          persist = false;
          mouse.enabled = true;
          binding = {
            key = "O";
            mods = "Control|Shift";
          };
          regex = "(ipfs:|ipns:|magnet:|mailto:|gemini://|gopher://|https://|http://|news:|file:|git://|ssh:|ftp://)[^\\u0000-\\u001F\\u007F-\\u009F<>\"\\\\s{-}\\\\^⟨⟩`]+";
        }
      ];
    };
  };

  programs.kitty.enable = true;
}
