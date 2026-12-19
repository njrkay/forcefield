---
name: safe-git
description: >-
  Rules for git commands that can destroy work: force pushes, pushes that delete branches,
  reset --hard, clean -f, checkout or restore of the whole tree, forced branch deletes and
  renames, stash drop and clear, reflog expiry and gc --prune=now, filter-branch and
  filter-repo, and skipping hooks with --no-verify or HUSKY=0. Use before running or suggesting
  any of these, whenever a push is rejected as non-fast-forward, when a pre-commit or pre-push
  check fails, and when asked to undo, clean up, rewrite or reset git history or the working
  tree. Not for ordinary commits, pulls, merges or branch creation.
allowed-tools: Read Glob Grep
---

# Safe git

Some git commands destroy work that no remote can give back. Before running one, stop, use the
safe alternative below, and if only the destructive form will do, ask the user and wait for a
plain yes that names the command. Never reword, split, chain or script a command to get around
this guidance.

## Protected branches

Treat these as shared: `main`, `master`, `trunk`, `develop`, `development`, `production`, `prod`,
`staging`, `stable`, `release`, `release/*`, `release-*`, `releases/*`, `hotfix/*`, and any branch
the repository's documentation or branch protection names. Find the current branch with
`git branch --show-current`.

## The rules

| Command | Why it is dangerous | Do this instead |
|---|---|---|
| `git push --force`, `-f`, or a `+` refspec | overwrites commits someone else pushed | `git push --force-with-lease` (refuses if the remote moved), and only on your own branch |
| any force push, `--force-with-lease` included, to a protected branch | rewrites history everyone has pulled | push a new branch and open a pull request |
| `git push --delete`, `git push origin :branch` on a protected branch | removes a shared branch | ask the user |
| `git push --mirror`, `git push --prune`, `git push --all --force` | deletes or rewrites many remote refs at once | push the one branch you mean |
| `git reset --hard` | discards every uncommitted change, unrecoverably | `git stash push --include-untracked` first, or `git reset --keep`, or `git reset --soft` to move the branch only |
| `git clean -f`, `-fd`, `-fdx` | deletes untracked files, which git never had | `git clean -n` to list them, then delete specific files by name |
| `git checkout .`, `git checkout -- .`, `git restore .`, wildcard pathspecs | discards all uncommitted edits | `git stash push --include-untracked`, or restore single files by name |
| `git checkout -f`, `git switch -f`, `--discard-changes` | discards edits to switch branch | commit or stash first |
| `git branch -D`, `git branch -d -f` | deletes unmerged commits | `git branch -d` (refuses unless merged) |
| `git branch -M`, `git branch -f <protected>` | overwrites or moves a branch | `git branch -m`; never move a protected branch |
| `git stash drop`, `git stash clear` | deletes saved work | leave stashes; `git stash list` shows them |
| `git rm -f .` or a wildcard | deletes files with uncommitted changes | remove files by name |
| `git reflog expire --expire=now`, `git reflog delete`, `git gc --prune=now`, `git prune` | erases the only way back after a mistake | leave the reflog and objects to expire on their own |
| `git filter-branch`, `git filter-repo`, `git update-ref -d` | rewrites or deletes refs directly | a decision for the user |
| `git worktree remove --force` | deletes the worktree's uncommitted changes | commit or stash, then remove without `--force` |
| `git commit --no-verify` or `-n`, `git push --no-verify`, `HUSKY=0`, `git -c core.hooksPath=…` | skips the repository's checks | fix what the checks report |

A dry run (`git push --dry-run`, `git clean -n`) is always fine.

## When a push is rejected

"Updates were rejected because the tip of your current branch is behind" means someone else
pushed. Run `git pull --rebase` (or merge), resolve any conflicts, run the tests, and push again.
Do not force.

## When something was already lost

Use the `recover` skill: the reflog keeps every position of `HEAD` for about 90 days, and a
dropped stash survives as an unreachable commit until garbage collection.
