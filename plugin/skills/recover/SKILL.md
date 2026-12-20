---
name: recover
description: >-
  Recover git work that looks lost: commits gone after a reset, rebase, amend or deleted branch;
  a dropped or cleared stash; a branch that was force-pushed over; uncommitted changes after a
  checkout or restore. Use when the user says commits, a branch, a stash or changes disappeared,
  or asks how to undo a reset, rebase, force push or branch delete. Not for merge conflicts,
  routine git questions, or recovering files that were never added to git.
argument-hint: "[what was lost]"
allowed-tools: Read Glob Grep
---

# Recover lost git work

Find the lost work, show it to the user, and restore it on a **new** branch so nothing else
moves. Work read-only until the user has seen what you found. Before any command that changes
something (a new branch, `git stash apply`, copying a file back), say what it will do and wait
for the user's go-ahead.

## 1. Pin down what was lost

Ask only if it is not clear from the conversation: what disappeared (commits, a branch, a stash,
uncommitted edits, untracked files), roughly when, and the last command run before it vanished.
Then pick the matching section. Untracked files deleted by `git clean` or `rm` were never in git:
say plainly that git cannot bring them back, and suggest the editor's local history, an IDE's
"local history" view, a backup, or the operating system's recycle bin.

## 2. Commits gone after reset, rebase, amend, or a deleted branch

The reflog of this clone records every position `HEAD` and each branch had. Entries for
commits that are no longer on any branch can expire after 30 days by default
(`gc.reflogExpireUnreachable`), the rest after 90, so act before the next `git gc` if the loss
is old. The reflog is local: it is not pushed, and a server's bare repository usually has none.

```bash
git reflog --date=relative -n 30          # where HEAD has been
git reflog show <branch> -n 30            # where one branch has been (if it still exists)
```

Find the entry just before the destructive step (`reset: moving to`, `rebase (start)`,
`commit (amend)`, `checkout: moving from`). Show the user that commit with
`git log --oneline -5 <sha>` and `git show --stat <sha>`, then restore it on a new branch:

```bash
git branch recovered/<short-name> <sha>
```

A deleted branch prints its last commit when deleted (`Deleted branch x (was abc1234)`); search
the conversation or terminal output for it first. Deleting a branch also deletes that branch's
own reflog, so look in the `HEAD` reflog for `checkout: moving from <branch>` or commits made
on it.

## 3. A dropped or cleared stash

A dropped stash is an unreachable commit until garbage collection prunes it (by default
unreachable objects older than two weeks, `gc.pruneExpire`), so recover it before any `git gc`.

```bash
git fsck --unreachable | grep commit                 # candidate commits
git log --merges --no-walk --format='%h %cr %s' <sha> <sha> ...
git stash apply <sha>                                # or: git branch recovered/stash <sha>
```

Stash commits are merge commits whose subject reads `WIP on <branch>: ...` or
`On <branch>: <message>`; show the user `git stash show -p <sha>` before applying.
## 4. A branch that was force-pushed over

Any clone that had a copy of the branch before the force push still has the old tip in the reflog of
its remote-tracking branch:

```bash
git reflog show origin/<branch> -n 20
```

Anyone who had pulled the branch also has the old commits in their local branch or its reflog,
and a hosting service often shows the old commit in the pull request's history. Recover on a
new branch and open a pull request; do not force-push the shared branch back without the user
agreeing, because others may have pulled the overwritten version already.

## 5. Uncommitted changes after checkout, restore or reset --hard

Edits that were never staged are not in git. After `git checkout .` or `git restore .`, staged
changes are still in the index: check `git diff --cached` before anything else. After
`git reset --hard`, edits that had been staged (`git add`) survive as dangling blobs:

```bash
git fsck --lost-found        # copies dangling blobs to .git/lost-found/other/ (and commits to .git/lost-found/commit/)
```

This writes only inside `.git/lost-found/`. The blobs have no file names: Grep them for text
you know was in the file, show the user the match, then copy it back. If nothing was staged,
point the user to their editor's local history.

## 6. Avoid losing it again

Point to the `safe-git` skill's table for the command that caused the loss, and name the safe
alternative in one line.

## 7. Report

Say what was found, where it was restored (branch name or file), and anything that could not be
recovered and why. Do not delete the recovery branch or run `git gc` afterwards.
