---
name: safe-git
description: >-
  Rules for git commands that can destroy work: force pushes, pushes that delete remote
  branches, reset --hard, clean -f, checkout or restore of the whole tree, forced branch
  deletes, renames and resets (branch -D, -M, -f, checkout -B, switch -C), stash drop and
  clear, reflog expiry and gc --prune=now, filter-branch and other whole-history rewrites, and skipping the
  repository's commit checks with --no-verify. Use before running or suggesting any of these; when the user
  asks to force-push, discard or throw away changes, start over, or delete a branch; when a
  push is rejected as non-fast-forward; when a pre-commit or pre-push check fails; and when
  asked to undo, clean up, squash, rewrite or reset git history or the working tree. Not for
  read-only git (status, log, diff), ordinary commits, merges or creating branches.
allowed-tools: Read Glob Grep
---

# Safe git

Some git commands destroy work that no remote can give back. Before running one, stop and use
the safe alternative below. If only the destructive form will do, tell the user the exact
command and what it would destroy (the uncommitted files, or the commits it would overwrite or
orphan), and run it only after they say yes. If the user already asked for that exact command,
still say what it will destroy and confirm once. Never reword, split, chain or script a command
to get around this guidance.

## Protected branches

Treat these as shared: `main`, `master`, `trunk`, `develop`, `development`, `production`, `prod`,
`staging`, `stable`, `release`, `release/*`, `release-*`, `releases/*`, `hotfix/*`, and any branch
the repository's documentation or branch protection names. Find the current branch with
`git branch --show-current`.

## The rules

| Command | Why it is dangerous | Do this instead |
|---|---|---|
| a push with `--force`, `-f`, or a `+` refspec | overwrites commits someone else pushed | a push with `--force-with-lease` and `--force-if-includes`, and only on your own branch (see below) |
| any force push, `--force-with-lease` included, to a protected branch | rewrites history everyone has pulled | push a new branch and open a pull request |
| a push with `--delete`, or a refspec with an empty source (`origin :branch`), to a protected branch | removes a shared branch | ask the user |
| a push with `--mirror`, `--prune`, or `--all` combined with `--force`; a forced `:` (matching) or wildcard refspec | deletes or rewrites many remote refs at once | push the one branch you mean |
| `git reset --hard` | discards every uncommitted change to tracked files; unstaged edits cannot be recovered | `git stash push --include-untracked` first; or `git reset --keep <commit>`, which keeps local changes and refuses if the reset would overwrite them; or `git reset --soft <commit>` to move the branch only |
| `git clean -f`, `-fd`, `-fdx` | deletes untracked files, which git never had (`-x` also deletes ignored files, such as local-only files) | `git clean -n` to list them, then delete specific files by name |
| `git checkout .`, `git checkout -- .`, `git restore .`, wildcard pathspecs | discards unstaged edits to every file under the path (`git checkout HEAD -- .` and `git restore --staged --worktree .` discard staged changes too) | `git stash push --include-untracked`, or restore single files by name; `git restore --staged .` only unstages and is safe |
| `git checkout -f`, `git switch -f`, `--discard-changes` | discards edits to switch branch | commit or stash first |
| `git branch -D`, `git branch -d -f` | deletes unmerged commits | `git branch -d` (refuses unless merged) |
| `git branch -M`, `git branch -C`, `git branch -f <protected>`, `git checkout -B <protected>`, `git switch -C <protected>` | overwrites, moves or resets a branch | `git branch -m` or `-c`; never reset a protected branch |
| `git stash drop`, `git stash clear` | deletes saved work | leave stashes; `git stash list` shows them |
| a forced `git rm` (with `-f`) of the whole tree or a wildcard | deletes files with uncommitted changes | remove files by name |
| `git reflog expire --expire=now`, `git reflog delete`, `git gc --prune=now`, `git prune` | erases the only way back after a mistake | leave the reflog and objects to expire on their own |
| `git filter-branch` or any other tool that rewrites a repository's whole history; deleting a ref directly | rewrites or deletes refs directly | a decision for the user |
| `git worktree remove --force` | deletes the worktree's uncommitted changes | commit or stash, then remove without `--force` |
| `git commit --no-verify` or `-n`; `--no-verify` on a push, merge, pull or rebase; switching the checks off with an environment variable or a git option | skips the repository's pre-commit and pre-push checks | fix what the checks report |

A dry run is always fine: a push with `--dry-run` (or `-n`) and `git clean -n`. Note that
`-n` means a dry run only for those two: for `git commit`, `-n` is `--no-verify`.

## Force-pushing your own branch

A bare `--force-with-lease` only checks that the remote branch still matches your
remote-tracking branch (`origin/<branch>`). If that remote-tracking branch moved
without you looking at it, for example because another tool refreshed it, that check passes and the push can still overwrite commits you never saw.
Add `--force-if-includes`, which also refuses unless the remote tip is
already part of your local history, or name the commit you expect to replace:
pass `--force-with-lease=<branch>:<expected-sha>` when pushing `<branch>` to `origin`.

## When a push is rejected

"Updates were rejected because the tip of your current branch is behind its remote
counterpart" means the remote branch has commits yours does not. Refresh `origin/<branch>`,
then compare with `git log --oneline HEAD..origin/<branch>` to see them.

- If they are someone else's work, rebase onto `origin/<branch>` (or merge it), resolve any conflicts,
  check that the tests still pass, and push again. Do not force.
- If they are only the old versions of commits you amended or rebased yourself, on your own
  branch, push with `--force-with-lease` and `--force-if-includes`. On a protected branch,
  push a new branch and open a pull request instead.

## When something was already lost

Use the `recover` skill. The reflog of this clone records where `HEAD` and each branch pointed;
entries for commits that are no longer on any branch can expire after 30 days by default
(`gc.reflogExpireUnreachable`), the rest after 90. A dropped stash survives only as an
unreachable commit until garbage collection prunes it. Do not run `git gc` while recovering.
