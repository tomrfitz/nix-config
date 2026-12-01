{
  pkgs,
  lib,
  ...
}:
{
  imports = [
    ./zsh.nix
    ./git.nix
    ./file-handlers.nix
    ./rex-open.nix
  ];

  # ── Copy .app bundles so Spotlight can index them ────────────────────
  targets.darwin.linkApps.enable = false;
  targets.darwin.copyApps.enable = true;

  # ── macOS-specific packages ────────────────────────────────────────────
  home.packages = with pkgs; [
    container
    iina
  ];

  # ── macOS-specific session variables ───────────────────────────────────
  home.sessionVariables = {
    SCRNSHT = "$HOME/Documents/Screenshots/";
  };

  # ── SSH ──────────────────────────────────────────────────────────────
  # Apple's /etc/ssh/crypto.conf prepends classical P-256 KEX ahead of ML-KEM.
  # ~/.ssh/config is read first, so these values win over it.
  programs.ssh.settings."*" = {
    KexAlgorithms = "-ecdh-sha2-nistp256";
    HostKeyAlgorithms = "ssh-ed25519-cert-v01@openssh.com,ssh-ed25519";
  };

  # ── Karabiner-Elements ──────────────────────────────────────────────
  # Karabiner rewrites its config in-place (unlinking symlinks), so we
  # copy instead of symlinking to avoid home-manager backup conflicts.
  home.activation.karabiner = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if ! ${lib.getExe' pkgs.diffutils "cmp"} -s ${../../../config/karabiner.json} "$HOME/.config/karabiner/karabiner.json"; then
      run install -Dm600 ${../../../config/karabiner.json} "$HOME/.config/karabiner/karabiner.json"
    fi
  '';

}
