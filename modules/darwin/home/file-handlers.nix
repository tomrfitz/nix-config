{
  pkgs,
  lib,
  config,
  ...
}:
let
  # Default app per filename extension, keyed on bundle ids because the apps
  # live in the nix store. Neither nix-darwin nor home-manager has an option
  # for LaunchServices handlers (checked 2026-12-01), so duti applies the
  # table on every switch, which also takes back types an app claims when it
  # updates (Ghostty, kitty, Zed). To hand files to another app, change the
  # bundle id. Left out on purpose: html/htm (Velja) and bib (Zotero).
  # Everything goes to rex-open.nix's helper: text and code open in a Rex split
  # when the click came from Rex, GUI-only types (pdf-tools does not work in a
  # tty) always in a daemon frame. org.gnu.Emacs itself can't take them:
  # LaunchServices sends the event to the frameless daemon, which drops it.
  terminalTypes = [
    # Prose and notes
    "md"
    "markdown"
    "org"
    "txt"
    "text"
    "rst"
    "tex"
    "log"
    # Data and config
    "csv"
    "tsv"
    "json"
    "jsonc"
    "jsonl"
    "yaml"
    "yml"
    "toml"
    "ini"
    "conf"
    "cfg"
    "xml"
    "kdl"
    # Code
    "nix"
    "py"
    "sh"
    "bash"
    "zsh"
    "fish"
    "lua"
    "el"
    "js"
    "mjs"
    "cjs"
    "jsx"
    # macOS types .ts as an MPEG-2 transport stream, so .ts video goes too.
    "ts"
    "tsx"
    "rs"
    "go"
    "c"
    "h"
    "cc"
    "cpp"
    "hpp"
    "java"
    "sql"
    "m"
    "diff"
    "patch"
  ];
  # Documents (pdf-tools in init.el)
  guiTypes = [ "pdf" ];
  handlers = lib.genAttrs (terminalTypes ++ guiTypes) (_: config.rexOpen.bundleId);

  duti = lib.getExe pkgs.duti;
  timeout = lib.getExe' pkgs.coreutils "timeout";
  # duti's settings-file format: one `bundle-id .ext role` line per type.
  settings = pkgs.writeText "file-handlers.duti" (
    lib.concatLines (lib.mapAttrsToList (ext: id: "${id} .${ext} all") handlers)
  );
in
{
  imports = [ ./rex-open.nix ];

  rexOpen.extensions = terminalTypes;
  rexOpen.guiExtensions = guiTypes;

  # Sets only the types whose handler differs, and logs each change. Not
  # `duti <file>`, which ignores failures. A failure warns rather than failing
  # the switch: an app may not be registered yet on a first activation.
  # `duti -s` can hang, probably on macOS asking the user to confirm the
  # change (lenis, 2026-12). The first timeout ends the loop, so an unattended
  # switch loses 30 s, not 30 s per type.
  home.activation.fileHandlers = lib.hm.dag.entryAfter [ "copyApps" ] ''
    while read -r id ext role; do
      current=$(${duti} -x "$ext" 2>/dev/null | sed -n 3p) || true
      if [[ $current != "$id" ]]; then
        noteEcho "file handler: $ext ''${current:-none} -> $id"
        rc=0
        run ${timeout} 30 ${duti} -s "$id" "$ext" "$role" || rc=$?
        if (( rc == 124 )); then
          warnEcho "duti got no answer for $ext in 30 s; skipping the remaining file handlers"
          break
        elif (( rc != 0 )); then
          warnEcho "duti could not make $id the handler for $ext"
        fi
      fi
    done < ${settings}
  '';
}
