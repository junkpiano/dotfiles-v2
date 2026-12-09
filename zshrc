# -*- mode: sh; sh-shell: zsh -*-
# vim: set filetype=zsh:
# shellcheck shell=bash disable=SC1090,SC1091,SC2296

[[ -n "$ZSH_VERSION" && -o interactive ]] || return   # scripts and non-zsh shells that source this by mistake: nothing below applies

# --- environment ---
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8
export EDITOR=vim
GPG_TTY=$(tty); export GPG_TTY

path_prepend() { [[ -d "$1" && ":$PATH:" != *":$1:"* ]] && PATH="$1:$PATH"; }
for f in "$HOME/.local/bin" "$HOME/bin" "$HOME/.bun/bin" "$HOME/.opencode/bin"; do path_prepend "$f"; done
if [[ -d /opt/zerobrew/bin ]]; then   # zerobrew on macOS only; its installer's rc block is not kept (see README)
  export ZEROBREW_PREFIX=/opt/zerobrew
  path_prepend "$ZEROBREW_PREFIX/sbin"; path_prepend "$ZEROBREW_PREFIX/bin"
fi
export PATH

# --- history: big, shared live across terminals, with timestamps ---
HISTFILE="$HOME/.zsh_history"
HISTSIZE=50000 SAVEHIST=100000
setopt EXTENDED_HISTORY HIST_IGNORE_ALL_DUPS HIST_IGNORE_SPACE HIST_REDUCE_BLANKS HIST_VERIFY
setopt APPEND_HISTORY SHARE_HISTORY   # SHARE_HISTORY writes and reloads live, replacing bash's manual `history -a` in the prompt

# --- behavior ---
setopt AUTO_CD CORRECT   # cd by typing a dir name; spelling-correct commands (bash's cdspell/dirspell, approximately)
zstyle ':completion:*' completer _complete _correct _approximate   # tolerate typos in completion too
# globstar's `**` glob works in zsh without an option; checkwinsize and no_empty_cmd_completion don't apply here.

if [[ -o emacs || -o vi ]]; then   # only with line editing (M-x shell runs zsh -f); up/down: search history by what is typed
  zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'   # completion-ignore-case
  zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"     # colored-stats
  setopt AUTO_MENU MARK_DIRS                                  # show-all-if-ambiguous, mark-symlinked-directories
  bindkey '^[[A' history-search-backward '^[[B' history-search-forward
fi

# --- completion ---
if [[ -n "$ZEROBREW_PREFIX" ]]; then fpath=("$ZEROBREW_PREFIX/share/zsh/site-functions" $fpath); fi
autoload -Uz compinit && compinit -C

# --- prompt: host:dir (branch*=), then $ on its own line (exit status in red before it when non-zero) ---
autoload -Uz vcs_info
zstyle ':vcs_info:*' check-for-changes true
zstyle ':vcs_info:*' unstagedstr '*'; zstyle ':vcs_info:*' stagedstr '+'   # one style per zstyle call
zstyle ':vcs_info:git:*' formats ' (%b%c%u)'
precmd() { vcs_info }
setopt PROMPT_SUBST
PROMPT='%F{cyan}%m%f:%F{blue}%~%f%F{yellow}${vcs_info_msg_0_}%f'$'\n''%(?..%F{red}%?%f )%# '

# --- tools (each only if installed) ---
command -v mise >/dev/null && eval "$(mise activate zsh)"
if [[ -o emacs || -o vi ]]; then
  for f in /usr/share/doc/fzf/examples/key-bindings.zsh "${ZEROBREW_PREFIX:-/nonexistent}/opt/fzf/shell/key-bindings.zsh"; do
    [[ -r "$f" ]] && { . "$f"; break; }
  done
fi
gf() { local s; s=$(grep -rnI --exclude-dir=.git -- "${1:?usage: gf <pattern> [dir]}" "${2:-.}" | fzf --delimiter : --preview 'awk -v l={2} "NR >= l - 5 && NR <= l + 15" {1}') || return; emacs -nw "+$(cut -d: -f2 <<<"$s")" "${s%%:*}"; }   # grep, narrow in fzf, open the line in Emacs

# --- aliases (interactive only; scripts are unaffected) ---
if [[ "$(uname)" == Darwin ]]; then
  alias ls='ls -FG'
  alias rm='rm -i'
else
  alias ls='ls -F --color=auto'
  alias rm='rm -I --preserve-root=all'   # ask before deleting many files or recursing
fi
alias cp='cp -i' mv='mv -i' grep='grep --color=auto' enw='emacs -nw'

# --- git, with oh-my-zsh's names; extra options pass through (ggpush --force-with-lease) ---
alias gst='git status -sb' gco='git checkout' gc='git commit' gc!='git commit --amend'   # gst: short, with the branch and ahead/behind
compdef gco=git-checkout gc=git-commit 'gc!'=git-commit 2>/dev/null   # Tab after gco: branch names; after gc, gc!: options
gbda() { git branch --merged main | grep -vE '^[*+]|^ *main$' | xargs -r git branch -d; }   # delete branches merged into main (not squash-merged ones)
__git_branch() { git symbolic-ref --quiet --short HEAD || { echo "not on a branch" >&2; return 1; }; }
ggpush() { local b; b=$(__git_branch) || return; git push -u origin "$b" "$@"; }        # -u: track on first push
ggpull() { local b; b=$(__git_branch) || return; git pull --ff-only origin "$b" "$@"; } # never a surprise merge
# gpr <n>: fetch pull request <n> as pr/<n>, list the files it changes, then browse its commits (tig, or git log -p)
gpr() { [[ "${1:-}" =~ ^[0-9]+$ ]] || { echo "usage: gpr <number>" >&2; return 1; }
  local base; base=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD || echo origin/main)
  git fetch -f origin "pull/$1/head:pr/$1" && git diff --stat "$base...pr/$1" &&
  { if command -v tig >/dev/null; then tig "$base..pr/$1"; else git log -p "$base..pr/$1"; fi; }; }
epr() { [[ "${1:-}" =~ ^[0-9]+$ ]] || { echo "usage: epr <number>" >&2; return 1; }; emacs -nw --eval "(my/pr-review $1)"; }   # PR as a diff in Emacs
__pr_title() { local u t; u=$(git remote get-url origin)
  if [[ "$u" == *github.com* ]]; then t=$(gh pr view "$1" --json title -q .title 2>/dev/null)
  else t=$(tea pr ls --repo "$(sed -E 's#^.*[:/]([^/]+/[^/]+)$#\1#; s#\.git$##' <<< "$u")" --state all --limit 100 --fields index,title --output tsv 2>/dev/null | awk -F'\t' -v n="$1" '$1==n {print $2; exit}'); fi
  [[ -n "$t" ]] && echo "$t"; }   # no (#n): GitHub would link it to its own issue n
# gsquash <branch|PR number>: squash it onto an up-to-date main as one commit signed with your key; edit the message; then gship <n>.
# With a number, the message starts from the PR's title (gh for GitHub, tea for Gitea).
gsquash() { local ref="${1:-}" title=""; [[ -n "$ref" ]] || { echo "usage: gsquash <branch|PR number>" >&2; return 1; }
  [[ -z "$(git status --porcelain)" ]] || { echo "commit or stash your changes first" >&2; return 1; }
  git switch main && git pull --ff-only || return   # first, so a checked-out pr/N can be fetched again
  if [[ "$ref" =~ ^[0-9]+$ ]]; then git fetch -f origin "pull/$ref/head:pr/$ref" || return; title=$(__pr_title "$ref"); ref="pr/$ref"; fi
  git merge --squash "$ref" && git commit -S -e -m "${title:-$(git log --reverse --format=%s "main..$ref" | head -1)}" -m "$(git log --reverse --format='- %s' "main..$ref")"; }
gship() { local n="${1:-}" u sha b; [[ "$n" =~ ^[0-9]+$ ]] || { echo "usage: gship <PR number> (on main, after gsquash <n>)" >&2; return 1; }; [[ "$(git branch --show-current)" == main ]] || { echo "gship: run it on main after gsquash" >&2; return 1; }; git push origin main || return; u=$(git remote get-url origin); sha=$(git ls-remote origin "refs/pull/$n/head" | cut -f1); b=$(git ls-remote --heads origin | awk -v s="$sha" 's != "" && $1 == s && $2 != "refs/heads/main" {sub("refs/heads/", "", $2); print $2; exit}'); if [[ "$u" == *github.com* ]]; then gh pr close "$n" --comment "Merged as $(git rev-parse --short HEAD)"; else tea api -X POST "repos/{owner}/{repo}/pulls/$n/merge" -f Do=manually-merged -f merge_commit_id="$(git rev-parse HEAD)" >/dev/null || tea pr close "$n" --repo "$(sed -E 's#^.*[:/]([^/]+/[^/]+)$#\1#; s#\.git$##' <<< "$u")"; fi; git branch -D "pr/$n" 2>/dev/null; [[ -n "$b" ]] && { git branch -D "$b" 2>/dev/null; git push origin --delete "$b"; }; }   # push main, mark PR n merged (Gitea) or close it (GitHub), delete its branches

# --- per-machine: aliases, then private overrides (neither is in this repo) ---
if [[ -r "$HOME/.zsh_aliases" ]]; then . "$HOME/.zsh_aliases"; fi
if [[ -r "$HOME/.zshrc.local" ]]; then . "$HOME/.zshrc.local"; fi


# Added by Antigravity CLI installer
export PATH="/home/yusuke/.local/bin:$PATH"
