#!/bin/bash
# Sample commands for block-rebuild.sh: run `bash .claude/hooks/block-rebuild.test.sh`.
# Agents can run this file safely: the hook checks the command line, not the
# commands this script pipes through it.
HOOK="$(dirname "$0")/block-rebuild.sh"
fail=0

check() { # expected-exit command
    jq -n --arg c "$2" '{tool_input:{command:$c}}' | "$HOOK" 2>/dev/null
    got=$?
    if [ "$got" != "$1" ]; then
        echo "FAIL (want $1, got $got): $2"
        fail=1
    fi
}

# Real switches: blocked.
check 2 'nh darwin switch'
check 2 'nh os switch --refresh'
check 2 'sudo darwin-rebuild switch --flake .'
check 2 'nixos-rebuild boot'
check 2 'sudo nixos-rebuild test'
check 2 'darwin-rebuild activate'
check 2 'cd ~/nix-config && nh darwin switch .'
check 2 'just check; nh darwin switch'
check 2 'git pull || sudo nixos-rebuild switch'
check 2 'true | nh os switch'
check 2 'echo $(nh darwin switch)'
check 2 'echo `nixos-rebuild switch`'
check 2 $'just check\nnh darwin switch'
check 2 "bash -c 'nh darwin switch'"
check 2 'sh -c "cd x && sudo nixos-rebuild switch"'
check 2 "eval 'nh os switch'"
check 2 "ssh lenis 'nh darwin switch --refresh'"
check 2 'ssh -t lenis sudo darwin-rebuild switch'
check 2 $'ssh lenis <<EOF\nnh darwin switch\nEOF'
check 2 $'bash <<\'EOF\'\nnixos-rebuild switch\nEOF'

# Searches and mentions: allowed.
check 0 'rg -n "nh darwin switch|nixos-rebuild switch" .'
check 0 "grep -rE '(darwin-rebuild switch|nh os switch)' ."
check 0 "rg 'nh (darwin|os) switch' modules/"
check 0 'grep -n "nixos-rebuild switch" AGENTS.md | head'
check 0 'echo "run: cd x; nh darwin switch"'
check 0 'git commit -m "docs: mention nh darwin switch"'
check 0 $'git commit -F - <<\'EOF\'\nNote\nnh darwin switch\n(sudo nixos-rebuild boot)\nEOF'
check 0 $'cat > notes.md <<EOF\nnh os switch\nEOF\njust check'
check 0 'nh darwin build'
check 0 'darwin-rebuild build --flake .'
check 0 'nixos-rebuild dry-build'
check 0 'darwin-rebuild --list-generations'
check 0 'just check'

[ "$fail" = 0 ] && echo "block-rebuild: all tests passed"
exit "$fail"
