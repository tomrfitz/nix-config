{
  config,
  pkgs,
  lib,
  isDarwin,
  isWSL,
  sshPublicKey,
  ...
}:
let
  socketPath =
    if isDarwin then
      "${config.home.homeDirectory}/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
    else
      "${config.home.homeDirectory}/.1password/agent.sock";
  # macOS ssh_config needs the path quoted when it contains spaces
  identityAgent = if isDarwin then "\"${socketPath}\"" else socketPath;
in
{
  # ── Session variables ──────────────────────────────────────────────────
  home.sessionVariables = lib.mkIf (isDarwin || isWSL) {
    SSH_AUTH_SOCK = socketPath;
  };

  # Export to systemd user environment so GUI apps can reach the agent
  systemd.user.sessionVariables = lib.mkIf (!isDarwin) {
    SSH_AUTH_SOCK = socketPath;
  };

  # ── SSH client: always use 1Password agent on macOS/WSL ────────────────
  # On plain NixOS, omit IdentityAgent so SSH falls back to SSH_AUTH_SOCK —
  # this preserves forwarded agents from SSH sessions while defaulting to
  # 1Password locally (via zsh envExtra).
  programs.ssh.settings."*".IdentityAgent = lib.mkIf (isDarwin || isWSL) identityAgent;

  # The agent also holds the NixDeploy deploy key and may offer it first;
  # GitHub then signs in as that key, which reaches only nix-config.
  # A headless Mac's own key (headless.nix) overrides this.
  programs.ssh.settings."github.com" = lib.mkIf (isDarwin || isWSL) {
    IdentityFile = lib.mkDefault "${pkgs.writeText "id_ed25519.pub" sshPublicKey}";
    IdentitiesOnly = lib.mkDefault true;
  };

  # ── WSL bridge ─────────────────────────────────────────────────────────
  # Bridge the 1Password Windows SSH agent to a Unix socket via
  # npiperelay + socat. Requires npiperelay.exe on the Windows side
  # (installed to C:\Users\<user>\.local\bin\npiperelay.exe).
  # 1Password answers only callers in the Windows desktop session, and a
  # Windows binary runs in the session of the WSL interop socket that starts it.
  # This service starts at boot with the session-0 socket, so each connection
  # uses a socket that answers (any WSL terminal on the desktop), cached.
  systemd.user.services."1password-ssh-agent-bridge" = lib.mkIf isWSL {
    Unit = {
      Description = "Bridge 1Password Windows SSH agent to Unix socket";
    };
    Install.WantedBy = [ "default.target" ];
    Service =
      let
        relay = pkgs.writeShellApplication {
          name = "1password-ssh-relay";
          runtimeInputs = [ pkgs.coreutils ];
          text = ''
            npiperelay="/mnt/c/Users/Thomas FitzGerald/.local/bin/npiperelay.exe"
            pipe=//./pipe/openssh-ssh-agent
            cache="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/1password-ssh-interop"

            # The agent answers REQUEST_IDENTITIES (11) with IDENTITIES_ANSWER (12).
            answers() {
              local type
              type=$({ printf '\0\0\0\1\13'; sleep 1; } |
                WSL_INTEROP=$1 timeout 3 "$npiperelay" -ei -s "$pipe" 2>/dev/null |
                head -c 5 | od -An -tu1 -j4 | tr -d ' ')
              [ "$type" = 12 ]
            }

            interop=$(cat "$cache" 2>/dev/null || true)
            if [ ! -S "$interop" ]; then
              interop=""
              # Newest first; 1_interop is a link to the boot instance's socket.
              while read -r _ s; do
                [ -L "$s" ] && continue
                if answers "$s"; then
                  interop=$s
                  echo "$s" >"$cache"
                  break
                fi
              done < <(stat -c '%Y %n' /run/WSL/*_interop | sort -rn)
            fi
            if [ -z "$interop" ]; then
              echo "no WSL interop socket reaches 1Password: open a WSL terminal on the Windows desktop" >&2
              exit 1
            fi
            WSL_INTEROP=$interop exec "$npiperelay" -ei -s "$pipe"
          '';
        };
        bridge = pkgs.writeShellScript "1password-ssh-bridge" ''
          ${pkgs.coreutils}/bin/rm -f "${socketPath}"
          ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "${socketPath}")"
          exec ${pkgs.socat}/bin/socat \
            UNIX-LISTEN:${socketPath},fork \
            EXEC:${lib.getExe relay},nofork
        '';
      in
      {
        Type = "simple";
        ExecStart = "${bridge}";
        Restart = "on-failure";
        RestartSec = 3;
      };
  };
}
