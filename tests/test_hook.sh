#!/bin/bash
# Scenario tests for hooks/forcefield.sh. Plain bash, so the same file runs on Linux, macOS
# (bash 3.2) and Windows (Git Bash). Usage: bash tests/test_hook.sh
set -u
HERE=${0%/*}; [ "$HERE" = "$0" ] && HERE=.
HOOK="$HERE/../hooks/forcefield.sh"
TMP=${TMPDIR:-/tmp}/forcefield-test.$$
mkdir -p "$TMP/main-repo/.git" "$TMP/main-repo/sub" "$TMP/feat-repo/.git" "$TMP/wt" "$TMP/wt-git" "$TMP/detached/.git" "$TMP/nogit"
printf 'ref: refs/heads/main\n' > "$TMP/main-repo/.git/HEAD"
printf 'ref: refs/heads/feature/login\n' > "$TMP/feat-repo/.git/HEAD"
printf 'ref: refs/heads/release/2.0\n' > "$TMP/wt-git/HEAD"
printf 'gitdir: %s/wt-git\n' "$TMP" > "$TMP/wt/.git"
printf '0123456789abcdef0123456789abcdef01234567\n' > "$TMP/detached/.git/HEAD"
pass=0; fail=0

json_escape() {
  local s=$1 bs='\' q='"'
  s=${s//"$bs"/"$bs$bs"}
  s=${s//"$q"/"$bs$q"}
  s=${s//"
"/"${bs}n"}
  s=${s//"	"/"${bs}t"}
  R=$s
}

run() {
  # $1 = command, $2 = cwd. Sets OUT (stdout), ERR (stderr) and RC.
  local cmd cwd
  json_escape "$1"; cmd=$R
  json_escape "$2"; cwd=$R
  printf '{"session_id":"t","hook_event_name":"PreToolUse","tool_name":"Bash","cwd":"%s","tool_input":{"command":"%s","description":"x"}}' "$cwd" "$cmd" > "$TMP/in.json"
  bash "$HOOK" < "$TMP/in.json" > "$TMP/out" 2> "$TMP/err"; RC=$?
  OUT=""; ERR=""
  IFS= read -r -d '' OUT < "$TMP/out" || true
  IFS= read -r -d '' ERR < "$TMP/err" || true
}

expect() {
  # $1 = allow|deny, $2 = command, $3 = cwd (optional)
  local want=$1 cmd=$2 cwd=${3:-$TMP/main-repo} got
  run "$cmd" "$cwd"
  if [ -n "$OUT" ]; then got="stdout-output"
  elif [ "$RC" -eq 2 ] && [ -n "$ERR" ]; then got=deny
  elif [ "$RC" -eq 0 ] && [ -z "$ERR" ]; then got=allow
  else got="exit-$RC"
  fi
  if [ "$got" = "$want" ]; then pass=$((pass+1))
  else fail=$((fail+1)); printf 'FAIL  want %s got %s: %s\n        %s\n' "$want" "$got" "$cmd" "$ERR"
  fi
}

F=$TMP/feat-repo
# ---- force pushes
expect deny  'git push --force'
expect deny  'git push -f origin main'
expect deny  'git push origin +main'
expect deny  'git push origin +HEAD:main'
expect deny  'git push --force-with-lease origin main'
expect deny  'git push --force-with-lease'
expect deny  'git push -uf origin feature/login' "$F"
expect deny  'git push --force origin feature/login' "$F"
expect allow 'git push --force-with-lease origin feature/login' "$F"
expect allow 'git push --force-with-lease' "$F"
expect allow 'git push --force-with-lease --force-if-includes origin HEAD' "$F"
expect deny  'git push --force-with-lease origin HEAD:release/2.0' "$F"
expect deny  'git push --force-with-lease origin production' "$F"
expect deny  'git push --force' "$TMP/detached"
expect deny  'git push --force-with-lease' "$TMP/wt"
expect deny  'git push --mirror backup'
expect deny  'git push --prune origin'
expect deny  'git push --all --force origin'
expect deny  'git push --no-verify'
expect allow 'git push --dry-run --force origin main'
expect allow 'git push -n -f origin main'
expect allow 'git push'
expect allow 'git push origin main'
expect allow 'git push -u origin feature/login' "$F"
expect allow 'git push origin --delete old-feature'
expect deny  'git push origin --delete main'
expect deny  'git push origin :release/1.9'
expect allow 'git push origin :old-feature'
expect deny  'git -C ../main-repo push --force' "$F"
expect deny  'cd ../main-repo && git push --force-with-lease' "$F"
expect deny  'git push --force' "$TMP/main-repo/sub"
expect allow 'git push --tags origin'
expect deny  'git push --force origin :'
expect deny  'git push origin "+:"' "$F"
expect deny  'git push --force-with-lease origin "refs/heads/*:refs/heads/*"' "$F"
expect deny  'git push origin ":refs/heads/*"' "$F"
expect allow 'git push origin :'
expect allow 'git push origin "refs/heads/*:refs/heads/*"'
# ---- wrappers, shells and chains
expect deny  'sudo git push -f origin main'
expect deny  'env GIT_TRACE=1 git push -f origin main'
expect deny  'GIT_SSH_COMMAND="ssh -i k" git push --force origin main'
expect deny  'timeout 30 git push --force origin main'
expect deny  'bash -c "git push --force origin main"'
expect deny  "sh -lc 'cd /tmp && git reset --hard'"
expect deny  'git status && git reset --hard HEAD~1'
expect deny  'git fetch; git reset --hard origin/main'
expect deny  'echo ok | xargs git push -f origin main'
expect deny  'eval "git clean -fdx"'
expect deny  '(cd sub && git clean -fd)'
expect deny  'x=$(git stash drop)'
expect deny  '/usr/bin/git push -f origin main'
expect deny  'git.exe reset --hard'
expect deny  "g\"i\"t reset --hard"
expect deny  'git \
  reset --hard'
expect deny  'ssh build01 "git push --force origin main"'
expect deny  'echo "$(git reset --hard)"'
expect deny  'out="$(git stash drop 2>&1)"'
expect deny  'echo "`git clean -fdx`"'
expect deny  'git commit -m "see `git reset --hard`"'
expect deny  'echo "$(echo "$(git push -f origin main)")"'
expect deny  'cat <(git reset --hard)'
expect deny  'echo hi > $(git reset --hard)'
expect allow 'echo "$(git branch --show-current)"'
expect allow 'echo "$((1+2))"'
expect allow "git commit -m '\$(git reset --hard)'"
expect allow 'diff <(git show HEAD:a.txt) a.txt'
expect allow 'git log > "$(mktemp)"'
expect allow 'echo "git push --force origin main"'
expect allow "git commit -m 'never git reset --hard here'"
expect allow 'grep -r "reset --hard" docs/'
expect allow '# git push --force
git status'
expect allow 'git log --oneline -5 > /tmp/log.txt 2>&1'
H='<''<'
expect allow "git commit -F - ${H}EOF
Do not run git reset --hard or git push --force
EOF"
expect deny  "git commit -F - ${H}EOF
\$(git reset --hard)
EOF"
expect allow "git commit -F - ${H}'EOF'
\$(git reset --hard)
EOF"
expect deny  "cat ${H}'EOF' > notes.txt
hello
EOF
git reset --hard"
# ---- local history and work
expect deny  'git reset --hard'
expect deny  'git reset --hard HEAD'
expect allow 'git reset --soft HEAD~1'
expect allow 'git reset HEAD file.txt'
expect allow 'git reset --keep HEAD~1'
expect allow 'git reset -- --hard'
expect deny  'git clean -fd'
expect deny  'git clean -f'
expect deny  'git clean -xdf'
expect deny  'git clean --force -d'
expect allow 'git clean -n'
expect allow 'git clean -nd'
expect allow 'git clean -fdn'
expect deny  'git checkout .'
expect deny  'git checkout -- .'
expect deny  'git checkout HEAD -- .'
expect deny  'git checkout -- "*.py"'
expect deny  'git checkout -f main'
expect allow 'git checkout main'
expect allow 'git checkout -b fix/typo'
expect allow 'git checkout -- src/app.py'
expect deny  'git checkout -B main origin/main' "$F"
expect allow 'git checkout -B scratch'
expect deny  'git restore .'
expect deny  'git restore --worktree :/'
expect deny  'git restore --source=HEAD~3 .'
expect allow 'git restore --staged .'
expect allow 'git restore src/app.py'
expect allow 'git restore --source main src/app.py'
expect deny  'git switch --discard-changes main'
expect deny  'git switch -f main'
expect allow 'git switch -c new-thing'
expect deny  'git switch -C main origin/main' "$F"
expect deny  'git switch --force-create=release/2.0' "$F"
expect allow 'git switch -C scratch main'
expect deny  'git branch -D old'
expect deny  'git branch -d -f old'
expect deny  'git branch --delete --force old'
expect allow 'git branch -d merged-branch'
expect deny  'git branch -M new-name'
expect allow 'git branch -m new-name'
expect deny  'git branch -C feature main'
expect deny  'git branch --copy --force feature main'
expect allow 'git branch -c feature feature-copy'
expect deny  'git branch -f main HEAD~2'
expect allow 'git branch -f scratch HEAD~2'
expect allow 'git branch --show-current'
expect deny  'git stash drop'
expect deny  'git stash drop stash@{1}'
expect deny  'git stash clear'
expect allow 'git stash'
expect allow 'git stash pop'
expect allow 'git stash push --include-untracked'
expect deny  'git rm -rf .'
expect allow 'git rm --cached -r .'
expect allow 'git rm old.txt'
expect deny  'git reflog expire --expire=now --all'
expect deny  'git reflog delete HEAD@{1}'
expect allow 'git reflog'
expect deny  'git gc --prune=now'
expect allow 'git gc'
expect deny  'git prune'
expect deny  'git filter-branch --tree-filter "rm -f secrets" HEAD'
expect deny  'git filter-repo --path secrets --invert-paths'
expect deny  'git update-ref -d refs/heads/old'
expect deny  'git worktree remove --force ../wt'
expect allow 'git worktree remove ../wt'
# ---- skipping hooks
expect deny  'git commit --no-verify -m "wip"'
expect deny  'git commit -nm "wip"'
expect deny  'git commit -n -m "wip"'
expect allow 'git commit -m "add -n flag docs"'
expect allow 'git commit -am "update"'
expect allow 'git commit --amend --no-edit'
expect deny  'HUSKY=0 git commit -m "x"'
expect deny  'export HUSKY=0 && git commit -m "x"'
expect allow 'export FOO=1 && git commit -m "x"'
expect deny  'git merge --no-verify feature'
expect deny  'git rebase --no-verify main'
expect deny  'git pull --no-verify'
expect allow 'git merge --no-ff feature'
expect deny  'git -c core.hooksPath=/dev/null commit -m "x"'
expect allow 'git -c user.name=bot commit -m "x"'
# ---- unrelated or harmless
expect allow 'ls -la'
expect allow 'npm test'
expect allow 'git status'
expect allow 'git diff --stat'
expect allow 'git log --all --oneline'
expect allow 'git fetch --prune'
expect allow 'git pull --rebase'
expect allow 'git rebase -i HEAD~3'
expect allow 'gitk --all'
expect allow 'git push --force-with-lease' "$F"
# ---- Windows-style working directory
WINCWD=$(cd "$TMP/feat-repo" && pwd -W 2>/dev/null) || WINCWD=""
if [ -n "$WINCWD" ]; then
  expect allow 'git push --force-with-lease' "$WINCWD"
  expect deny  'git push --force-with-lease' "$(cd "$TMP/main-repo" && pwd -W)"
fi

# ---- options
CLAUDE_PLUGIN_OPTION_ENABLED=false; export CLAUDE_PLUGIN_OPTION_ENABLED
expect allow 'git reset --hard'
unset CLAUDE_PLUGIN_OPTION_ENABLED
CLAUDE_PLUGIN_OPTION_PROTECTED_BRANCHES='feature/*,ops'; export CLAUDE_PLUGIN_OPTION_PROTECTED_BRANCHES
expect deny  'git push --force-with-lease' "$F"
expect allow 'git push --force-with-lease origin main'
unset CLAUDE_PLUGIN_OPTION_PROTECTED_BRANCHES

# ---- output contract: a block is exit 2, a reason on stderr, nothing on stdout
run 'git reset --hard' "$TMP/main-repo"
if [ "$RC" -eq 2 ] && [ -z "$OUT" ]; then
  case "$ERR" in forcefield:*) pass=$((pass+1)) ;; *) fail=$((fail+1)); echo "FAIL  block message: $ERR" ;; esac
else fail=$((fail+1)); echo "FAIL  block contract: rc=$RC out=$OUT"; fi

# ---- a very long command fails closed
long=""; i=0
while [ "$i" -lt 2200 ]; do long="${long}echo aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; "; i=$((i+1)); done
expect deny "${long}git status"

rm -rf "$TMP"
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
