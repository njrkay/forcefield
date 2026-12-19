# Forcefield

**Guides Claude away from git commands that destroy work, and helps get lost work back.**

Coding agents run git all day, and most of it is harmless. A few commands are not: a force push
that overwrites a teammate's commits on `main`, a `reset --hard` that throws away an afternoon of
uncommitted edits, a `clean -fdx` that deletes files git never saw. Forcefield gives Claude the
rules for those commands and the safe alternative to each, and a recovery procedure for when
work was lost anyway.

> Git is a trademark of the Software Freedom Conservancy. This is an independent project, not
> affiliated with the Git project or Anthropic.

## Skills

| Skill | What it does |
|---|---|
| `/forcefield:safe-git` | Claude uses it before force pushes, resets, cleans, discarding changes, deleting branches or stashes, rewriting history or skipping hooks, and when a push is rejected or a commit check fails. It names the danger and the safe command (for example `--force-with-lease --force-if-includes` on your own branch instead of `--force`, `git stash push --include-untracked` before a reset), treats `main`, `release/*` and similar branches as protected, and asks for your explicit yes before anything destructive. |
| `/forcefield:recover` | Finds lost commits, branches, stashes and staged changes with the reflog and `git fsck`, shows them to you, and restores them on a new branch. |

## Install

From the directory in Claude: **Customize → Plugins**, search for *Forcefield*.

## Use it

1. "Clean up this branch and push it." On your own branch Claude pushes with
   `--force-with-lease --force-if-includes`; on a protected branch it suggests a new branch and
   a pull request, and forces only if you explicitly confirm.
2. "The push was rejected, just force it." Claude shows what is on the remote that you do not
   have and what forcing would overwrite, offers a rebase, and forces only after you confirm.
3. "I ran reset --hard and lost my last three commits."
4. "I dropped a stash by mistake."

## Limits

These are instructions for Claude, not a lock: they guide what Claude runs and suggests, but
nothing in this plugin blocks a command, whether Claude or you run it. A stricter edition with a
`PreToolUse` hook that refuses these commands outright is in the root of the repository for local
installation (`claude --plugin-dir`).

## What the plugin reads, runs, writes, and sends

The plugin is Markdown only: it contains no code and runs nothing itself. When the skills apply,
Claude runs ordinary git commands in your repository (`git status`, `git reflog`, `git log`,
`git fsck`, and, after you agree, `git branch` or `git stash apply` to restore work), asking
first as your permission settings require. Nothing is sent anywhere by the plugin. See
[PRIVACY.md](https://github.com/njrkay/forcefield/blob/main/PRIVACY.md).

## Contact

https://github.com/njrkay/forcefield/issues

## License

MIT, see [LICENSE](LICENSE).
