{
  hostName,
  user,
  ...
}:
{
  system.stateVersion = "26.05";
  networking.hostName = hostName;

  wsl = {
    enable = true;
    defaultUser = user;
    # No interop.register: WSL 2.9+ keeps its own .exe handler and makes
    # binfmt_misc read-only, so re-registering it only fails systemd-binfmt
    # and every switch (https://github.com/nix-community/NixOS-WSL/issues/1109).
  };

  trf.wsl.gpu.enable = true;

  # ── sops-nix: decrypt secrets from repo at activation ─────────────────
  sops = {
    defaultSopsFile = ../../secrets/trfwsl.yaml;
    defaultSopsFormat = "yaml";
    # A post-quantum key made by hand (AGENTS.md § Secrets): an SSH host key
    # only gives X25519, and one such recipient undoes the post-quantum ones.
    # Activation fails while the file is missing.
    age.keyFile = "/var/lib/sops-nix/key.txt";
    age.sshKeyPaths = [ ];
  };

  services.ollama.enable = true;

  # 16 jobs OOM-killed CUDA's cicc building ollama-cuda (auto-update, 2026-12-01).
  nix.settings = {
    max-jobs = 4;
    cores = 4;
  };

  # No homelab until trflab: Mullvad's split tunneling can't run on WSL's
  # 6.18 kernel. Last declaration: `git show 76e9d16:hosts/trfwsl/default.nix`.
}
