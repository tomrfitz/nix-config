#!/bin/bash
# Block live-system mutations — the user runs those, not the agent:
# nh darwin|os switch|rollback, nh os boot|test,
# darwin-/nixos-rebuild switch|boot|test|activate and generation switches
# (-G, --switch-generation, --rollback), locally or over ssh. Dry-run forms
# (build, dry-build, --list-generations) stay allowed.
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
# The handoff is looked for in the raw text, so one inside $(…) or an
# expanding heredoc still counts. `.` counts only in command position, not
# after `)`: in prose, `). Next` would read as the builtin and unblank the
# rest. A double-quoted string is blanked except for the bodies of its
# unescaped $(…) (one level of nesting) and `…`, which run. Known gap: a
# regex can't follow quotes nested inside $(…), so a command after an inner
# quoted word there goes unseen; a shell parser (shfmt --to-json) would.
COMMAND=$(echo "$INPUT" | jq -r '
  def sep: "(^|[;&|()`\\n])\\s*";
  .tool_input.command // ""
  | if test(sep + "(sudo\\s+)?(env\\s+)?((ba|z|da|k)?sh|eval|ssh|xargs|source)(\\s|$)")
       or test("(^|[;&|(`\\n])\\s*(sudo\\s+)?\\.\\s+\\S")
    then gsub("[\"'"'"']"; ";")
    else
      gsub("<<-?\\s*(?<q>[\"'"'"']?)(?<t>[A-Za-z_][A-Za-z0-9_]*)\\k<q>(?<rest>[^\\n]*)\\n[\\s\\S]*?\\n[\\t ]*\\k<t>(?=\\n|$)";
           "<<HEREDOC\(.rest)")
      | gsub("(?<s>'"'"'[^'"'"']*'"'"'|\"(?:[^\"\\\\]|\\\\[\\s\\S])*\")";
             if (.s | startswith("\""))
             then "Q" + ([.s | scan("(?:^|[^\\\\])(?:\\$\\(((?:[^()]|\\([^()]*\\))*)\\)|`([^`]*)`)") | .[] | select(. != null)
                          | ";(" + gsub("'"'"'[^'"'"']*'"'"'"; "Q") + ")"] | join(""))
             else "Q" end)
    end') || COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command') # fail closed

# Match at the start of the command or after a shell separator, so compound
# invocations (cd … && nh darwin switch) are caught and a mention mid-sentence
# is not. An `ssh host [opts]` prefix counts too.
if echo "$COMMAND" | grep -qE '(^|[;&|()`])\s*(ssh\s+[^;&|]*\s)?(sudo\s+)?(nh(\s+(-e|--elevation-strategy)\s+\S+|\s+-\S+)*\s+(darwin|os)(\s+(-e|--elevation-strategy)\s+\S+|\s+-\S+)*\s+(switch|rollback)\b|nh(\s+(-e|--elevation-strategy)\s+\S+|\s+-\S+)*\s+os(\s+(-e|--elevation-strategy)\s+\S+|\s+-\S+)*\s+(boot|test)\b|(darwin|nixos)-rebuild\s+(switch|boot|test|activate)\b|(darwin|nixos)-rebuild\b[^;&|`)]*\s(-G|--switch-generation|--rollback)([^A-Za-z-]|$))'; then
    echo "Live-system mutation blocked: 'nh … switch|rollback', 'darwin-/nixos-rebuild switch|boot|test|activate' and generation switches (-G, --rollback) activate the system, and the user runs those. Validate with 'just check' or 'just eval'; if the change needs applying, give the user the command." >&2
    exit 2
fi

exit 0
