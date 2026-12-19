{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./packages.nix
    ./shell.nix
    ./git.nix
    ./fastfetch.nix
    ./editors.nix
    ./emacs.nix
    ./fonts.nix
    ./notes.nix
    ./python.nix
    ./dprint.nix
    ./claude-code.nix
    ./anthropic-api-key.nix
    ./pi.nix
    ./omp.nix
    ./xdg-dirs.nix
    ./xdg-compliance.nix
    ./1password-ssh.nix
  ];

  # The home-manager release a machine's home was first installed under; a
  # host installed later sets its own beside system.stateVersion.
  home.stateVersion = lib.mkDefault "24.11";

  xdg.enable = true;
  # Ask HM modules to prefer XDG paths over $HOME for their own state/config.
  home.preferXdgDirectories = true;

  # ── Session environment ────────────────────────────────────────────────
  home.sessionVariables = {
    EDITOR = "zeditor --wait"; # overridden on darwin (zsh.nix) to use the .app CLI
    NH_FLAKE = "github:tomrfitz/nix-config/main";

    OLLAMA_GPU_LAYERS = "-1";
    OLLAMA_KEEP_ALIVE = "5m";
  };

  home.sessionPath = [
    "$HOME/.local/bin"
  ];

  # ── Other programs with native modules ─────────────────────────────────

  programs.bat.enable = true;
  programs.eza.enable = true;
  programs.fd.enable = true;
  programs.ripgrep.enable = true;
  programs.jq.enable = true;

  programs.btop.enable = true;

  programs.htop.enable = true;
  programs.gh = {
    enable = true;
    gitCredentialHelper.enable = false;
  };
  programs.lazygit.enable = true;
  programs.mergiraf = {
    enable = true;
    enableGitIntegration = true;
    enableJujutsuIntegration = true;
  };

  # ── Tmux ──────────────────────────────────────────────────────────────
  programs.tmux = {
    enable = true;
    terminal = "tmux-256color";
    mouse = true;
    historyLimit = 50000;
    escapeTime = 10;
    baseIndex = 1;
    focusEvents = true;
    keyMode = "vi";
    extraConfig = ''
      set -g renumber-windows on
      set -g set-clipboard on

      # Splits/windows preserve working directory
      bind \\ split-window -h -c "#{pane_current_path}"
      bind - split-window -v -c "#{pane_current_path}"
      bind c new-window -c "#{pane_current_path}"

      # Vim pane navigation
      bind h select-pane -L
      bind j select-pane -D
      bind k select-pane -U
      bind l select-pane -R

      # Reload config
      bind r source-file ~/.config/tmux/tmux.conf \; display "Config reloaded"

      # ── Flexoki dark status bar ──
      set -g status-style "bg=#282726,fg=#878580"
      set -g status-left "#{?client_prefix,#[bg=#D0A215 fg=#100F0F bold],#[bg=#3AA99F fg=#100F0F bold]} #S #[default] "
      set -g status-right "#[fg=#878580]%H:%M"
      set -g window-status-format "#[fg=#6F6E69] #I #W "
      set -g window-status-current-format "#[fg=#CECDC3,bold] #I #W "
      set -g window-status-separator ""
      set -g pane-border-style "fg=#343331"
      set -g pane-active-border-style "fg=#3AA99F"
      set -g message-style "bg=#343331,fg=#CECDC3"
    '';
  };

  # ── SSH ──────────────────────────────────────────────────────────────
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings = {
      "*".AddKeysToAgent = "yes";
      # `ssh -v` to github.com reuses this socket and logs no key exchange;
      # `-o ControlPath=none` forces a fresh handshake.
      "github.com" = {
        ControlMaster = "auto";
        ControlPath = "~/.ssh/sockets/%r@%h-%p";
        ControlPersist = "3600";
      };
      "trfnix trfwsl trflab".ForwardAgent = true;
      # trfwsl's Windows host, reached over the tailnet; its OpenSSH DefaultShell
      # is pwsh. One-shots into trfwsl: ssh tomrfitz-pc 'wsl.exe -d NixOS -- <cmd>'
      # (`--` goes through the login shell; `-e` skips it and NixOS's PATH).
      "tomrfitz-pc".User = ''"thomas fitzgerald"'';
      # Interactive shell in trfwsl through Windows, for when trfwsl's own
      # Tailscale is down.
      "trfwsl-oob" = {
        HostName = "tomrfitz-pc";
        User = ''"thomas fitzgerald"'';
        RemoteCommand = "wsl.exe -d NixOS";
        RequestTTY = "yes";
      };
    };
  };

  # Ensure the SSH ControlPath directory exists
  home.file.".ssh/sockets/.keep".text = "";

  # ── Agent instructions (each tool looks for instructions at a different path) ──
  xdg.configFile."AGENTS.md".source = ../../../config/agents.md; # generic
  # Claude Code, pi and omp get theirs through their own modules (claude-code.nix,
  # pi.nix, omp.nix). Codex CLI too: with preferXdgDirectories its home
  # is ~/.config/codex (CODEX_HOME), which the ChatGPT app's Codex shares. Its
  # config.toml stays writable: the app writes plugins and versioned MCP paths
  # there, so activation merges only the declared keys in.
  programs.codex = {
    enable = true;
    context = ../../../config/agents.md;
    mutableSettings = true;
    # Global and project AGENTS.md together pass Codex's 32 KiB default, which
    # truncates them.
    settings.project_doc_max_bytes = 65536;
    # Inline, so the terminal keeps the scrollback (and rex capture reads it).
    settings.tui.alternate_screen = "never";
  };
  # Antigravity CLI (`agy`), Google's terminal agent on the AI Pro plan; run
  # `agy` once to log in. Not XDG: its config, rules and login live under
  # ~/.gemini, and it reads global rules from ~/.gemini/AGENTS.md (and GEMINI.md).
  # `agy acp` is its built-in ACP server for editors.
  programs.antigravity-cli = {
    enable = true;
    context.AGENTS = ../../../config/agents.md;
    # settings.json stays writable (agy records trusted workspaces there), so
    # activation merges only the declared keys in.
    mutableSettings = true;
    # Inline (its default, pinned), so the terminal keeps the scrollback.
    settings.altScreenMode = "never";
  };

  # Skills for every project, in the Agent Skills user directory that omp and pi
  # read; Claude Code links the same folders into its own config directory.
  # Out of store, so edits and new skills apply without a rebuild.
  home.file.".agents/skills".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nix-config/config/skills";

  # ── Dotfiles managed via config/ ────────────────────────────────────────
  # C/C++ floor; templates/cpp layers the strict tier. clangd reads its user
  # config from ~/Library/Preferences/clangd/ on macOS (XDG is ignored there)
  # and from $XDG_CONFIG_HOME/clangd/ on Linux.
  home.file.".clang-format".source = ../../../config/clang-format;
  home.file.".clang-tidy".source = ../../../config/clang-tidy;
  home.file."Library/Preferences/clangd/config.yaml" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    source = ../../../config/clangd.yaml;
  };
  xdg.configFile."clangd/config.yaml" = lib.mkIf (!pkgs.stdenv.hostPlatform.isDarwin) {
    source = ../../../config/clangd.yaml;
  };

  # Deliberately a file, not HM's `editorconfig.settings`: the repo-root
  # symlink to config/editorconfig is what shfmt's useEditorConfig reads in
  # treefmt/CI, where no ~/.editorconfig exists.
  home.file.".editorconfig".source = ../../../config/editorconfig;
  home.file.".hushlogin".text = "";

  # rumdl's global floor, for any checkout without its own config (CLI, Zed,
  # Emacs). This repo's .rumdl.toml extends the same file, and the Obsidian
  # vault's extends this deployed copy (desktop only; mobile uses the plugin's
  # own settings), so keep project-specific settings in those files.
  xdg.configFile."rumdl/rumdl.toml".source = ../../../config/rumdl-floor.toml;

}
