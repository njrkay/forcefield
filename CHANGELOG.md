# Changelog

## 0.1.1 — 2026-12-19

Directory edition (`plugin/`):

- `safe-git`: recommends `--force-with-lease --force-if-includes` and explains why a bare lease
  can be defeated by a background fetch; a rejected push is now checked with
  `git log HEAD..@{upstream}` before choosing between rebasing and a leased force push.
- `safe-git`: corrected what `reset --hard`, `checkout .` and `restore .` discard, what
  `reset --keep` does, and that `-n` is a dry run for `push` and `clean` but `--no-verify` for
  `commit`. Added `branch -C`, `checkout -B`/`switch -C` on protected branches, forced matching
  or wildcard refspecs, and `--no-verify` on `merge`, `pull` and `rebase`. Destructive commands
  are run only after the user's explicit yes, also when the user asked for them.
- `recover`: corrected reflog retention (unreachable entries can expire after 30 days, not 90),
  noted that deleting a branch deletes its reflog, switched the dropped-stash search to
  `git fsck --unreachable` with a `--merges` filter, and added checking `git diff --cached`
  after `checkout .` or `restore .`.
- README and plugin description no longer suggest the instructions-only edition blocks
  commands.

Full edition (repository root):

- Hook: now checks command substitutions inside double quotes and unquoted here-documents,
  process substitutions, and substitutions used as redirection targets; blocks forced pushes
  with the matching (`:`) or a wildcard refspec, `git branch -C`, `checkout -B`/`switch -C` on a
  protected branch, `--no-verify` on `merge`/`pull`/`rebase`/`am`, and `export HUSKY=0` earlier
  in the same command line; `git restore --source <tree>` no longer reads the tree as a path.
- Block messages for force pushes and `reset --hard` give the corrected advice above.
- PRIVACY.md now covers both editions.
- 173 hook scenarios.

## 0.1.0 — 2026-12-19

First release.

- `PreToolUse` hook (plain bash, starts no other program) that blocks destructive git commands:
  plain force pushes, force pushes and deletes on protected branches, `--mirror`, `--prune`,
  `reset --hard`, `clean -f`, discarding all uncommitted changes, forced checkout and switch,
  forced branch deletes and renames, `stash drop`/`clear`, wildcard `rm -f`, reflog expiry,
  `gc --prune=now`, `prune`, `filter-branch`/`filter-repo`, `update-ref -d`, forced worktree
  removal, and skipping hooks (`--no-verify`, `HUSKY=0`, `core.hooksPath`).
- Looks through quoting, chains, subshells, here-documents, comments and `sudo`/`env`/`timeout`/
  `xargs`/`eval`/`ssh`/`bash -c` wrappers; follows `cd` and `git -C` to find the current branch.
- `recover` skill for lost commits, branches, stashes and staged changes.
- Options: `enabled`, `protected_branches`.
- 138 hook scenarios, run in CI on Linux, macOS (bash 3.2) and Windows (Git Bash).
