# Forcefield

**Stops Claude from running git commands that destroy work.**

Coding agents run git all day, and most of it is harmless. A few commands are not: a force push
that overwrites a teammate's commits on `main`, a `reset --hard` that throws away an afternoon of
uncommitted edits, a `clean -fdx` that deletes files git never saw. Forcefield is a `PreToolUse`
hook that blocks exactly those commands before they run, and tells Claude the safe command to use
instead. A recovery skill helps get work back when something was lost anyway.

> Git is a trademark of the Software Freedom Conservancy. This is an independent project, not
> affiliated with the Git project or Anthropic.


## Two editions

This repository holds two editions of the plugin:

- **`plugin/`, the Claude directory edition.** Markdown skills only, with no hooks and no scripts,
  as the directory requires of publishers that are not Verified organizations. Install it from
  **Customize → Plugins** in Claude. See [plugin/README.md](plugin/README.md).
- **The repository root, the full edition** described below, with the bundled code. Install it
  locally with `claude --plugin-dir ./forcefield`.

## What it blocks

| Command | Why | What Claude is told to do instead |
|---|---|---|
| `git push --force`, `-f`, a `+refspec` | overwrites remote commits | `git push --force-with-lease --force-if-includes` |
| any force push, `--force-with-lease` included, to a protected branch | rewrites shared history | push a new branch, open a pull request |
| deleting a protected branch on the remote (`--delete`, `:branch`) | removes a shared branch | ask the user |
| `git push --mirror`, `--prune`, `--all --force`, a forced `:` (matching) or wildcard refspec | deletes or rewrites many remote refs | push the branch you mean |
| `git reset --hard` | discards uncommitted work | `git stash push --include-untracked` first, or `reset --keep` |
| `git clean -f` (any form without `-n`) | deletes untracked files for good | `git clean -n`, then delete by name |
| `git checkout .`, `git checkout -- .`, `git restore .`, wildcard pathspecs | discards every uncommitted change | stash, or restore single files |
| `git checkout -f`, `git switch -f`, `--discard-changes` | discards changes to switch branch | commit or stash first |
| `git branch -D`, `-d -f`, `-M`, `-C`, `--force` on a protected branch | loses unmerged commits or overwrites a branch | `git branch -d`, `-m`, `-c` |
| `git checkout -B`, `git switch -C` on a protected branch | resets a shared branch | check it out without resetting it |
| `git stash drop`, `git stash clear` | deletes stashes | leave them |
| `git rm -f .` and other wildcard force removals | deletes uncommitted changes | remove files by name |
| `git reflog expire --expire=now`, `reflog delete`, `gc --prune=now`, `prune` | erases the way back | leave the reflog alone |
| `git filter-branch`, `git filter-repo`, `update-ref -d` | rewrites or deletes refs directly | a decision for the user |
| `git worktree remove --force` | deletes a worktree's uncommitted changes | commit or stash first |
| `commit --no-verify` / `-n`; `--no-verify` on `push`, `merge`, `pull`, `rebase`, `am`; `HUSKY=0`; `-c core.hooksPath=` | skips the repository's checks | fix what the checks report |

Protected branches default to `main master trunk develop development production prod staging
stable release release/* release-* releases/* hotfix/*`; change them with the plugin's
**protected_branches** option (space- or comma-separated names or glob patterns).

Everything else goes through untouched: `git status`, `log`, `diff`, `fetch`, `pull`, `commit`,
`push` without force, `rebase`, `stash`, `reset --soft`, `clean -n`, and so on. Forcefield never
approves a command; when it has no objection, Claude Code's normal permission rules decide.

## Components

| Component | Where it runs | What it does |
|---|---|---|
| Hook (`hooks/forcefield.sh`) | Claude Code, Cowork | A `PreToolUse` hook on the Bash tool. Reads the command Claude is about to run, splits it into words the way the shell would (quotes, escapes, `&&`/`;`/`|` chains, subshells, here-documents, comments), looks inside command substitutions (also within double quotes and unquoted here-documents) and through `sudo`, `env`, `timeout`, `xargs`, `eval`, `ssh` and `bash -c` wrappers, and blocks the commands above. To tell whether a push targets a protected branch it reads the `.git/HEAD` file of the repository the command runs in (following `cd` and `git -C`). |
| `/forcefield:recover` (skill) | chat, Cowork, Claude Code | Finds and restores lost commits, branches, stashes and staged changes with the reflog and `git fsck`, always onto a new branch. Also triggers when you ask why a git command was blocked. |

## Install

The full edition is installed locally, from a checkout: `claude --plugin-dir ./forcefield`. The
Claude directory lists the Markdown-only edition from `plugin/` (**Customize → Plugins**, search
for *Forcefield*), which has no hook.

Requirements: a `bash` on the machine (macOS and Linux have one; on Windows, Git for Windows
provides Git Bash). The hook runs nothing else.

## Use it

Nothing to do: once installed, the hook is active in Claude Code and Cowork. When it blocks a
command, Claude sees the reason and the safer command and carries on with that. If you really do
want the blocked command, run it yourself in your terminal, or turn the hook off with the
plugin's **enabled** option (`/plugin configure forcefield@…` in Claude Code).

Example prompts for the skill:

1. "I ran reset --hard and lost my last three commits, can you get them back?"
2. "I dropped a stash by mistake."
3. "Someone force-pushed over the release branch; what did it have before?"
4. "Why did you refuse to run git clean?"

## Limits

The hook is a guard rail, not a security boundary.

- It sees only the command string. It cannot see inside a script file, a Makefile target, a git
  alias (`git nuke`), or a shell alias. Pre-existing aliases that wrap destructive commands are
  not blocked.
- It does not inspect the repository's state: `reset --hard` is blocked even in a clean tree,
  because the hook cannot know that without running git. Claude is told to stash first.
- It does not read git configuration, so a configured push refspec (`remote.<name>.push`, or
  `push.default=matching`) can make a plain `git push` update more branches than the command
  shows.
- Commands run through Claude Code's PowerShell tool on Windows are not checked; the hook is on
  the Bash tool.
- On Windows the hook needs Git Bash. Without a `bash`, Claude Code cannot start the hook and
  treats that as non-blocking, so commands run unchecked.
- A command longer than 64 KiB is blocked rather than parsed, because a hook that times out does
  not block.

## What the plugin reads, runs, writes, and sends

- **Reads:** the hook input (the command and working directory), and the `HEAD` file inside the
  repository's `.git` directory (or the directory a `.git` file points to, for worktrees).
- **Runs:** nothing. The hook is plain bash and starts no other program. The recover skill runs
  read-only git commands (`reflog`, `log`, `show`, `fsck`) and, after you agree, `git branch` or
  `git stash apply` to restore what it found; Claude Code asks before each one.
- **Writes:** nothing.
- **Sends:** nothing. No network requests, no telemetry.

See [PRIVACY.md](PRIVACY.md).

## Test it

```bash
bash tests/test_hook.sh              # 173 scenarios, including wrapped, chained and quoted commands
python3 tests/check_submission.py    # the directory's pre-submission rules
claude plugin validate .
```

CI runs the scenarios on Ubuntu, macOS (with the system bash 3.2) and Windows (Git Bash).

## Security and contact

Report a destructive command that gets through, or a false block, at
https://github.com/njrkay/forcefield/issues.

## License

MIT, see [LICENSE](LICENSE).
