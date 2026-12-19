---
name: recover
description: >-
  Recover git work that looks lost: commits gone after a reset, rebase, amend or deleted branch;
  a dropped or cleared stash; a branch that was force-pushed over; uncommitted changes after a
  checkout or restore. Also explains why Forcefield blocked a git command and what to run instead.
  Use when the user says commits, a branch, a stash or changes disappeared, asks how to undo a
  reset, rebase, force push or branch delete, or asks why a git command was blocked. Not for
  merge conflicts, routine git questions, or recovering files that were never added to git.
argument-hint: "[what was lost]"
allowed-tools: Read Glob Grep
---

# Recover lost git work

Find the lost work, show it to the user, and restore it on a **new** branch so nothing else
moves. Work read-only until the user has seen what you found. Every command below that changes
anything asks for permission first; say what it will do before running it.

## 1. Pin down what was lost

Ask only if it is not clear from the conversation: what disappeared (commits, a branch, a stash,
uncommitted edits, untracked files), roughly when, and the last command run before it vanished.
Then pick the matching section. Untracked files deleted by `git clean` or `rm` were never in git:
say plainly that git cannot bring them back, and suggest the editor's local history, an IDE's
"local history" view, a backup, or the operating system's recycle bin.

## 2. Commits gone after reset, rebase, amend, or a deleted branch

The reflog records every position `HEAD` and each branch had for about 90 days.

```bash
git reflog --date=relative -n 30          # where HEAD has been
git reflog show <branch> -n 30            # where one branch has been
```

Find the entry just before the destructive step (`reset: moving to`, `rebase (start)`,
`commit (amend)`, `checkout: moving from`). Show the user that commit with
`git log --oneline -5 <sha>` and `git show --stat <sha>`, then restore it on a new branch:

```bash
git branch recovered/<short-name> <sha>
```

A deleted branch prints its last commit when deleted (`Deleted branch x (was abc1234)`); search
the conversation or terminal output for it before going to the reflog.

## 3. A dropped or cleared stash

A dropped stash is an unreachable commit until garbage collection removes it.

```bash
git fsck --no-reflogs --unreachable | grep commit
git log --oneline --no-walk <sha> <sha> ...   # stash commits read "WIP on <branch>" or "On <branch>: <message>"
git stash apply <sha>                          # or: git branch recovered/stash <sha>
```

## 4. A branch that was force-pushed over

On the machine that pushed, the reflog of the remote-tracking branch still has the old tip:

```bash
git reflog show origin/<branch> -n 20
```

Anyone else who had pulled the branch also has the old commits in their reflog. Recover on a
new branch and open a pull request; do not force-push the shared branch back without the user
agreeing, because others may have pulled the overwritten version already.

## 5. Uncommitted changes after checkout, restore or reset --hard

Edits that were never staged are not in git. Edits that were staged (`git add`) exist as blobs:

```bash
git fsck --lost-found        # writes dangling blobs to .git/lost-found/other/
```

Read the files in `.git/lost-found/other/` with Read and Grep to find the right content, then
copy it back. If nothing was staged, point the user to their editor's local history.

## 6. Why Forcefield blocked a command

Forcefield blocks git commands that destroy work which cannot be recovered from a remote. Each
block message names the safer command. The common ones:

| Blocked | Run instead |
|---|---|
| `git push --force`, `+refspec` | `git push --force-with-lease` (not on protected branches) |
| force push or delete on `main`, `release/*` … | push a new branch and open a pull request |
| `git reset --hard` | `git stash push --include-untracked`, then reset; or `git reset --keep` |
| `git clean -f` | `git clean -n` to list, then delete files by name |
| `git checkout .`, `git restore .` | `git stash push --include-untracked` |
| `git branch -D` | `git branch -d` (refuses unless merged) |
| `git stash drop` / `clear` | leave the stash; `git stash list` shows it |
| `--no-verify`, `HUSKY=0`, `core.hooksPath` | fix what the hooks report |

Never work around a block by rewording the command, splitting it, or putting it in a script. If
the user wants the blocked command anyway, tell them they can run it themselves in their own
terminal, or turn Forcefield off in the plugin options.

## 7. Report

Say what was found, where it was restored (branch name or file), and anything that could not be
recovered and why. Do not delete the recovery branch or run `git gc` afterwards.
