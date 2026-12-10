# Lunch Money for Claude Code: akutishevsky/lunchmoney-mcp, built from a
# pinned tag, loaded only by sessions started in `financeDir`. Imported by
# desktop.nix.
#
# The server needs its API token at startup, and the token lives only in
# 1Password, so each process that loads the server asks for Touch ID. Scoping
# it to one folder keeps that prompt out of every other session (the
# per-launch prompt is part of why kagi was cut; see TODO.md, 2026-09-03).
#
# Privacy: transaction-level data may be read in a session but must not
# persist. Before any transaction or recurring-item tool runs, the session is
# marked, and from then on writes to agent memory and to the notes repo are
# denied. That mirrors Claude's Personal Finance, whose chats stay out of
# memory. Bash is checked by substring, so it is a guard, not a sandbox.
# The guard fails closed: if a hook cannot mark or check the session, errors
# or times out, the call it guards is blocked. Marks live in XDG state, not
# TMPDIR, so they outlast a reboot and a resumed session stays marked.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  financeDir = "${config.home.homeDirectory}/Documents/finance";
  bin = "${config.home.profileDirectory}/bin";
  marks = "${config.xdg.stateHome}/claude-lunchmoney-taint";

  server = pkgs.buildNpmPackage (finalAttrs: {
    pname = "lunchmoney-mcp";
    version = "4.0.1";
    src = pkgs.fetchFromGitHub {
      owner = "akutishevsky";
      repo = "lunchmoney-mcp";
      tag = "mcpb-${finalAttrs.version}";
      hash = "sha256-wDN/dHoR3syfNTy8QHpzqSZDvwSgl8m5xEdd7W+HYeg=";
    };
    npmDepsHash = "sha256-gpt3ayaN94TKAA5kc/4Bj1d8+sQ+i4uVKNk/5ghwVa0=";
    meta.mainProgram = "lunchmoney-mcp";
  });

  lunchmoney-mcp = pkgs.writeShellApplication {
    name = "lunchmoney-mcp";
    runtimeInputs = [ pkgs._1password-cli ];
    # The "Lunch Money" API credential in the Personal vault, by ID: IDs survive
    # renames, and "Personal" is ambiguous to the CLI (the built-in Private
    # vault shares the name). The Private vault's "Lunch Money" is the web
    # login, not this token.
    text = ''
      LUNCHMONEY_API_TOKEN=$(op read --no-newline "op://d2kparnm4436vrbora6wnty6pm/5ocgbbek4giyja3ogukbqwl54e/credential")
      export LUNCHMONEY_API_TOKEN
      # attach_file_to_transaction reads any path it is given unless confined.
      export LUNCHMONEY_ATTACHMENTS_DIR=${lib.escapeShellArg financeDir}
      exec ${lib.getExe server} "$@"
    '';
  };

  # Hook command, PreToolUse: `taint` marks the session before a transaction
  # tool runs, so a failed mark blocks the read; `check` denies a memory or
  # notes write from a marked session. Any error exits 2, which blocks the
  # call even where `onFailure` is not honoured.
  lunchmoney-guard = pkgs.writeShellApplication {
    name = "lunchmoney-guard";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      if [[ ''${1-} == taint ]]; then
        why="it could not mark this session as holding Lunch Money transaction data"
      else
        why="it could not tell whether this session has read Lunch Money transaction data"
      fi
      trap 'rc=$?; if ((rc != 0)); then
        echo "lunchmoney-guard ''${1-} failed, so this call is blocked: $why." >&2
        exit 2
      fi' EXIT
      input=$(cat)
      marks=${lib.escapeShellArg marks}
      session=$(jq -er '.session_id | strings | select(test("^[A-Za-z0-9_-]+$"))' <<<"$input")
      mark="$marks/$session"
      # A searchable directory makes a missing mark mean "unmarked", not
      # "unreadable".
      mkdir -p "$marks"
      [[ -x $marks ]] || exit 1
      case "$1" in
        taint) touch "$mark" ;;
        check)
          [[ -e $mark ]] || exit 0
          target=$(jq -r '.tool_input | .file_path // .notebook_path // .command // ""' <<<"$input")
          case "$target" in
            */memory/* | *agent-memory* | *MEMORY.md* | *Documents/notes* | *\$NOTES*)
              jq -n '{hookSpecificOutput: {
                hookEventName: "PreToolUse",
                permissionDecision: "deny",
                permissionDecisionReason: "This session has read Lunch Money transaction data, so it may not write to agent memory or notes."
              }}'
              ;;
          esac
          ;;
        *) exit 1 ;;
      esac
    '';
  };

  mcpConfig.mcpServers.lunchmoney.command = "${bin}/lunchmoney-mcp";

  tool = name: "mcp__lunchmoney__${name}";
  guard = verb: {
    type = "command";
    command = "${bin}/lunchmoney-guard ${verb}";
    timeout = 5;
    # Block the guarded call when the hook fails or times out (v2.1.295+);
    # ref: https://code.claude.com/docs/en/hooks
    onFailure = "block";
  };
  settings = {
    enabledMcpjsonServers = [ "lunchmoney" ];
    permissions = {
      allow = [ (tool "get_*") ];
      ask = map tool [
        "delete_*"
        "remove_budget"
        "update_transactions_bulk"
        "update_account_settings"
        "update_user_settings"
        "update_user_account_settings"
      ];
    };
    hooks.PreToolUse = [
      {
        matcher = "mcp__lunchmoney__.*(transaction|recurring).*";
        hooks = [ (guard "taint") ];
      }
      {
        matcher = "Write|Edit|MultiEdit|NotebookEdit|Bash";
        hooks = [ (guard "check") ];
      }
    ];
  };

  # Written as plain files, not home.file links: ~/Documents syncs to iCloud,
  # which does not carry symlinks into the nix store.
  files = {
    ".mcp.json" = pkgs.writeText "lunchmoney-mcp.json" (builtins.toJSON mcpConfig);
    ".claude/settings.json" = pkgs.writeText "lunchmoney-settings.json" (builtins.toJSON settings);
  };
in
{
  home.packages = [
    lunchmoney-mcp
    lunchmoney-guard
  ];

  home.activation.lunchmoneyFinanceDir = lib.hm.dag.entryAfter [ "writeBoundary" ] (
    lib.concatStrings (
      lib.mapAttrsToList (path: src: ''
        target=${lib.escapeShellArg "${financeDir}/${path}"}
        if ! cmp -s ${src} "$target"; then
          run install -Dm644 ${src} "$target"
        fi
      '') files
    )
  );

  # Carry marks made before 2026-12-10 out of TMPDIR, which a reboot clears.
  # Drop once every Mac has switched: TODO.md, Deferred.
  home.activation.lunchmoneyTaintMarks = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    # The old hook wrote to its own ''${TMPDIR:-/tmp}: check each candidate.
    for tmp in ${lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''"$(/usr/bin/getconf DARWIN_USER_TEMP_DIR)"''} "''${TMPDIR:-/tmp}" /tmp; do
      legacy=''${tmp%/}/claude-lunchmoney-taint
      [[ $tmp == /* && -d $legacy ]] || continue
      run mkdir -p ${lib.escapeShellArg marks}
      run find "$legacy" -maxdepth 1 -type f -user "$(id -u)" \
        -exec cp -p -t ${lib.escapeShellArg marks} {} +
    done
  '';
}
