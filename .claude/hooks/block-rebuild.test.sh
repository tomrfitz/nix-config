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
check 2 'nh os rollback'
check 2 'nh darwin rollback'
check 2 'nh os boot .'
check 2 'sudo darwin-rebuild -G 42'
check 2 'darwin-rebuild --switch-generation 42'
check 2 'sudo nixos-rebuild --rollback switch'
check 2 'ssh lenis sudo darwin-rebuild -G42'
check 2 "ssh lenis 'sudo darwin-rebuild --rollback'"
check 2 'darwin-rebuild --rollback; true'
check 2 'nh os -v test'
check 2 'nh os -v rollback'
check 2 'nh darwin -v switch'
check 2 "log=\"\$(ssh lenis 'nh darwin switch')\""
check 2 'echo "$(nh darwin switch)"'
check 2 'log="$(cd "$repo" && ssh lenis sudo darwin-rebuild switch)"'
check 2 $'cat <<EOF\n$(ssh lenis sudo darwin-rebuild switch)\nEOF'
check 2 $'cat <<EOF\n$(source .envrc && nh darwin switch)\nEOF'
check 2 'log="$(cd "$repo" && source ./env && nh darwin switch)"'
check 2 '. ./env && nh darwin switch'
check 2 'nh -v os boot .'
check 2 'nh os -e auto rollback'
check 2 "ssh trfwsl 'nh os -e \"auto\" test'"
check 2 $'. settings && cat <<EOF\n$(nh darwin switch)\nEOF'
check 2 "echo \"'\$(nh darwin switch)'\""
check 2 'log="$(nh darwin switch . -H $(hostname -s))"'
check 2 $'cat <<EOF\n`. ./env && nh darwin switch`\nEOF'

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
check 0 'nh os build .'
check 0 $'cat > f.json <<\'EOF\'\n"tools (`nix build`). Never `darwin-rebuild switch` or `nh os rollback`"\nEOF\njq . f.json'
check 0 'echo "(done). then darwin-rebuild switch"'
check 0 'echo "Example: \`nh os switch\`"'
check 0 'nh -v os build .'
check 0 "rg -F '\$(nh darwin switch)' ."
check 0 "echo \"\$(rg '(nh darwin switch)' AGENTS.md)\""
check 0 'git commit -m "docs: $(date); nh darwin switch remains manual"'
check 0 "echo \"\$(rg -F '\$(nh darwin switch)' .)\""
check 0 'nh os -v help test'
check 0 'nh os -v build test-system'
check 0 "git commit -m 'Explain \`nh darwin switch\`'"
check 0 'just check'

[ "$fail" = 0 ] && echo "block-rebuild: all tests passed"
exit "$fail"
