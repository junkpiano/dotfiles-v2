# -*- mode: sh; sh-shell: bash -*-
# vim: set filetype=bash:
# shellcheck shell=bash disable=SC1090,SC1091

[[ -n "$BASH_VERSION" && $- == *i* ]] || return   # scripts, scp, and non-bash shells that source this by mistake: nothing below applies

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

# --- history: big, shared across terminals, with timestamps ---
HISTSIZE=50000 HISTFILESIZE=100000
HISTCONTROL=ignoreboth:erasedups HISTTIMEFORMAT='%F %T '
shopt -s histappend cmdhist

# --- behavior ---
shopt -s checkwinsize globstar autocd cdspell dirspell no_empty_cmd_completion 2>/dev/null   # globstar/autocd/dirspell need bash 4+; macOS's stock /bin/bash is 3.2
if [[ -o emacs || -o vi ]]; then bind 'set completion-ignore-case on' 'set show-all-if-ambiguous on' 'set mark-symlinked-directories on' 'set colored-stats on'; bind '"\e[A": history-search-backward' '"\e[B": history-search-forward'; fi   # only with line editing (M-x shell runs bash --noediting); up/down: search history by what is typed

# --- completion ---
if ! shopt -oq posix; then
  for f in /usr/share/bash-completion/bash_completion /etc/bash_completion \
           "${ZEROBREW_PREFIX:-/nonexistent}/etc/profile.d/bash_completion.sh"; do
    if [[ -r "$f" ]]; then . "$f"; break; fi
  done
fi

# --- prompt: host:dir (branch*=), then $ on its own line (exit status in red before it when non-zero) ---
for f in /usr/lib/git-core/git-sh-prompt "${ZEROBREW_PREFIX:-/nonexistent}/etc/bash_completion.d/git-prompt.sh"; do
  if [[ -r "$f" ]]; then . "$f"; break; fi
done
unset f
# shellcheck disable=SC2034  # read by __git_ps1
GIT_PS1_SHOWDIRTYSTATE=1 GIT_PS1_SHOWUPSTREAM=auto
__prompt() {
  local status=$? branch=''
  declare -F __git_ps1 >/dev/null && branch=$(__git_ps1 ' (%s)')
  PS1='\[\e[36m\]\h\[\e[0m\]:\[\e[34m\]\w\[\e[33m\]'"$branch"'\[\e[0m\]\n'
  (( status != 0 )) && PS1+='\[\e[31m\]'"$status"'\[\e[0m\] '
  PS1+='\$ '
  history -a   # write each command right away, so other terminals can load it
}
PROMPT_COMMAND=__prompt   # set before mise, which adds its own hook

# --- tools (each only if installed) ---
command -v mise >/dev/null && eval "$(mise activate bash)"
[[ -o emacs || -o vi ]] && [[ -r /usr/share/doc/fzf/examples/key-bindings.bash ]] && . /usr/share/doc/fzf/examples/key-bindings.bash   # fzf from apt: Ctrl-R, Ctrl-T, Alt-C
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
if [[ -r /usr/share/bash-completion/completions/git ]]; then . /usr/share/bash-completion/completions/git; __git_complete gco _git_checkout; __git_complete gc _git_commit; __git_complete gc! _git_commit; fi # Tab after gco: branch names; after gc, gc!: options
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
if [[ -r "$HOME/.bash_aliases" ]]; then . "$HOME/.bash_aliases"; fi
if [[ -r "$HOME/.bashrc.local" ]]; then . "$HOME/.bashrc.local"; fi


# Added by Antigravity CLI installer
export PATH="/home/yusuke/.local/bin:$PATH"
