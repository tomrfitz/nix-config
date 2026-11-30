# AGENTS.md — modules/nixos/system

Repo-wide rules are in the root `AGENTS.md`.

## Rex

On the Macs the Rex app, installed by hand,
runs the server and bundles the `rex` CLI; nix installs neither.
A Linux host that lists `modules/nixos/system/rex.nix` in `flake.nix` (`trfwsl`)
runs a personal server from Rex's own flake (input `rex`, the preview channel
the app follows): a systemd user service of the login user
(`journalctl --user -u rex`), kept across logouts by lingering, with a tailnet
node of its own, `<host>-rex`, as the app has on each Mac.

- Personal mode is what upstream recommends for a single-user machine
  ([server modes](https://www.superlogical.com/rex/docs/linux/server-modes)).
  The flake's NixOS module runs the other two,
  a shared server as a `rex` account and a root login server.
- The node is enrolled by hand, once per host:
  after the first switch `rex server status` prints a sign-in link,
  and the server keeps the login in its state directory.
  An untagged node admits only the account that enrolled it.
  A tagged one has no owner and answers every caller 403
  until the server runs with `tailscale.allowTailnetMembers`
  (the Macs' app: Settings > Server > Tailscale),
  which admits whoever the tailnet policy lets reach the node.
  `lenis-rex` and `trfwsl-rex` carry `tag:server`:
  the app's setting covers the first, `rex.nix` the second.
  The server's log names the cause ("owner-only access admits nobody").
- Clients add the host themselves:
  `rex hosts add <host> https://<host>-rex.<tailnet>.ts.net` for the CLI,
  and Add Remote Host… in the app, which doesn't read the CLI's list.
- A switch never restarts the server, which would end every session:
  after a lock bump moves Rex, `systemctl --user restart rex` picks it up.
- The module's home-manager half is imported on every host (`mkHM`).
  Its lingering warning prints at every eval of a host that runs the server;
  `users.users.<user>.linger` in `rex.nix` already answers it.
