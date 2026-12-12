{
  config,
  pkgs,
  lib,
  isWSL,
  ...
}:
{
  # ── Zsh ────────────────────────────────────────────────────────────────
  programs.zsh = {
    enable = true;
    enableCompletion = true;

    # Preemptively adopt HM's upcoming default: keep zsh dotfiles in XDG.
    dotDir = "${config.xdg.configHome}/zsh";

    # History is persistent state, not config — keep it in XDG_STATE_HOME.
    history.path = "${config.xdg.stateHome}/zsh/history";

    shellAliases =
      let
        nh = if pkgs.stdenv.hostPlatform.isDarwin then "nh darwin" else "nh os";
        # On macOS a switch installs and removes casks but upgrades nothing
        # (modules/darwin/system/homebrew.nix), so the interactive switches
        # upgrade afterwards, where Touch ID can answer brew's sudo prompts.
        # brew bundle keeps each cask's greedy flag, unlike brew upgrade
        # --greedy, and reads the Brewfile the switch just activated.
        upgradeApps = lib.optionalString pkgs.stdenv.hostPlatform.isDarwin " && brew bundle --file=/etc/homebrew/Brewfile --verbose";
        # The private modules' checkout, when this machine has one, replaces
        # the flake's empty stand-in (AGENTS.md § Private modules). Expanded
        # when the alias runs.
        private = ''$([[ -d ~/Projects/nix-private ]] && echo --override-input private "git+file://$HOME/Projects/nix-private")'';
      in
      {
        ls = "eza --group-directories-first --icons --hyperlink";
        ll = "eza -l --group-directories-first --icons --hyperlink --time-style=long-iso --git";

        # Rebuild shortcuts (nix rebuild switch/build)
        nrs = "${nh} switch ${private}" + upgradeApps;
        nrsr = "${nh} switch --refresh ${private}" + upgradeApps;
        nrsl = "${nh} switch ~/nix-config ${private}" + upgradeApps;
        nrb = "${nh} build ${private}";

        # 1Password CLI helpers
        oprun = "op run --";
        oprunenv = "op run --environment";

        # zmv helpers
        zcp = "zmv -C";
        zln = "zmv -L";

        # SSH + tmux (attach or create named session)
        sfortis = "ssh fortis -t 'tmux new -As main'";
        slenis = "ssh lenis -t 'tmux new -As main'";
        snix = "ssh trfnix -t 'tmux new -As main'";
        swsl = "ssh trfwsl -t 'tmux new -As main'";
        slab = "ssh trflab -t 'tmux new -As main'";

      };

    envExtra = lib.optionalString (!pkgs.stdenv.hostPlatform.isDarwin && !isWSL) ''
      # On NixOS, default to the local 1Password agent but preserve a forwarded
      # agent from SSH (e.g., when SSHing in from a Mac).
      if [[ -z "$SSH_AUTH_SOCK" ]]; then
        export SSH_AUTH_SOCK="${config.home.homeDirectory}/.1password/agent.sock"
      fi
    '';

    completionInit = ''
      autoload -Uz compinit
      compdump="''${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump"
      mkdir -p "$(dirname "$compdump")"

      # Third-party completion functions must be on `fpath` before `compinit`.
      if [ -d "$HOME/.docker/completions" ]; then
        fpath=("$HOME/.docker/completions" ''${fpath[@]})
      fi

      if [[ ! -f "$compdump" || -n $(find "$compdump" -mtime +1 2>/dev/null) ]]; then
        compinit -d "$compdump"
      else
        compinit -C -d "$compdump"
      fi
    '';

    initContent = lib.mkMerge [
      (lib.mkBefore ''
        setopt CORRECT
        setopt AUTO_CD
        setopt GLOB_DOTS
        setopt INTERACTIVE_COMMENTS
        typeset -U path
      '')

      ''
        # `e`: attach a terminal frame to the Emacs daemon. On macOS, M-x
        # kill-emacs stops the launchd agent until the next login, so start
        # it again if it is down and wait for the socket.
        e () {${lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''

          if ! emacsclient -e t >/dev/null 2>&1; then
            launchctl kickstart "gui/$(id -u)/org.nix-community.home.emacs"
            until emacsclient -e t >/dev/null 2>&1; do sleep 0.1; done
          fi''}
          emacsclient -t "$@"
        }
      ''

      ''
        # Show fastfetch for interactive top-level shells (e.g., Ghostty tabs).
        if [[ -o interactive && "$SHLVL" -eq 1 ]]; then
          command -v fastfetch &>/dev/null && fastfetch
        fi

        _zsh_completion_cache_dir="''${XDG_CACHE_HOME:-$HOME/.cache}/zsh/completions"
        mkdir -p "$_zsh_completion_cache_dir"

        # Cache generated completions and refresh when the backing binary changes.
        _source_cached_completion() {
          local name="$1"
          local generator="$2"
          local binary="$3"
          local cache_file="$_zsh_completion_cache_dir/''${name}.zsh"
          local tmp_file="''${cache_file}.tmp"
          local needs_refresh=0

          if [[ ! -s "$cache_file" ]]; then
            needs_refresh=1
          elif [[ -n "$binary" && "$cache_file" -ot "$binary" ]]; then
            needs_refresh=1
          fi

          if (( needs_refresh )); then
            if eval "$generator" >| "$tmp_file" 2>/dev/null; then
              mv "$tmp_file" "$cache_file"
            else
              rm -f "$tmp_file"
            fi
          fi

          [[ -r "$cache_file" ]] && source "$cache_file"
        }

        # JJ completions (after compinit)
        if command -v jj &>/dev/null; then
          _source_cached_completion "jj" "COMPLETE=zsh jj" "$(command -v jj)"
        fi

        # uv completions
        if command -v uv &>/dev/null; then
          _source_cached_completion "uv" "uv generate-shell-completion zsh" "$(command -v uv)"
        fi
        if command -v uvx &>/dev/null; then
          _source_cached_completion "uvx" "uvx --generate-shell-completion zsh" "$(command -v uvx)"
        fi

        # Mole shell completion
        if command -v mole &>/dev/null; then
          _source_cached_completion "mole" "mole completion zsh" "$(command -v mole)"
        fi

        # Load env vars from a 1Password Environment into the current shell.
        # Requires 1Password CLI beta with `op environment read`.
        oploadenv() {
          if [ $# -ne 1 ]; then
            echo "usage: oploadenv <OP_ENVIRONMENT_ID>" >&2
            return 2
          fi
          if ! op environment read --help >/dev/null 2>&1; then
            echo "op environment read is not available in this op build" >&2
            echo "Hint: requires 1Password CLI >= 2.33.0-beta.02" >&2
            return 1
          fi

          set -a
          source <(op environment read "$1")
          set +a
        }

        # ── nixify [template] (project bootstrap) ──
        # Templates are this flake's `templates` outputs (default, python-uv,
        # cpp); they carry the files. This wrapper does the imperative tail that
        # `nix flake init` cannot: git init, intent-to-add the files it wrote (a
        # flake only sees tracked files; hunks stay unstaged for magit), an
        # .envrc fallback, and direnv allow.
        nixify() {
          local flake="''${NIXIFY_FLAKE:-$HOME/nix-config}" template="''${1:-default}" out
          local -a files
          if [[ -f flake.nix ]]; then
            echo "flake.nix exists; not applying template '$template'" >&2
          else
            out=$(nix flake init -t "$flake#$template" 2>&1) || { print -r -- "$out" >&2; return 1; }
            print -r -- "$out"
            files=(''${(f)"$(print -r -- "$out" | sed -n 's/^wrote: //p')"})
          fi
          if [[ ! -f .envrc ]]; then
            echo "use flake" > .envrc
            files+=(.envrc)
          fi
          git rev-parse --is-inside-work-tree >/dev/null 2>&1 || git init -q
          (( $#files )) && git add --intent-to-add --force -- "''${files[@]}"
          direnv allow
        }

        # ── Edit command buffer (Ctrl+X Ctrl+E) ──
        autoload -Uz edit-command-line
        zle -N edit-command-line
        bindkey '^X^E' edit-command-line

        # ── Copy command buffer to clipboard (Ctrl+X c) ──
        function copy-buffer-to-clipboard() {
          if command -v pbcopy &>/dev/null; then
            echo -n "$BUFFER" | pbcopy
          elif command -v wl-copy &>/dev/null; then
            echo -n "$BUFFER" | wl-copy
          fi
          zle -M "Copied to clipboard"
        }
        zle -N copy-buffer-to-clipboard
        bindkey '^Xc' copy-buffer-to-clipboard

        # ── zmv (batch rename/move) ──
        autoload -Uz zmv

        # ── Suffix aliases (type a filename to open it) ──
        alias -s md=bat
        alias -s log=bat
        alias -s txt=bat
        alias -s json='bat --language=json'
        alias -s nix='$EDITOR'

        # ── Global aliases (usable anywhere in a command) ──
        alias -g NE='2>/dev/null'
        alias -g NUL='>/dev/null 2>&1'
        alias -g J='| jq'
        alias -g L='| less'
        alias -g H='| head'
        alias -g T='| tail'
        alias -g S='| sort'
        alias -g U='| sort -u'
        alias -g WC='| wc -l'

        function set_win_title() {
          print -Pn "\033]0; %~ \007"
        }
        starship_precmd_user_func="set_win_title"
      ''

      # Rex puts its bundled CLI first on PATH and exports REX_BIN_DIR, but
      # nix-darwin's and NixOS's set-environment rebuild PATH from a fixed
      # list, so put it back. Not home.sessionPath: outside Rex the variable
      # is empty. https://www.superlogical.com/rex/docs/automate/cli#nix
      (lib.mkAfter ''
        [[ -n "$REX_BIN_DIR" ]] && path=("$REX_BIN_DIR" $path)
      '')
    ];

    # Native options load autosuggestions early and fast-syntax-highlighting
    # last, after every widget initContent defines.
    autosuggestion.enable = true;
    fastSyntaxHighlighting.enable = true;
  };

  # ── Starship ───────────────────────────────────────────────────────────
  programs.starship = {
    enable = true;
    enableZshIntegration = true;
    settings = {
      command_timeout = 500;
      scan_timeout = 30;
      add_newline = true;
      continuation_prompt = "[.. ](dimmed white)";
      format = "[┌](dimmed white) ($nix_shell$container )\${env_var.SSH_CONNECTION}$username$hostname$directory$git_branch$git_status$python$nodejs$rust$fill$git_metrics$battery$time\n[└](dimmed white) $cmd_duration$status\${env_var.VIMSHELL}$jobs$sudo$character";
      right_format = "";

      fill.symbol = " ";

      character = {
        format = "$symbol ";
        success_symbol = "[\\$](bold cyan)";
        error_symbol = "[\\$](bold red)";
        vimcmd_symbol = "[:\\$](dimmed green)";
        vimcmd_replace_one_symbol = "[r\\$](dimmed yellow)";
        vimcmd_replace_symbol = "[R\\$](dimmed yellow)";
        vimcmd_visual_symbol = "[v\\$](dimmed cyan)";
      };

      status = {
        disabled = false;
        format = "[x$status]($style) ";
        style = "bold red";
      };

      env_var.SSH_CONNECTION = {
        format = "[ssh ](bold cyan)";
        style = "bold cyan";
      };

      env_var.VIMSHELL = {
        format = "[$env_value]($style)";
        style = "cyan";
      };

      sudo = {
        format = "[$symbol]($style)";
        style = "bold purple";
        symbol = "#";
        disabled = false;
      };

      username = {
        style_user = "dimmed cyan";
        style_root = "red bold";
        format = "[$user@]($style)";
        disabled = false;
        show_always = true;
        aliases = {
          tomrfitz = "trf";
        };
      };

      directory = {
        home_symbol = "~";
        truncation_length = 8;
        truncate_to_repo = false;
        truncation_symbol = ".../";
        read_only = " [ro]";
        use_os_path_sep = true;
        style = "blue";
        format = "[$path]($style)[$read_only]($read_only_style)";
      };

      cmd_duration.format = "[$duration ](dimmed white)";

      jobs = {
        format = "[&$number]($style) ";
        style = "dimmed white";
      };

      hostname = {
        ssh_only = false;
        trim_at = ".";
        format = "[$hostname]($style) ";
        style = "dimmed cyan";
        aliases = {
          trfnix = "nix";
          trfwsl = "wsl";
          trflab = "lab";
        };
      };

      time = {
        disabled = false;
        format = "[ $time]($style)";
        time_format = "%R";
        utc_time_offset = "local";
        style = "dimmed white";
      };

      battery = {
        format = "[ $symbol$percentage]($style)";
        full_symbol = "=";
        charging_symbol = "[^](bold green)";
        discharging_symbol = "v";
        unknown_symbol = "-";
        empty_symbol = "!";
        display = [
          {
            threshold = 20;
            style = "bold red";
          }
          {
            threshold = 40;
            style = "dimmed orange";
          }
          {
            threshold = 75;
            style = "dimmed yellow";
          }
          {
            threshold = 100;
            style = "dimmed green";
          }
        ];
      };

      git_branch = {
        format = " [$branch(:$remote_branch)]($style) ";
        style = "dimmed purple";
        truncation_symbol = "...";
        truncation_length = 11;
        ignore_branches = [
          "main"
          "master"
        ];
        only_attached = true;
      };

      git_metrics = {
        format = "([+$added]($added_style))([-$deleted]($deleted_style))";
        added_style = "dimmed green";
        deleted_style = "dimmed red";
        ignore_submodules = true;
        disabled = false;
      };

      git_status = {
        style = "bold yellow";
        format = "([$ahead_behind$staged$modified$untracked$renamed$deleted$conflicted$stashed]($style))";
        conflicted = "[!](magenta)";
        ahead = "[up [\${count}](bold white)](green)";
        behind = "[dn [\${count}](bold white)](red)";
        diverged = "[up [\${ahead_count}](bold white) dn [\${behind_count}](bold white)](magenta)";
        untracked = "[?](yellow)";
        stashed = "[s](dimmed white)";
        modified = "[*](orange)";
        staged = "[+\${count}](cyan)";
        renamed = "[>](blue)";
        deleted = "[-](red)";
      };

      # Language modules — just "lang version" with color, no decorative symbols
      deno = {
        format = " [deno $version]($style)";
        version_format = "\${raw}";
        style = "green bold";
      };

      lua = {
        format = " [lua \${version}]($style)";
        version_format = "\${raw}";
        style = "bold yellow";
      };

      nodejs = {
        format = " [node ($version)]($style)";
        version_format = "\${raw}";
        style = "bold green";
        detect_files = [
          "package-lock.json"
          "yarn.lock"
        ];
        detect_folders = [ "node_modules" ];
        detect_extensions = [ ];
      };

      python = {
        format = " [py \${version}]($style)";
        version_format = "\${raw}";
        style = "bold yellow";
      };

      ruby = {
        format = " [rb \${version}]($style)";
        version_format = "\${raw}";
        style = "bold red";
      };

      rust = {
        format = " [rs $version]($style)";
        version_format = "\${raw}";
        style = "bold orange";
      };

      package = {
        format = " [pkg $version]($style)";
        version_format = "\${raw}";
        style = "bold yellow";
      };

      swift = {
        format = " [sw \${version}]($style)";
        version_format = "\${raw}";
        style = "bold red";
      };

      aws = {
        disabled = true;
        format = " [aws $profile $region]($style)";
        style = "bold blue";
      };

      buf.format = " [buf $version]($style)";

      c.format = " [c ($version(-$name))]($style)";

      cpp.format = " [c++ ($version(-$name))]($style)";

      conda.format = " [conda $environment]($style)";

      pixi.format = " [pixi $version ($environment)]($style)";

      dart.format = " [dart ($version)]($style)";

      docker_context.format = " [docker $context]($style)";

      elixir.format = " [elixir $version OTP $otp_version]($style)";

      elm.format = " [elm ($version)]($style)";

      golang.format = " [go ($version)]($style)";

      haskell = {
        format = " [hs ($version)]($style)";
      };

      java.format = " [java (\${version})]($style)";

      julia.format = " [jl ($version)]($style)";

      memory_usage.format = " [mem \${ram}( \${swap})]($style)";

      nim.format = " [nim ($version)]($style)";

      nix_shell = {
        style = "bold blue";
        format = "[nix($state)]($style)";
        impure_msg = "[:impure](bold dimmed red)";
        pure_msg = "[:pure](bold dimmed green)";
        unknown_msg = "";
      };

      spack.format = " [spack $environment]($style)";
    };
  };

  # ── Atuin (shell history) ──────────────────────────────────────────────
  programs.atuin = {
    enable = true;
    enableZshIntegration = true;

    settings = {
      dotfiles.enabled = true;
      enter_accept = true;
      sync.records = true;
    };
  };

  # ── Zoxide (smart cd) ─────────────────────────────────────────────────
  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;

  };

  # ── Fzf ────────────────────────────────────────────────────────────────
  programs.fzf = {
    # atuin owns Ctrl-R; fzf's history widget would shadow it (home-manager warns).
    historyWidget.command = "";
    enable = true;
    enableZshIntegration = true;

  };

  # ── Direnv (auto-load project environments) ─────────────────────────
  programs.direnv = {
    enable = true;
    enableZshIntegration = true;
    nix-direnv.enable = true;
  };

  # ── Nix-index (pre-built database + command-not-found handler) ─────
  programs.nix-index = {
    enable = true;
    enableZshIntegration = true;
  };
  programs.nix-index-database.comma.enable = true;
}
