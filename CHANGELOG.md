# Changelog

## 1.0.0 — 2026-12-19

First release, in two editions.

Directory edition (`plugin/`, Markdown skills only):

- `safe-git`: the rules for git commands that destroy work, each with its safe alternative:
  force pushes (`--force-with-lease --force-if-includes` on your own branch only, never on a
  protected one), remote deletes, `--mirror` and `--prune`, `reset --hard`, `clean -f`,
  `checkout .` and `restore .`, forced checkout and switch, `branch -D`/`-M`/`-C`,
  `checkout -B`/`switch -C` on protected branches, `stash drop`/`clear`, wildcard `rm -f`,
  reflog expiry and `gc --prune=now`, history rewriting, and skipping hooks (`--no-verify`,
  `HUSKY=0`, `core.hooksPath`). Destructive commands run only after the user's explicit yes,
  even when the user asked for them. A rejected push is checked with `git log HEAD..@{upstream}`
  before choosing between rebasing and a leased force push.
- `recover`: finds lost commits, branches, stashes and staged changes with the HEAD reflog and
  `git fsck --unreachable`, notes how long each kind survives, and restores onto a new branch.

Full edition (repository root, local install):

- `PreToolUse` hook in plain bash (starts no other program) that blocks all of the above before it
  runs. It looks through quoting, chains, subshells, command and process substitutions,
  here-documents, comments and `sudo`/`env`/`timeout`/`xargs`/`eval`/`ssh`/`bash -c` wrappers, and
  follows `cd` and `git -C` to find the current branch.
- Options: `enabled`, `protected_branches`.
- 173 hook scenarios, run in CI on Linux, macOS (bash 3.2) and Windows (Git Bash).
