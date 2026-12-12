# Stand-in for modules kept outside this public repo. A Mac with a checkout at
# ~/Projects/nix-private builds with that instead: the rebuild commands pass
# --override-input private (see AGENTS.md § Private modules).
{
  outputs = _: {
    homeModules.default = { };
  };
}
