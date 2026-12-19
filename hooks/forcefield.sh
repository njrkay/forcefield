#!/bin/bash
# Forcefield: PreToolUse hook for the Bash tool.
#
# Blocks git commands that destroy work which cannot be recovered from the remote: plain force
# pushes, any force push or deletion aimed at a protected branch, `reset --hard`, `clean -f`,
# discarding all uncommitted changes, deleting unmerged branches, dropping stashes, pruning the
# reflog, history rewriting tools, and skipping commit or push hooks.
#
# What it reads: the hook's JSON on stdin (tool_input.command and cwd) and, to learn the current
# branch, the `.git/HEAD` file of the repository the command runs in. What it writes: nothing on
# standard output; a block is a message on standard error and exit status 2. It runs no other
# program, changes no files and makes no network requests.
#
# Design rules:
#   * Deny-only. The hook never approves a command; when it has no objection it exits 0 silently
#     and Claude Code's normal permission flow decides.
#   * Fail closed on its own errors: an internal failure on a command that mentions git is a
#     block (exit 2), never a silent pass.
#   * Plain shell, compatible with the macOS system shell (3.2) and Git Bash on Windows. The
#     command line is split into words by the functions below; nothing in it is executed.
#
# Turn it off with the plugin's `enabled` option; choose protected branches with
# `protected_branches`.

set -u
LC_ALL=C

TAB='	'
NL='
'
BACKSLASH='\'
DQ_CLASS='["\\]'
QUOTE_CLASS='["'"'"'\\]'
HD='<''<'
MAX_LEN=65536

DEFAULT_PROTECTED='main master trunk develop development production prod staging stable release release/* release-* releases/* hotfix/*'
PROTECTED="${CLAUDE_PLUGIN_OPTION_PROTECTED_BRANCHES:-${CLAUDE_PLUGIN_OPTION_protected_branches:-$DEFAULT_PROTECTED}}"
PROTECTED=${PROTECTED//,/ }
ENABLED="${CLAUDE_PLUGIN_OPTION_ENABLED:-${CLAUDE_PLUGIN_OPTION_enabled:-true}}"

TAIL="If the user wants this anyway, they can run it themselves in their own terminal, or turn Forcefield off in the plugin options."

# ---------------------------------------------------------------- output
deny() {
  # $1 = reason; @NL@ marks a line break. Reason to standard error, exit 2: the standard block.
  local msg=$1
  msg=${msg//[[:cntrl:]]/}
  msg=${msg//@NL@/$NL}
  echo "$msg" >&2
  exit 2
}
no_objection() { exit 0; }

# ---------------------------------------------------------------- reading the hook input
json_string() {
  # $1 = field name. R = the decoded string value of the first `"name": "..."` pair in INPUT,
  # or empty. Scanned in 1 KiB windows so the cost stays linear on long input.
  local s name="\"$1\"" pre c win acc i n esc
  local -a parts
  R=""
  case "$INPUT" in *"$name"*) ;; *) return 0 ;; esac
  s=${INPUT#*"$name"}
  pre=${s%%[![:space:]]*}; s=${s:${#pre}}
  [ "${s:0:1}" = ":" ] || return 0
  s=${s:1}
  pre=${s%%[![:space:]]*}; s=${s:${#pre}}
  [ "${s:0:1}" = '"' ] || return 0
  s=${s:1}
  n=${#s}; i=0; esc=0; parts=()
  while [ "$i" -lt "$n" ]; do
    win=${s:i:1024}; i=$((i+${#win}))
    acc=""
    while [ -n "$win" ]; do
      if [ "$esc" -eq 0 ]; then
        pre=${win%%$DQ_CLASS*}
        acc="$acc$pre"
        win=${win:${#pre}}
        [ -z "$win" ] && break
        c=${win:0:1}; win=${win:1}
        if [ "$c" = '"' ]; then i=$n; break; fi
        esc=1
        [ -z "$win" ] && break
      fi
      c=${win:0:1}; win=${win:1}; esc=0
      case "$c" in
        n) acc="$acc$NL" ;;
        t) acc="$acc$TAB" ;;
        r|b|f) ;;
        u) acc="$acc${BACKSLASH}u" ;;
        *) acc="$acc$c" ;;
      esac
    done
    parts+=("$acc")
  done
  if [ "${#parts[@]}" -gt 0 ]; then local IFS=''; R="${parts[*]}"; fi
}

dequote() {
  # R = $1 with every quote and backslash removed
  local s="$1" pre win acc i=0 n=${#1}
  local -a parts
  R=""; parts=()
  while [ "$i" -lt "$n" ]; do
    win=${s:i:1024}; i=$((i+${#win}))
    acc=""
    while [ -n "$win" ]; do
      pre=${win%%$QUOTE_CLASS*}
      acc="$acc$pre"
      win=${win:${#pre}}
      [ -z "$win" ] && break
      win=${win:1}
    done
    parts+=("$acc")
  done
  if [ "${#parts[@]}" -gt 0 ]; then local IFS=''; R="${parts[*]}"; fi
}

# ---------------------------------------------------------------- splitting a command line
tokenize() {
  # Split $1 into shell words without expanding anything: TOKENS=(...). Quotes and backslash
  # escapes are removed. Command separators (; & | ( ) newline backtick and the opener of a
  # command substitution) become the token @SEP@; a redirection operator becomes @REDIR@ and the
  # word after it is its target. Comments and here-document bodies are skipped, except that the
  # text of every command substitution inside double quotes or an unquoted here-document body is
  # collected in SUBST, because the shell runs it.
  local s=$1 n=${#1} i=0 j m win c c2 state=N w="" inw=0 wq=0 hdword=0 hdpend="" hdpdash=0
  local hddelim="" hddash=0 hdline="" hdpq=0 hdq=0 hdstart=0 dqstart=0
  TOKENS=(); SUBST=()
  while [ "$i" -lt "$n" ]; do
    win=${s:i:512}; m=${#win}; j=0
    while [ "$j" -lt "$m" ]; do
      c=${win:j:1}; j=$((j+1))
      if [ "$j" -lt "$m" ]; then c2=${win:j:1}; else c2=${s:$((i+j)):1}; fi
      case "$state" in
        H)
          if [ "$c" = "$NL" ]; then
            if [ "$hddash" -eq 1 ]; then hdline=${hdline#"${hdline%%[!$TAB]*}"}; fi
            if [ "$hdline" = "$hddelim" ]; then
              state=N
              [ "$hdq" -eq 0 ] && extract_subst "${s:hdstart:$((i+j-hdstart))}"
            fi
            hdline=""
          else
            hdline="$hdline$c"
          fi
          continue ;;
        C)
          [ "$c" = "$NL" ] || continue
          state=N ;;
        S)
          if [ "$c" = "'" ]; then state=N; else w="$w$c"; fi
          continue ;;
        D)
          if [ "$c" = '"' ]; then
            state=N
            extract_subst "${s:dqstart:$((i+j-1-dqstart))}"
          elif [ "$c" = "$BACKSLASH" ]; then
            case "$c2" in
              '"'|'$'|'`') w="$w$c2"; j=$((j+1)) ;;
              "$BACKSLASH") w="$w$c2"; j=$((j+1)) ;;
              "$NL") j=$((j+1)) ;;
              *) w="$w$c" ;;
            esac
          else w="$w$c"
          fi
          continue ;;
      esac
      # state N
      case "$c" in
        ' '|"$TAB")
          endword ;;
        "$NL")
          endword; TOKENS+=("@SEP@")
          if [ -n "$hdpend" ]; then
            state=H; hddelim=$hdpend; hddash=$hdpdash; hdq=$hdpq; hdpend=""; hdline=""; hdstart=$((i+j))
          fi ;;
        ';'|'|'|'('|')'|'`')
          endword; TOKENS+=("@SEP@") ;;
        '&')
          if [ "$c2" = '>' ]; then
            endword; TOKENS+=("@REDIR@"); j=$((j+1))
            if [ "$j" -lt "$m" ]; then c2=${win:j:1}; else c2=${s:$((i+j)):1}; fi
            [ "$c2" = '>' ] && j=$((j+1))
          else
            endword; TOKENS+=("@SEP@")
          fi ;;
        '<')
          if [ "$c2" = '<' ]; then
            j=$((j+1))
            if [ "$j" -lt "$m" ]; then c2=${win:j:1}; else c2=${s:$((i+j)):1}; fi
            if [ "$c2" = '<' ]; then
              j=$((j+1)); endword; TOKENS+=("@REDIR@")
            else
              endword; hdword=1; hdpdash=0
              if [ "$c2" = '-' ]; then hdpdash=1; j=$((j+1)); fi
            fi
          else
            case "$w" in ''|*[!0-9]*) ;; *) w=""; inw=0 ;; esac
            endword; TOKENS+=("@REDIR@")
            if [ "$c2" = '>' ] || [ "$c2" = '&' ]; then j=$((j+1)); fi
          fi ;;
        '>')
          case "$w" in ''|*[!0-9]*) ;; *) w=""; inw=0 ;; esac
          endword; TOKENS+=("@REDIR@")
          while [ "$c2" = '>' ] || [ "$c2" = '&' ] || [ "$c2" = '|' ]; do
            j=$((j+1))
            if [ "$j" -lt "$m" ]; then c2=${win:j:1}; else c2=${s:$((i+j)):1}; fi
          done ;;
        "'")
          state=S; inw=1; wq=1 ;;
        '"')
          state=D; inw=1; wq=1; dqstart=$((i+j)) ;;
        "$BACKSLASH")
          if [ "$c2" = "$NL" ]; then j=$((j+1))
          elif [ -n "$c2" ]; then w="$w$c2"; inw=1; wq=1; j=$((j+1))
          fi ;;
        '#')
          if [ "$inw" -eq 0 ]; then state=C; else w="$w$c"; fi ;;
        '$')
          if [ "$c2" = '(' ]; then
            local c3
            if [ $((j+1)) -lt "$m" ]; then c3=${win:$((j+1)):1}; else c3=${s:$((i+j+1)):1}; fi
            if [ "$c3" = '(' ]; then w="$w$c"; inw=1
            else endword; TOKENS+=("@SEP@"); j=$((j+1))
            fi
          else
            w="$w$c"; inw=1
          fi ;;
        *)
          w="$w$c"; inw=1 ;;
      esac
    done
    i=$((i+j))
  done
  endword
  # an unterminated double quote or here-document still runs what it holds
  case "$state" in
    D) extract_subst "${s:dqstart}" ;;
    H) [ "$hdq" -eq 0 ] && extract_subst "${s:hdstart}" ;;
  esac
  return 0
}

endword() {
  if [ "$inw" -eq 1 ]; then
    if [ "$hdword" -eq 1 ]; then hdpend=$w; hdpq=$wq; hdword=0
    else TOKENS+=("$w")
    fi
  fi
  w=""; inw=0; wq=0
}

extract_subst() {
  # $1 = text in which the shell still expands command substitutions (the inside of double
  # quotes, or an unquoted here-document body). Appends the text of each dollar-paren or
  # backquote substitution in it to SUBST. Arithmetic (two opening parens) is not a command.
  local s=$1 n=${#1} i=0 j m win c c2 c3 mode=N depth=0 start=0 esc=0
  case "$s" in *'$'*|*'`'*) ;; *) return 0 ;; esac
  while [ "$i" -lt "$n" ]; do
    win=${s:i:512}; m=${#win}; j=0
    while [ "$j" -lt "$m" ]; do
      c=${win:j:1}; j=$((j+1))
      if [ "$esc" -eq 1 ]; then esc=0; continue; fi
      if [ "$c" = "$BACKSLASH" ]; then esc=1; continue; fi
      case "$mode" in
        N)
          if [ "$c" = '`' ]; then mode=B; start=$((i+j))
          elif [ "$c" = '$' ]; then
            if [ "$j" -lt "$m" ]; then c2=${win:j:1}; else c2=${s:$((i+j)):1}; fi
            if [ $((j+1)) -lt "$m" ]; then c3=${win:$((j+1)):1}; else c3=${s:$((i+j+1)):1}; fi
            if [ "$c2" = '(' ] && [ "$c3" != '(' ]; then mode=P; depth=1; j=$((j+1)); start=$((i+j)); fi
          fi ;;
        P)
          if [ "$c" = '(' ]; then depth=$((depth+1))
          elif [ "$c" = ')' ]; then
            depth=$((depth-1))
            if [ "$depth" -eq 0 ]; then SUBST+=("${s:start:$((i+j-1-start))}"); mode=N; fi
          fi ;;
        B)
          if [ "$c" = '`' ]; then SUBST+=("${s:start:$((i+j-1-start))}"); mode=N; fi ;;
      esac
    done
    i=$((i+j))
  done
  [ "$mode" = N ] || SUBST+=("${s:start}")
  return 0
}

# ---------------------------------------------------------------- walking simple commands
analyze_string() {
  # $1 = command text, $2 = depth. Splits it and hands each simple command to handle_simple.
  local text=$1 depth=$2 t skip=0
  local -a toks cmd subs
  [ "$depth" -gt 4 ] && return 0
  tokenize "$text"
  toks=(${TOKENS[@]+"${TOKENS[@]}"})
  subs=(${SUBST[@]+"${SUBST[@]}"})
  cmd=()
  for t in ${toks[@]+"${toks[@]}"}; do
    # a redirection's target is skipped, unless it is a command substitution or a process
    # substitution, which shows up as a separator
    if [ "$skip" -eq 1 ]; then skip=0; [ "$t" = "@SEP@" ] || continue; fi
    case "$t" in
      @SEP@) [ "${#cmd[@]}" -gt 0 ] && handle_simple "$depth" "${cmd[@]}"; cmd=() ;;
      @REDIR@) skip=1 ;;
      *) cmd+=("$t") ;;
    esac
  done
  [ "${#cmd[@]}" -gt 0 ] && handle_simple "$depth" "${cmd[@]}"
  for t in ${subs[@]+"${subs[@]}"}; do
    analyze_string "$t" $((depth+1))
  done
  return 0
}

is_assignment() {
  local nm=${1%%=*}
  [ "$nm" = "$1" ] && return 1
  case "$nm" in ''|[0-9]*|*[!A-Za-z0-9_]*) return 1 ;; esac
  return 0
}

handle_simple() {
  local depth=$1; shift
  local base joined first
  ASSIGNMENTS=$EXPORTED
  while [ $# -gt 0 ]; do
    base=${1##*/}; base=${base%.exe}
    case "$base" in
      '!'|'{'|'}'|then|else|elif|do|if|while|until|fi|done|time|exec|command|builtin|nohup|noglob|caffeinate|chronic|unbuffer)
        shift; continue ;;
    esac
    if is_assignment "$1"; then ASSIGNMENTS="$ASSIGNMENTS ${1%%=*}=${1#*=} "; shift; continue; fi
    case "$base" in
      sudo|doas)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in
            -u|-g|-h|-p|-C|-D|-R|-T|-U) shift; [ $# -gt 0 ] && shift ;;
            --) shift; break ;;
            -*) shift ;;
            *) break ;;
          esac
        done ;;
      env)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in
            -u|-C|-S|--unset|--chdir) shift; [ $# -gt 0 ] && shift ;;
            --) shift; break ;;
            -*) shift ;;
            *) if is_assignment "$1"; then ASSIGNMENTS="$ASSIGNMENTS ${1%%=*}=${1#*=} "; shift; else break; fi ;;
          esac
        done ;;
      nice|ionice|stdbuf|watch)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in
            -n|-c|-p|-i|-o|-e) shift; [ $# -gt 0 ] && shift ;;
            -*) shift ;;
            *) break ;;
          esac
        done ;;
      timeout)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in
            -s|-k|--signal|--kill-after) shift; [ $# -gt 0 ] && shift ;;
            -*) shift ;;
            *) shift; break ;;
          esac
        done ;;
      xargs)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in
            -I|-n|-P|-L|-d|-E|-s|-a) shift; [ $# -gt 0 ] && shift ;;
            -*) shift ;;
            *) break ;;
          esac
        done ;;
      bash|sh|zsh|dash|ksh|fish|ash|busybox)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in
            --*) shift ;;
            -*c*) shift; [ $# -gt 0 ] && analyze_string "$1" $((depth+1)); return 0 ;;
            -*) shift ;;
            *) return 0 ;;
          esac
        done
        return 0 ;;
      eval)
        shift; joined="$*"; analyze_string "$joined" $((depth+1)); return 0 ;;
      ssh)
        shift
        while [ $# -gt 0 ]; do
          case "$1" in
            -[bcDEeFIiJLlmOopQRSWw]) shift; [ $# -gt 0 ] && shift ;;
            -*) shift ;;
            *) shift; break ;;
          esac
        done
        joined="$*"; [ -n "$joined" ] && analyze_string "$joined" $((depth+1)); return 0 ;;
      export)
        # remembered for the rest of the command line (HUSKY=0 for a later git commit)
        shift
        while [ $# -gt 0 ]; do
          is_assignment "$1" && EXPORTED="$EXPORTED ${1%%=*}=${1#*=} "
          shift
        done
        return 0 ;;
      cd|pushd)
        shift
        [ "${1:-}" = "--" ] && shift
        if [ $# -ge 1 ]; then first=$1; set_dir "$first"; fi
        return 0 ;;
      git)
        check_git "$@"; return 0 ;;
      *)
        return 0 ;;
    esac
  done
  return 0
}

# ---------------------------------------------------------------- paths and the current branch
norm_path() {
  # R = $1 with Windows separators turned into forward slashes (Git Bash accepts C:/x)
  local p=$1
  case "$p" in [A-Za-z]:*) p=${p//"$BACKSLASH"//} ;; esac
  R=$p
}

set_dir() {
  # CUR_DIR follows a `cd` earlier in the same command line
  local d=$1
  norm_path "$d"; d=$R
  case "$d" in
    '~') d=${HOME:-$d} ;;
    '~/'*) d="${HOME:-}/${d#'~/'}" ;;
    /*|[A-Za-z]:/*) ;;
    -) return 0 ;;
    *) d="$CUR_DIR/$d" ;;
  esac
  CUR_DIR=$d
}

current_branch() {
  # $1 = directory. R = the branch checked out in the repository that contains it, or empty
  # (unknown, or a detached HEAD).
  local d=$1 gd="" line prev
  R=""
  norm_path "$d"; d=$R; R=""
  while [ -n "$d" ]; do
    if [ -d "$d/.git" ]; then gd="$d/.git"; break; fi
    if [ -f "$d/.git" ]; then
      IFS= read -r line < "$d/.git" || true
      line=${line#gitdir: }
      line=${line%[[:cntrl:]]}
      norm_path "$line"; line=$R; R=""
      case "$line" in /*|[A-Za-z]:/*) gd=$line ;; *) gd="$d/$line" ;; esac
      break
    fi
    prev=$d
    d=${d%/*}
    [ "$d" = "$prev" ] && break
    case "$d" in [A-Za-z]:) break ;; esac
  done
  [ -n "$gd" ] && [ -f "$gd/HEAD" ] || return 0
  IFS= read -r line < "$gd/HEAD" || true
  line=${line%[[:cntrl:]]}
  case "$line" in 'ref: refs/heads/'*) R=${line#ref: refs/heads/} ;; esac
}

is_protected() {
  # $1 = branch name; true when it matches a protected pattern
  local b=$1 p
  b=${b#refs/heads/}
  set -f
  for p in $PROTECTED; do
    # shellcheck disable=SC2254  # the pattern is a glob on purpose
    case "$b" in $p) set +f; return 0 ;; esac
  done
  set +f
  return 1
}

# ---------------------------------------------------------------- the git rules
check_git() {
  shift   # the git word itself
  local dir=$CUR_DIR sub a
  while [ $# -gt 0 ]; do
    case "$1" in
      -C) shift; [ $# -gt 0 ] && { set_dir_tmp "$dir" "$1"; dir=$R; shift; } ;;
      -c)
        shift
        if [ $# -gt 0 ]; then
          case "$1" in
            [Cc][Oo][Rr][Ee].[Hh][Oo][Oo][Kk][Ss][Pp][Aa][Tt][Hh]=*)
              deny "forcefield: blocked git -c core.hooksPath=..., which switches off the repository's commit and push hooks. Fix whatever the hooks report instead. $TAIL" ;;
          esac
          shift
        fi ;;
      --git-dir|--work-tree|--namespace|--exec-path|--config-env|--super-prefix) shift; [ $# -gt 0 ] && shift ;;
      --*) shift ;;
      -*) shift ;;
      *) break ;;
    esac
  done
  [ $# -eq 0 ] && return 0
  sub=$1; shift
  case "$ASSIGNMENTS" in
    *' HUSKY=0 '*|*' HUSKY=false '*|*' HUSKY_SKIP_HOOKS='*)
      case "$sub" in commit|push|merge|rebase)
        deny "forcefield: blocked git $sub with HUSKY set to skip the repository's hooks. Fix whatever the hooks report instead. $TAIL" ;;
      esac ;;
  esac
  case "$sub" in
    push) rule_push "$dir" "$@" ;;
    commit) rule_commit "$@" ;;
    merge|rebase|pull|am)
      for a in "$@"; do
        case "$a" in
          --) break ;;
          --no-verify) deny "forcefield: blocked git $sub --no-verify, which skips the repository's hooks. Fix whatever the hooks report instead. $TAIL" ;;
        esac
      done ;;
    reset) rule_reset "$@" ;;
    clean) rule_clean "$@" ;;
    checkout) rule_checkout "$@" ;;
    restore) rule_restore "$@" ;;
    switch) rule_switch "$@" ;;
    branch) rule_branch "$@" ;;
    stash) rule_stash "$@" ;;
    rm) rule_rm "$@" ;;
    reflog) rule_reflog "$@" ;;
    gc) rule_gc "$@" ;;
    prune)
      deny "forcefield: blocked git prune. It deletes unreachable commits for good, which removes the last way to recover work lost by a reset or a rebase. $TAIL" ;;
    filter-branch|filter-repo)
      deny "forcefield: blocked git $sub. It rewrites every commit in the history it touches, and anyone who has pulled must re-clone. This is a decision for the user. $TAIL" ;;
    update-ref)
      for a in "$@"; do
        case "$a" in -d|--stdin)
          deny "forcefield: blocked git update-ref $a. Deleting or rewriting refs directly bypasses every safety check git has. Use git branch or git tag instead. $TAIL" ;;
        esac
      done ;;
    worktree)
      if [ "${1:-}" = "remove" ]; then
        for a in "$@"; do
          case "$a" in -f|--force|-ff)
            deny "forcefield: blocked git worktree remove --force, which deletes the worktree together with its uncommitted changes. Commit or stash them first, then remove it without --force. $TAIL" ;;
          esac
        done
      fi ;;
  esac
  return 0
}

set_dir_tmp() {
  # R = $2 resolved against directory $1 (used for git -C)
  local base=$1 d=$2
  norm_path "$d"; d=$R
  case "$d" in
    '~') d=${HOME:-$d} ;;
    '~/'*) d="${HOME:-}/${d#'~/'}" ;;
    /*|[A-Za-z]:/*) ;;
    *) d="$base/$d" ;;
  esac
  R=$d
}

short_has() {
  # $1 = a word such as -fu; $2 = a letter. True when $1 is a cluster of short options holding $2.
  case "$1" in --*|-) return 1 ;; -*) ;; *) return 1 ;; esac
  case "${1#-}" in *"$2"*) return 0 ;; esac
  return 1
}

rule_push() {
  local dir=$1; shift
  local force=0 lease=0 delete=0 mirror=0 all=0 prune=0 dry=0 noverify=0 endopts=0 a
  local -a pos
  pos=()
  while [ $# -gt 0 ]; do
    a=$1; shift
    if [ "$endopts" -eq 1 ]; then pos+=("$a"); continue; fi
    case "$a" in
      --) endopts=1 ;;
      --force) force=1 ;;
      --force-with-lease|--force-with-lease=*) lease=1 ;;
      --force-if-includes) ;;
      --delete) delete=1 ;;
      --mirror) mirror=1 ;;
      --all|--branches) all=1 ;;
      --prune) prune=1 ;;
      --dry-run) dry=1 ;;
      --no-verify) noverify=1 ;;
      --repo|--receive-pack|--exec|--push-option|-o) [ $# -gt 0 ] && shift ;;
      --*) ;;
      -*)
        short_has "$a" f && force=1
        short_has "$a" d && delete=1
        short_has "$a" n && dry=1
        case "$a" in *o) [ $# -gt 0 ] && shift ;; esac ;;
      *) pos+=("$a") ;;
    esac
  done
  [ "$dry" -eq 1 ] && return 0
  [ "$noverify" -eq 1 ] && deny "forcefield: blocked git push --no-verify, which skips the repository's pre-push checks. Fix whatever the checks report instead. $TAIL"
  [ "$mirror" -eq 1 ] && deny "forcefield: blocked git push --mirror. It makes the remote an exact copy of this clone: every remote branch and tag that is missing here is deleted, and the rest are force-updated. $TAIL"
  [ "$prune" -eq 1 ] && deny "forcefield: blocked git push --prune, which deletes every remote branch that has no local counterpart. Delete the branches you mean by name instead. $TAIL"

  # destinations named in refspecs (the first positional word is the remote)
  local -a dests
  local r src dst plus anyplus=0 n_ref=0 cur wild=0
  dests=()
  local k=0
  for r in ${pos[@]+"${pos[@]}"}; do
    k=$((k+1))
    [ "$k" -eq 1 ] && continue
    n_ref=$((n_ref+1))
    plus=0
    case "$r" in +*) plus=1; anyplus=1; r=${r#+} ;; esac
    case "$r" in
      :|*'*'*)
        # the matching refspec, or a wildcard: may update every branch, protected ones included
        case "$r" in
          :?*) deny "forcefield: blocked deleting remote branches by pattern ($r). Delete the branches you mean by name. $TAIL" ;;
        esac
        wild=1 ;;
      :*) dst=${r#:}; dests+=("DEL:$dst") ;;
      *:*) dst=${r#*:}; dests+=("$plus:$dst") ;;
      *) dests+=("$plus:$r") ;;
    esac
  done
  current_branch "$dir"; cur=$R
  if [ "$n_ref" -eq 0 ] && [ "$all" -eq 0 ]; then
    dests+=("0:${cur:-@UNKNOWN@}")
  fi

  local d name kind
  for d in ${dests[@]+"${dests[@]}"}; do
    kind=${d%%:*}; name=${d#*:}
    name=${name#refs/heads/}
    case "$name" in HEAD|@) name=${cur:-@UNKNOWN@} ;; esac
    if [ "$kind" = "DEL" ] || [ "$delete" -eq 1 ]; then
      if [ "$name" = "@UNKNOWN@" ] || is_protected "$name"; then
        deny "forcefield: blocked deleting the protected branch $name on the remote. $TAIL"
      fi
      continue
    fi
    if [ "$force" -eq 1 ] || [ "$lease" -eq 1 ] || [ "$kind" = "1" ]; then
      if [ "$name" = "@UNKNOWN@" ]; then
        deny "forcefield: blocked a force push whose target branch could not be determined (detached HEAD or no repository found). Name the branch explicitly, for example git push --force-with-lease origin my-branch. $TAIL"
      fi
      if is_protected "$name"; then
        deny "forcefield: blocked a force push to the protected branch $name. Rewriting a shared branch's history breaks everyone who has pulled it. Push a new branch and open a pull request instead. $TAIL"
      fi
      if [ "$lease" -eq 0 ]; then
        deny "forcefield: blocked a plain force push to $name. Use git push --force-with-lease --force-if-includes instead of --force or a + refspec: the lease refuses if the remote branch moved since you last fetched it, and --force-if-includes also refuses if a background fetch brought in commits you have not integrated. $TAIL"
      fi
    fi
  done
  if [ "$all" -eq 1 ] || [ "$wild" -eq 1 ]; then
    if [ "$force" -eq 1 ] || [ "$lease" -eq 1 ] || [ "$anyplus" -eq 1 ]; then
      deny "forcefield: blocked a force push of all or matching branches, which would rewrite protected branches too. Push the one branch you mean with --force-with-lease. $TAIL"
    fi
  fi
  if { [ "$all" -eq 1 ] || [ "$wild" -eq 1 ]; } && [ "$delete" -eq 1 ]; then
    deny "forcefield: blocked a push that deletes all or matching remote branches. Delete the branches you mean by name. $TAIL"
  fi
  return 0
}

rule_commit() {
  local a rest ch
  while [ $# -gt 0 ]; do
    a=$1; shift
    case "$a" in
      --) return 0 ;;
      --no-verify) deny "forcefield: blocked git commit --no-verify, which skips the repository's pre-commit checks. Fix whatever the checks report instead. $TAIL" ;;
      -m|-F|-c|-C|-t|--author|--date|--file|--message|--template|--reuse-message|--reedit-message|--fixup|--squash|--trailer|--cleanup|--pathspec-from-file) [ $# -gt 0 ] && shift ;;
      --*) ;;
      -?*)
        rest=${a#-}
        while [ -n "$rest" ]; do
          ch=${rest:0:1}; rest=${rest:1}
          case "$ch" in
            n) deny "forcefield: blocked git commit -n (--no-verify), which skips the repository's pre-commit checks. Fix whatever the checks report instead. $TAIL" ;;
            m|F|c|C|t) [ -z "$rest" ] && [ $# -gt 0 ] && shift; rest="" ;;
            S|u) rest="" ;;
          esac
        done ;;
    esac
  done
  return 0
}

rule_reset() {
  local a
  for a in "$@"; do
    case "$a" in
      --) return 0 ;;
      --hard)
        deny "forcefield: blocked git reset --hard. It throws away every uncommitted change in the working tree and the index, with no way to get them back. To keep them, run git stash push --include-untracked first; or use git reset --keep, which keeps local changes and refuses if the reset would overwrite them; or git reset --soft to move the branch without touching any file. $TAIL" ;;
    esac
  done
  return 0
}

rule_clean() {
  local a force=0 dry=0
  for a in "$@"; do
    case "$a" in
      --) break ;;
      --force) force=1 ;;
      --dry-run) dry=1 ;;
      --*) ;;
      -*) short_has "$a" f && force=1; short_has "$a" n && dry=1 ;;
    esac
  done
  if [ "$force" -eq 1 ] && [ "$dry" -eq 0 ]; then
    deny "forcefield: blocked git clean -f. It deletes untracked files for good: they were never committed, so git cannot restore them. Run git clean -n to list what would go, and remove specific files by name. $TAIL"
  fi
  return 0
}

broad_path() {
  # true when $1 is a pathspec that covers the whole tree or uses a wildcard
  case "$1" in
    .|./|'*'|':/'|':/*'|':(top)'|':(top)*'|'*'*|*'*'|*'*'*) return 0 ;;
  esac
  return 1
}

rule_checkout() {
  local a seen_dd=0 force=0 want_b=0
  for a in "$@"; do
    if [ "$want_b" -eq 1 ]; then
      want_b=0
      is_protected "$a" && deny "forcefield: blocked git checkout -B $a, which resets the protected branch $a and can orphan its commits. Check it out without -B, or create a new branch with -b. $TAIL"
      continue
    fi
    if [ "$seen_dd" -eq 1 ]; then
      broad_path "$a" && deny "forcefield: blocked git checkout -- $a, which discards every uncommitted change under it. Run git stash push --include-untracked to set the changes aside instead, or restore single files by name. $TAIL"
      continue
    fi
    case "$a" in
      --) seen_dd=1 ;;
      -f|--force|--discard-changes) force=1 ;;
      -B) want_b=1 ;;
      --*) ;;
      -*) short_has "$a" f && force=1; short_has "$a" B && want_b=1 ;;
      *) broad_path "$a" && deny "forcefield: blocked git checkout $a, which discards every uncommitted change under it. Run git stash push --include-untracked to set the changes aside instead, or restore single files by name. $TAIL" ;;
    esac
  done
  [ "$force" -eq 1 ] && deny "forcefield: blocked git checkout --force, which throws away uncommitted changes to switch branches. Commit or stash them first. $TAIL"
  return 0
}

rule_restore() {
  local a staged=0 worktree=0 hit="" skip=0
  for a in "$@"; do
    if [ "$skip" -eq 1 ]; then skip=0; continue; fi
    case "$a" in
      -S|--staged) staged=1 ;;
      -W|--worktree) worktree=1 ;;
      -s|--source) skip=1 ;;
      --*) ;;
      -*) short_has "$a" S && staged=1; short_has "$a" W && worktree=1 ;;
      *) broad_path "$a" && hit=$a ;;
    esac
  done
  [ -z "$hit" ] && return 0
  if [ "$staged" -eq 1 ] && [ "$worktree" -eq 0 ]; then return 0; fi
  deny "forcefield: blocked git restore $hit, which discards every uncommitted change under it. Run git stash push --include-untracked to set the changes aside instead, or restore single files by name. $TAIL"
}

rule_switch() {
  local a want_c=0
  for a in "$@"; do
    if [ "$want_c" -eq 1 ]; then
      want_c=0
      is_protected "$a" && deny "forcefield: blocked git switch -C $a, which resets the protected branch $a and can orphan its commits. Switch to it without -C, or create a new branch with -c. $TAIL"
      continue
    fi
    case "$a" in
      -f|--force|--discard-changes)
        deny "forcefield: blocked git switch $a, which throws away uncommitted changes to switch branches. Commit or stash them first. $TAIL" ;;
      -C|--force-create) want_c=1 ;;
      --force-create=*)
        is_protected "${a#*=}" && deny "forcefield: blocked git switch $a, which resets the protected branch ${a#*=} and can orphan its commits. $TAIL" ;;
      --) break ;;
    esac
  done
  return 0
}

rule_branch() {
  local a del=0 force=0 move=0 forcemove=0 copy=0 forcecopy=0 names=""
  local -a pos
  pos=()
  for a in "$@"; do
    case "$a" in
      --delete) del=1 ;;
      --force) force=1 ;;
      --move) move=1 ;;
      -D) del=1; force=1 ;;
      -M) forcemove=1 ;;
      --copy) copy=1 ;;
      -C) forcecopy=1 ;;
      --*) ;;
      -*)
        short_has "$a" d && del=1
        short_has "$a" D && { del=1; force=1; }
        short_has "$a" f && force=1
        short_has "$a" m && move=1
        short_has "$a" M && forcemove=1
        short_has "$a" c && copy=1
        short_has "$a" C && forcecopy=1 ;;
      *) pos+=("$a") ;;
    esac
  done
  if [ "$del" -eq 1 ] && [ "$force" -eq 1 ]; then
    deny "forcefield: blocked a forced branch delete (git branch -D). It deletes the branch even when its commits are not merged anywhere. Use git branch -d, which refuses unless the work is merged. $TAIL"
  fi
  if [ "$forcemove" -eq 1 ] || { [ "$move" -eq 1 ] && [ "$force" -eq 1 ]; }; then
    deny "forcefield: blocked a forced branch rename (git branch -M), which overwrites any branch that already has the new name. Use git branch -m. $TAIL"
  fi
  if [ "$forcecopy" -eq 1 ] || { [ "$copy" -eq 1 ] && [ "$force" -eq 1 ]; }; then
    deny "forcefield: blocked a forced branch copy (git branch -C), which overwrites any branch that already has the new name. Use git branch -c. $TAIL"
  fi
  if [ "$force" -eq 1 ] && [ "$del" -eq 0 ]; then
    for a in ${pos[@]+"${pos[@]}"}; do
      is_protected "$a" && deny "forcefield: blocked git branch --force on the protected branch $a, which moves it and can orphan its commits. $TAIL"
      break
    done
  fi
  return 0
}

rule_stash() {
  case "${1:-}" in
    drop) deny "forcefield: blocked git stash drop. A dropped stash is gone except as an unreachable commit. Leave it in place (git stash list shows it) unless the user asks to drop it. $TAIL" ;;
    clear) deny "forcefield: blocked git stash clear, which deletes every stash at once. $TAIL" ;;
  esac
  return 0
}

rule_rm() {
  local a force=0 hit=""
  for a in "$@"; do
    case "$a" in
      --force) force=1 ;;
      --cached) return 0 ;;
      --*) ;;
      -*) short_has "$a" f && force=1 ;;
      *) broad_path "$a" && hit=$a ;;
    esac
  done
  if [ "$force" -eq 1 ] && [ -n "$hit" ]; then
    deny "forcefield: blocked git rm -f $hit, which deletes every file under it including uncommitted changes. Remove specific files by name. $TAIL"
  fi
  return 0
}

rule_reflog() {
  local a sub=${1:-}
  case "$sub" in
    delete) deny "forcefield: blocked git reflog delete. The reflog is how lost commits are found again. $TAIL" ;;
    expire)
      for a in "$@"; do
        case "$a" in
          --expire=now|--expire=all|--expire-unreachable=now|--expire-unreachable=all|--expire=0|--expire-unreachable=0)
            deny "forcefield: blocked git reflog expire $a. It erases the record of where branches pointed, the last way to recover work lost by a reset or a rebase. $TAIL" ;;
        esac
      done ;;
  esac
  return 0
}

rule_gc() {
  local a
  for a in "$@"; do
    case "$a" in
      --prune=now|--prune=all|--prune=0)
        deny "forcefield: blocked git gc $a, which deletes unreachable commits immediately instead of after the usual grace period. $TAIL" ;;
    esac
  done
  return 0
}

# ---------------------------------------------------------------- main
INPUT=""
IFS= read -r -d '' INPUT || true

case "$ENABLED" in [Ff][Aa][Ll][Ss][Ee]|0|[Nn][Oo]|[Oo][Ff][Ff]) no_objection ;; esac

json_string command; CMD=$R
dequote "$CMD"
case "$R" in *git*|*HUSKY*) ;; *) no_objection ;; esac

if [ "${#CMD}" -gt "$MAX_LEN" ]; then
  deny "forcefield: this command is too long (${#CMD} bytes) to check safely. Run the git step on its own."
fi

on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ] && [ "$rc" -ne 2 ]; then
    echo "forcefield: the safety check failed internally (exit $rc), so this git command was not run. Run it on its own, or report the problem." >&2
    exit 2
  fi
}
trap on_exit EXIT

json_string cwd; norm_path "$R"; CUR_DIR=${R:-.}
ASSIGNMENTS=""
EXPORTED=""
analyze_string "$CMD" 0
no_objection
