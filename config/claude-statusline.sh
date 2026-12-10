#!/usr/bin/env bash
# Claude Code status line: model · effort │ context │ plan limits │ git │ session.
# Claude Code pipes the session JSON on stdin (https://code.claude.com/docs/en/statusline);
# linked to ~/.config/claude/statusline.sh by modules/shared/home/claude-code.nix.

input=$(cat)

# jq -b: Windows jq ends lines in CRLF, leaving a CR in the last segment; a no-op elsewhere.
# One jq pass. Fields are joined with the unit separator, not tabs: read collapses
# runs of whitespace delimiters, which would shift fields after an empty one.
IFS=$'\x1f' read -r model effort pct tokens five seven dir name mid fraw sraw fres sres < <(
    jq -rb '[
    .model.display_name // "?",
    .effort.level // "",
    (.context_window.used_percentage // 0 | floor),
    (.context_window.total_input_tokens // 0 | floor),
    (.rate_limits.five_hour.used_percentage // "" | if . == "" then . else floor end),
    (.rate_limits.seven_day.used_percentage // "" | if . == "" then . else floor end),
    .workspace.current_dir // .cwd // "",
    .session_name // "",
    .model.id // "",
    .rate_limits.five_hour.used_percentage // "",
    .rate_limits.seven_day.used_percentage // "",
    .rate_limits.five_hour.resets_at // "",
    .rate_limits.seven_day.resets_at // ""
  ] | map(tostring) | join("\u001f")' <<<"$input"
)

paint() { printf '\033[%sm%s\033[0m' "$1" "$2"; }
sep=$(paint 2 ' │ ')

# Context: tokens in the window, and the percentage of the auto-compact window
# (of the full window when none applies) used. Yellow from 150k tokens or 50%,
# red from 300k or 75%, near compaction (when to hand off).
color=32
if ((tokens >= 300000 || pct >= 75)); then
    color=31
elif ((tokens >= 150000 || pct >= 50)); then
    color=33
fi
out="$(paint 36 "$model")"
[ -n "$effort" ] && out+=" $(paint 2 "$effort")"
out+="$sep$(paint "$color" "ctx ${pct}% $((tokens / 1000))k")"

limit() { # label percent
    [ -z "$2" ] && return
    local c=2
    if (($2 >= 90)); then c=31; elif (($2 >= 70)); then c=33; fi
    printf '%s' "$(paint "$c" "$1 $2%")"
}
limits="$(limit 5h "$five")"
[ -n "$seven" ] && limits+="${limits:+ }$(limit 7d "$seven")"
[ -n "$limits" ] && out+="$sep$limits"

# Plan-utilisation log, for calibrating plan choice against measured usage.
# TSV, one line per change: UTC time, host, model id, 5h %, 7d %, 5h reset, 7d reset
# (resets are epoch seconds; any field may be empty). % are unrounded. Best effort.
log_limits() {
    [ -z "$fraw$sraw" ] && return
    local ld="${XDG_STATE_HOME:-$HOME/.local/state}/claude" now host row
    row="$fraw	$sraw	$fres	$sres"
    [ "$row" = "$(cat "$ld/rate-limits.last" 2>/dev/null)" ] && return
    mkdir -p "$ld" || return
    host=$(hostname -s 2>/dev/null || hostname)
    now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    printf '%s\t%s\t%s\t%s\n' "$now" "$host" "$mid" "$row" >>"$ld/rate-limits.tsv" &&
        printf '%s\n' "$row" >"$ld/rate-limits.last"
}
log_limits 2>/dev/null || true

# Git: branch, dirty file count, unpushed commits. --no-optional-locks keeps this
# from taking index.lock while the session runs its own git commands.
if [ -n "$dir" ] && branch=$(git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null ||
    git -C "$dir" rev-parse --short HEAD 2>/dev/null); then
    dirty=$(git --no-optional-locks -C "$dir" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    ahead=$(git -C "$dir" rev-list --count '@{upstream}..HEAD' 2>/dev/null || echo 0)
    git_part="$branch"
    ((dirty > 0)) && git_part+=" $(paint 33 "●$dirty")"
    ((ahead > 0)) && git_part+=" $(paint 35 "↑$ahead")"
    out+="$sep$git_part"
fi

[ -n "$name" ] && out+="$sep$(paint 2 "${name:0:32}")"
printf '%s\n' "$out"
