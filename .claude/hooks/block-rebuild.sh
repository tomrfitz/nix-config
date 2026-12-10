#!/bin/bash
# Block live-system mutations — the user runs those, not the agent:
# nh darwin|os switch and darwin-/nixos-rebuild switch|boot|test|activate,
# locally or over ssh. Dry-run forms (build, dry-build, --list-generations)
# stay allowed.
# PreToolUse hook — exit 2 blocks the command, stderr becomes the reason.
# Tests: .claude/hooks/block-rebuild.test.sh
#
# Scope, verified 2026-09-23: Claude Code's Bash tool gets no zsh aliases, so
# the nr* aliases can't run here and aren't matched. Every match exits 2, so
# the matching `ask` rules in .claude/settings.json never get to prompt; a
# hook returning `permissionDecision: "ask"` would prompt instead, even in
# auto mode.

INPUT=$(cat)

# Text inside quotes and heredoc bodies is data (a search pattern, a commit
# message), so blank it before matching: `rg "foo|nh darwin switch"` must
# pass. The exception is a command that hands text to another shell
# (sh/bash/zsh -c, eval, ssh, xargs, source): there quotes become separators
# and heredocs stay, so `ssh lenis 'sudo nixos-rebuild switch'` still blocks.
COMMAND=$(echo "$INPUT" | jq -r '
  def sep: "(^|[;&|()`\\n])\\s*";
  .tool_input.command // ""
  | if test(sep + "(sudo\\s+)?(env\\s+)?((ba|z|da|k)?sh|eval|ssh|xargs|source|\\.)(\\s|$)")
    then gsub("[\"'"'"']"; ";")
    else
      gsub("<<-?\\s*(?<q>[\"'"'"']?)(?<t>[A-Za-z_][A-Za-z0-9_]*)\\k<q>(?<rest>[^\\n]*)\\n[\\s\\S]*?\\n[\\t ]*\\k<t>(?=\\n|$)";
           "<<HEREDOC\(.rest)")
      | gsub("'"'"'[^'"'"']*'"'"'|\"(?:[^\"\\\\]|\\\\[\\s\\S])*\""; "Q")
    end') || COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command') # fail closed

# Match at the start of the command or after a shell separator, so compound
# invocations (cd … && nh darwin switch) are caught and a mention mid-sentence
# is not. An `ssh host [opts]` prefix counts too.
if echo "$COMMAND" | grep -qE '(^|[;&|()`])\s*(ssh\s+[^;&|]*\s)?(sudo\s+)?(nh\s+(darwin|os)\s+switch\b|(darwin|nixos)-rebuild\s+(switch|boot|test|activate)\b)'; then
    echo "Live-system mutation blocked: 'nh … switch' and 'darwin-/nixos-rebuild switch|boot|test|activate' activate the system, and the user runs those. Validate with 'just check' or 'just eval'; if the change needs applying, give the user the command." >&2
    exit 2
fi

exit 0
