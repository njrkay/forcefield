# Changelog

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
