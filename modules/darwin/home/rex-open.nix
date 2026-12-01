{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.rexOpen;

  # Cmd-click on a path in a Rex pane hands the file to macOS, and Rex has no
  # click hook (checked 2026-12-01), so the handler itself must tell where the
  # click came from: Rex frontmost means a split beside the pane running
  # terminal Emacs, anything else falls through to GUI Emacs. The pane runs
  # this script again with --pane, so no path is ever quoted through the shell.
  # Escape hatch for testing: REX_OPEN_ANYWHERE=1 skips the frontmost check.
  guiPattern = lib.concatMapStringsSep "|" (e: "*.${e}") cfg.guiExtensions;
  rex-open = pkgs.writeShellApplication {
    name = "rex-open";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      config.services.emacs.package
    ];
    text = ''
      # The same outcome whoever launched it: a click from the Rex app has none
      # of the session variables that a shell inside Rex would pass along.
      unset REX_BLOCK REX_SESSION REX_SERVER REX_CLIENT

      # Launched from an app bundle, so PATH has no Rex CLI, which lives in
      # the Rex app's data directory.
      rex=$(command -v rex || true)
      : "''${rex:=$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex}"

      # One line per run for debugging clicks; kept to its newest ~50 KB
      # once it passes 100 KB.
      logfile=$HOME/Library/Logs/rex-open.log
      front=
      client=
      log() {
        mkdir -p "''${logfile%/*}"
        if [[ $(stat -c %s "$logfile" 2>/dev/null || echo 0) -gt 102400 ]]; then
          tail -c 51200 "$logfile" | tail -n +2 > "$logfile.tmp" && mv "$logfile.tmp" "$logfile"
        fi
        {
          printf '%s front=%s client=%s %s' "$(date -Is)" "''${front:-?}" "''${client:-none}" "$1"
          printf ' %q' "''${@:2}"
          echo
        } >> "$logfile"
      }

      # Elisp that visits each path (the first ends up shown) with wrapped lines.
      visit() {
        realpath -m -- "$@" |
          jq -Rsr '
          "(dolist (f (reverse (list " + (split("\n")[:-1] | map(@json) | join(" ")) + ")))
             (find-file f)
             (unless (derived-mode-p (quote pdf-view-mode) (quote doc-view-mode) (quote image-mode))
               (visual-line-mode 1)))"'
      }

      if [[ ''${1-} == --pane ]]; then
        shift
        exec emacsclient -nw --eval "$(visit "$@")"
      fi

      # A GUI frame from the running daemon, never a second Emacs.app process;
      # only without a daemon does `open` start one. The first argument is the
      # reason, for the log.
      fallback() {
        local reason=$1
        shift
        log "gui: $reason" "$@"
        err=$(emacsclient -c -n --eval "(progn $(visit "$@") (select-frame-set-input-focus (selected-frame)))" 2>&1 >/dev/null) && exit 0
        # A live daemon that errored (an unreadable file, say) is not a reason
        # for `open -b org.gnu.Emacs`: LaunchServices would hand the event to
        # that frameless daemon or start a second Emacs. Only a daemon that is
        # down gets it.
        if emacsclient -e t >/dev/null 2>&1; then
          log "emacsclient error: $err" "$@"
          osascript -e 'display notification "Emacs could not open the file; see ~/Library/Logs/rex-open.log" with title "rex-open"' || true
          exit 1
        fi
        log "no daemon, open -b" "$@"
        exec open -b org.gnu.Emacs "$@"
      }

      # iCloud may have evicted a file to a dataless placeholder. Nothing here
      # may trigger the download by reading (EDEADLK, "Resource deadlock
      # avoided", from the launchd-started daemon, and from agent shells too;
      # checked 2026-12-01), but `brctl download` asks iCloud directly. Wait
      # up to 10 s for the file to become readable.
      for f in "$@"; do
        [[ -f $f ]] || continue
        head -c1 -- "$f" >/dev/null 2>&1 && continue
        /usr/bin/brctl download "$f" >/dev/null 2>&1 || true
        for _ in {1..50}; do
          head -c1 -- "$f" >/dev/null 2>&1 && continue 2
          sleep 0.2
        done
        log "could not read (iCloud download?)" "$f"
        osascript -e 'display notification "Could not read the file; see ~/Library/Logs/rex-open.log" with title "rex-open"' || true
      done

      # Types that need a GUI frame (pdf-tools does not work in a tty) never split.
      for f in "$@"; do
        case ''${f,,} in
          ${guiPattern}) fallback "gui-only type" "$@" ;;
        esac
      done

      front=$(lsappinfo info -only bundleid "$(lsappinfo front)" | sed -n 's/.*bundleID="\(.*\)"/\1/p' || true)
      if [[ -z ''${REX_OPEN_ANYWHERE-} && $front != com.superlogical.rex ]]; then
        fallback "rex not frontmost" "$@"
      fi

      client=$("$rex" client ls --json 2>/dev/null | jq -r '
        first(.clients[] | select(.info.kind == "app" and .info.platform == "macos"
          and .connection_state == "connected") | .client_id) // empty') || true
      [[ -n $client ]] || fallback "no connected Mac client" "$@"

      # Every block of every session: `block ls` wants one session.
      blocks() {
        local id
        "$rex" session ls --json | jq -r '.sessions[].session_id' | while read -r id; do
          "$rex" block ls -s "$id" --json | jq -r '.. | .block_id? | strings'
        done | sort -u
      }
      before=$(blocks) || fallback "could not list blocks" "$@"
      "$rex" -C "$client" "do" pane.split.right >/dev/null || fallback "split failed" "$@"

      # The split is asynchronous: poll up to 2 s for the new block.
      new=
      for _ in {1..20}; do
        new=$(comm -13 <(printf '%s\n' "$before") <(blocks) | head -n1) || true
        [[ -n $new ]] && break
        sleep 0.1
      done
      if [[ -z $new ]]; then
        # The split went through, so a shell pane may sit empty beside the
        # click; closing "the focused pane" blind could close the wrong one.
        osascript -e 'display notification "Split pane left open: new block not found" with title "rex-open"' || true
        fallback "split but no new block" "$@"
      fi

      log "pane $new" "$@"
      "$rex" send -b "$new" -- "exec $(printf '%q ' "$0" --pane "$@")"$'\n'
    '';
  };

  # An AppleScript applet is the least machinery that receives open-document
  # events (no Swift toolchain or Info.plist-only bundle can). Rebuilt
  # when the script's store path or the type list changes.
  app = "$HOME/Applications/Rex Open.app";
  applet = pkgs.writeText "rex-open.applescript" ''
    on open theFiles
      set args to ""
      repeat with f in theFiles
        set args to args & " " & quoted form of POSIX path of f
      end repeat
      do shell script (quoted form of "${lib.getExe rex-open}") & args & " >/dev/null 2>&1 &"
    end open
  '';
  documentTypes = builtins.toJSON [
    {
      CFBundleTypeName = "Text and code";
      CFBundleTypeRole = "Editor";
      LSHandlerRank = "Alternate";
      CFBundleTypeExtensions = cfg.extensions ++ cfg.guiExtensions;
    }
  ];
  inputsHash = builtins.hashString "sha256" "${applet}${documentTypes}${cfg.bundleId}";
in
{
  options.rexOpen = {
    bundleId = lib.mkOption {
      type = lib.types.str;
      default = "dev.tomrfitz.rex-open";
      readOnly = true;
      description = "Bundle id of the helper app that file-handlers.nix points types at.";
    };
    extensions = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Filename extensions that may open in a Rex split.";
    };
    guiExtensions = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Filename extensions that always open in a GUI frame.";
    };
  };

  config = {
    home.packages = [ rex-open ];

    # Warns rather than fails, like the duti step: osacompile and lsregister
    # are Apple's, and a broken helper must not block a switch.
    home.activation.rexOpenApp = lib.hm.dag.entryBefore [ "fileHandlers" ] ''
      stamp=${config.xdg.stateHome}/rex-open.stamp
      if [[ ! -d "${app}" || $(cat "$stamp" 2>/dev/null) != ${inputsHash} ]]; then
        noteEcho "building ${app}"
        {
          run mkdir -p "$HOME/Applications" ${config.xdg.stateHome} &&
          run rm -rf "${app}" &&
          run /usr/bin/osacompile -o "${app}" ${applet} &&
          plist="${app}/Contents/Info.plist" &&
          run /usr/bin/plutil -replace CFBundleIdentifier -string ${cfg.bundleId} "$plist" &&
          run /usr/bin/plutil -replace CFBundleName -string "Rex Open" "$plist" &&
          run /usr/bin/plutil -replace LSUIElement -bool true "$plist" &&
          run /usr/bin/plutil -replace CFBundleDocumentTypes -json '${documentTypes}' "$plist" &&
          run /usr/bin/codesign --force --sign - "${app}" &&
          run /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "${app}" &&
          echo ${inputsHash} > "$stamp"
        } || warnEcho "could not build ${app}"
      fi
    '';
  };
}
