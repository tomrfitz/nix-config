{
  pkgs,
  lib,
  config,
  hostName,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
  notesPath = "${config.home.homeDirectory}/Documents/notes";
  notesRepo = "git@github.com:tomrfitz/notes.git"; # private
  # On macOS, keep git objects outside iCloud (same pattern as obsidian.nix)
  gitDir = if isDarwin then "${config.xdg.dataHome}/notes-git" else null;

  # Auto-commit, as obsidian-git did for the vault: commit whatever changed,
  # rebase onto what other writers (cloud agents) pushed, then push. It
  # touches the network only while local is ahead of the last-known remote
  # (an offline check), so 1Password's Touch ID prompt for the SSH key comes
  # only while there is something to send. A declined or failed push is
  # retried every interval until it lands, not left for the next edit. A
  # conflicting rebase is aborted and left for a manual pull, so a later run
  # never commits into a half-finished rebase. Unsigned, or each commit would
  # prompt too.
  # Not services.git-sync: it fetches on every run, so it would prompt every
  # interval even when nothing changed.
  notes-sync = pkgs.writeShellApplication {
    name = "notes-sync";
    runtimeInputs = [
      pkgs.git
      pkgs.openssh
    ];
    text = ''
      cd "${notesPath}"
      committed=
      if [ -n "$(git status --porcelain)" ]; then
        git add --all
        git -c commit.gpgsign=false commit --quiet \
          --message "Auto-commit from ${hostName} at $(date '+%Y-%m-%dT%H:%M')"
        committed=1
      fi
      # Offline: retry only while the branch the push updates is known and
      # behind. A branch never pushed goes out only with a fresh commit, and
      # a rebase conflict is not retried until HEAD moves (a new commit or a
      # manual pull); a transport or auth failure is.
      gitdir=$(git rev-parse --absolute-git-dir)
      conflict="$gitdir/notes-sync-conflict"
      if [ -z "$committed" ]; then
        dest="refs/remotes/origin/$(git symbolic-ref --short HEAD)"
        git rev-parse --quiet --verify "$dest" >/dev/null || exit 0
        [ -n "$(git rev-list -n1 "$dest..HEAD")" ] || exit 0
        [ "$(cat "$conflict" 2>/dev/null)" != "$(git rev-parse HEAD)" ] || exit 0
      fi
      if ! git pull --quiet --rebase origin HEAD; then
        if [ -d "$gitdir/rebase-merge" ] || [ -d "$gitdir/rebase-apply" ]; then
          git rebase --abort
          git rev-parse HEAD >"$conflict"
        fi
        exit 1
      fi
      rm -f "$conflict"
      git push --quiet origin HEAD
    '';
  };
in
{
  home.sessionVariables = {
    NOTES = "${notesPath}/";
  };

  home.packages = lib.optionals isDarwin [ notes-sync ];

  home.activation.notes-repo = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    NOTES="${notesPath}"

    if [ ! -d "$NOTES" ]; then
      mkdir -p "$NOTES"
      ${pkgs.git}/bin/git init \
        ${if gitDir != null then "--separate-git-dir=\"${gitDir}\"" else ""} \
        "$NOTES"
      verboseEcho "notes-repo: initialized new repo at $NOTES"
    fi
    # Only in a working repo: on a second Mac iCloud delivers the folder with
    # a .git file that names the first Mac's git dir, and git fails there.
    if ${pkgs.git}/bin/git -C "$NOTES" rev-parse --git-dir >/dev/null 2>&1 \
      && ! ${pkgs.git}/bin/git -C "$NOTES" remote get-url origin >/dev/null 2>&1; then
      ${pkgs.git}/bin/git -C "$NOTES" remote add origin "${notesRepo}"
    fi
  '';

  # Every 10 min while logged in. Run `notes-sync` to sync now.
  launchd.agents.notes-sync = lib.mkIf isDarwin {
    enable = true;
    config = {
      ProgramArguments = [ "${notes-sync}/bin/notes-sync" ];
      StartInterval = 600;
      ProcessType = "Background";
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/notes-sync.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/notes-sync.log";
    };
  };
}
