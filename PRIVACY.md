# Privacy

Forcefield runs on your machine and collects nothing. There is no telemetry, no account and no
service behind it: the plugin makes no network requests.

This policy covers both editions. The directory edition (the `plugin/` folder) is Markdown
instructions only: it contains no code, so it reads, writes and sends nothing itself. When its
skills apply, Claude runs ordinary git commands in your repository as your permission settings
allow. The rest of this page is about the hook in the full edition (the repository root).

## What it reads

- The command Claude is about to run in the Bash tool and its working directory, from the hook
  input Claude Code passes to the hook.
- The `HEAD` file of the git repository the command runs in, to learn the current branch name.

## What it writes

Nothing. The hook only exits with a status and, when it blocks a command, prints the reason for
Claude to read.

## What leaves your machine

Nothing, from the plugin. In chat on claude.ai, anything you paste is processed by Claude inside
your conversation under Anthropic's own privacy policy.

## Contact

Questions or concerns: https://github.com/njrkay/forcefield/issues
