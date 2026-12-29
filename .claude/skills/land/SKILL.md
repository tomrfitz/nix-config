---
name: land
description: Shape the dirty working tree into topic commits built from hunks, gate each commit on exactly the staged tree, and push only when asked. Run only when the user asks to commit or land work.
---

# Land

Turn the dirty tree into a short series of topic-coherent commits on `main`.
No landing branches: the reflog is the rollback,
and CI runs on pushes to `main` and on pull requests,
so a pushed branch on its own gets none.
Amending unpushed commits is fine.

## 1. Survey and propose

- `git status --short`, `git diff --stat`, `git stash list`,
  `git log --oneline '@{upstream}..HEAD'`.
- Group the changes by topic: one module, feature or fix per commit.
  A file can span topics; split it by hunk.
  Docs travel with their change:
  the AGENTS.md and TODO.md hunks that describe a change go in
  that change's commit, not one of their own.
- Propose the commit list
  (subjects in the repo's `area: summary` style, files and hunks for each)
  and wait for the user's OK.
  A request that already settles it
  ("commit everything", "/land and push", or a tree with one topic)
  is that OK: state the list in a line and go on.

## 2. Stage one commit

- Start from a clean index: `git reset -q` (keeps the working tree).
  Stale pre-staged snapshots must not leak into a commit.
- Don't use intent-to-add (`git add -N`):
  it trips the pre-commit hook's stash/restore.
  New files stay untracked until their commit.
- Whole files when a file is one topic: `git add <file>`.
- One topic's hunks from a mixed file:
  `git diff -U0 <file> > <scratch>/f.patch`, keep only that topic's hunks,
  then `git apply --cached --unidiff-zero <scratch>/f.patch`.
  Check that the remaining hunks still apply to the working tree.
- Never `git add .` or `-A` while scratch files sit in the tree.

## 3. Gate exactly the staged tree

The working tree still holds later commits' changes, so gate the index,
not the worktree:

```bash
(
set -euo pipefail
gate=$(realpath "$(mktemp -d)")
git checkout-index -a --prefix="$gate/"
for h in fortis lenis; do nix eval --raw "path:$gate#darwinConfigurations.$h.system" >/dev/null; done
for h in trfnix trfwsl; do nix eval --raw "path:$gate#nixosConfigurations.$h.config.system.build.toplevel" >/dev/null; done
nix build --no-link "path:$gate#checks.aarch64-darwin.formatting"
) && echo "gate: pass"
```

Only `gate: pass` means it passed.
Don't pipe the gate through `head` or `tail`, which hides the exit code.
Fix and restage until it passes.

## 4. Commit, then repeat

- Commit with an imperative subject of about 50 characters,
  adding a body only when it explains why.
  Commits are signed by default.
  On fortis signing goes through 1Password's `op-ssh-sign`
  (`modules/darwin/home/git.nix`); if it fails because 1Password is locked
  ("failed to fill whole buffer"),
  ask the user to unlock it. lenis signs with its own key through `ssh-keygen`
  (`modules/darwin/home/headless.nix`).
  Never commit with `--no-gpg-sign`.
- Before the first commit, back up the worktree
  (`rsync -a --exclude .git ./ <scratch>/tree/`).
  After each commit,
  `diff -rq --exclude .git --exclude .direnv --exclude .rumdl_cache . <scratch>/tree/`
  must list only files the hook's formatter rewrote: proof that its stash and
  restore lost nothing (`rsync -n` without `-v` prints nothing, so it proves
  nothing).
- Back to step 2 for the next topic.
  The last commit leaves the tree clean,
  apart from deliberately uncommitted files.

## 5. Push only if asked

Push when the user asked for it: `git push`.
Then watch the pushed tip's Check run with this script, not a hand-written loop
(a background Bash call, which notifies when it exits):

```bash
sha=$(git rev-parse HEAD)
for _ in $(seq 24); do
  id=$(gh run list --commit "$sha" --workflow Check --json databaseId -q '.[0].databaseId')
  [ -n "$id" ] && break
  sleep 5
done
[ -n "$id" ] || { echo "no Check run for $sha"; exit 1; }
gh run watch "$id" --exit-status --compact --interval 15 >/dev/null
echo "Check $id: exit $?"
```

`gh run list --commit` matches only a full SHA:
a short one returns an empty list and exit 0,
so a loop waiting on it never ends.
The script fails loudly when no run appears,
and `gh run watch --exit-status` turns the run's result into the exit code.
Report the commits (short SHA and subject) and CI status.
