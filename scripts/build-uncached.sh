#!/usr/bin/env bash
# Build the derivations of a system configuration that no configured cache
# has, keeping only those whose name matches an allowlist, without realising the
# system itself. CI runs this for fortis (.github/workflows/check.yml, the
# darwin job) so the expensive, free builds land in Cachix; lenis shares them,
# since what it installs is a subset of fortis's:
#   - Not the whole system: realising fortis on a fresh runner fetches
#     ~19.5 GiB unpacked just to assemble it, while each allowlisted build
#     pulls in only its own inputs.
#   - An allowlist rather than everything uncached: unfree apps repackaged from
#     vendor downloads (Hydra builds no unfree packages) are uncached too, and
#     a public cache must not redistribute them. They are also just downloads,
#     so caching them saves the Mac nothing.
#   - The unfree guard: the allowlist matches top-level names only, and
#     building one also builds its uncached dependencies, whatever their name.
#     Before building, the script lists every derivation the build would
#     produce and refuses (exit 1, nothing built, so cachix-action has nothing
#     to push) if any is unfree. A .drv carries no licence, so the unfree names
#     come from a second evaluation of the configuration with nixpkgs'
#     allowUnfree off and an allowUnfreePredicate that allows everything but
#     traces each unfree package it is asked about. That evaluation must reach
#     the same system derivation, or a package that reads config.allowUnfree
#     changed the graph and the trace may miss some; the guard fails then too.
#     It sees packages of the configuration's own nixpkgs (home-manager shares
#     it); a flake input that builds with its own nixpkgs is not traced.
#
# Usage: build-uncached.sh [--list] <flake>#<configuration> <name-regex> [nix args...]
#   <configuration> is a nix-darwin or NixOS configuration, such as
#   .#darwinConfigurations.fortis; its config.system.build.toplevel is scanned.
#   --list   print the selection and the guard's verdict, build nothing
set -euo pipefail

usage='usage: build-uncached.sh [--list] <flake>#<configuration> <name-regex> [nix args...]'
list_only=false
if [[ ${1-} == --list ]]; then
    list_only=true
    shift
fi
configuration=${1:?$usage}
pattern=${2:?$usage}
shift 2
installable="${configuration}.config.system.build.toplevel"

# The derivations a dry run of the given installables reports it would build.
to_build() {
    nix build --dry-run "$@" 2>&1 |
        awk '/will be built:/ { f = 1; next } /will be fetched/ { f = 0 } f { print $1 }'
}
# /nix/store/<hash>-<name>.drv -> <name>
drv_name() {
    sed -E 's|^/nix/store/[a-z0-9]+-||; s|\.drv$||'
}

# A dry run asks the substituters what this store would have to build.
uncached=$(to_build "$@" "$installable")
selected=$(
    printf '%s\n' "$uncached" |
        awk -v re="^(${pattern})" '{ n = $0; sub(/^\/nix\/store\/[a-z0-9]+-/, "", n); sub(/\.drv$/, "", n); if (n ~ re) print $0 }'
)
total=$(printf '%s\n' "$uncached" | grep -c . || true)
count=$(printf '%s\n' "$selected" | grep -c . || true)

echo "==> ${total} uncached derivations, ${count} allowlisted:"
printf '%s\n' "$selected" | sed -E 's|^/nix/store/[a-z0-9]+-|    |; s|\.drv$||'

if [[ $count -eq 0 ]]; then
    if [[ -n ${GITHUB_STEP_SUMMARY-} ]]; then
        printf '%s uncached derivations, none allowlisted.\n' "$total" >>"$GITHUB_STEP_SUMMARY"
    fi
    exit 0
fi

# Everything building the selection would produce: the selection and its
# uncached dependencies.
# shellcheck disable=SC2046 # one argument per derivation
closure=$(to_build "$@" $(printf '%s\n' "$selected" | sed 's/$/^*/'))
closure_count=$(printf '%s\n' "$closure" | grep -c . || true)

echo "==> Unfree guard: tracing unfree packages of ${configuration}"
# shellcheck disable=SC2016 # Nix, not shell
guard_expr='
c:
let
  traced = c.extendModules {
    modules = [
      ({ lib, ... }: {
        nixpkgs.config = lib.mkForce (
          c.config.nixpkgs.config
          // {
            allowUnfree = false;
            allowUnfreePredicate =
              p:
              builtins.trace "unfree-guard: ${p.name or "${p.pname or "?"}-${p.version or "?"}"}" true;
          }
        );
      })
    ];
  };
  want = c.config.system.build.toplevel.drvPath;
  got = traced.config.system.build.toplevel.drvPath;
in
if want == got then
  "same"
else
  "differs: ${got} (want ${want})"
'
guard_log=$(mktemp)
trap 'rm -f "$guard_log"' EXIT
verdict=$(nix eval --raw --no-eval-cache "$@" "$configuration" --apply "$guard_expr" 2>"$guard_log") || {
    cat "$guard_log" >&2
    echo "error: unfree guard: tracing evaluation failed" >&2
    exit 1
}
if [[ $verdict != same ]]; then
    echo "error: unfree guard: with allowUnfree off the system derivation ${verdict}," >&2
    echo "  so a package reads config.allowUnfree and the trace may be incomplete." >&2
    exit 1
fi
unfree_names=$(sed -n 's/^.*unfree-guard: //p' "$guard_log" | sort -u)
unfree_count=$(printf '%s\n' "$unfree_names" | grep -c . || true)
offenders=$(
    printf '%s\n' "$closure" |
        while read -r drv; do
            [[ -n $drv ]] || continue
            name=$(printf '%s\n' "$drv" | drv_name)
            if grep -qxF -- "$name" <<<"$unfree_names"; then
                printf '%s\n' "$name"
            fi
        done
)
echo "==> ${closure_count} derivations to build, checked against ${unfree_count} unfree packages"

if [[ -n $offenders ]]; then
    echo "error: unfree guard: building the allowlist would build unfree derivations," >&2
    echo "  which cachix-action would push to the public cache:" >&2
    printf '%s\n' "$offenders" | sed 's/^/    /' >&2
    echo "  Narrow the allowlist so nothing selected depends on them." >&2
    if [[ -n ${GITHUB_STEP_SUMMARY-} ]]; then
        printf 'Unfree guard refused the build: %s\n' "$(tr '\n' ' ' <<<"$offenders")" >>"$GITHUB_STEP_SUMMARY"
    fi
    exit 1
fi

if [[ -n ${GITHUB_STEP_SUMMARY-} ]]; then
    printf '%s uncached derivations, %s allowlisted and built (%s with dependencies, none unfree).\n' \
        "$total" "$count" "$closure_count" >>"$GITHUB_STEP_SUMMARY"
fi
if $list_only; then
    exit 0
fi
# --keep-going: one broken package shouldn't keep the rest out of the cache.
# shellcheck disable=SC2046 # one argument per derivation
nix build --no-link --keep-going "$@" $(printf '%s\n' "$selected" | sed 's/$/^*/')
