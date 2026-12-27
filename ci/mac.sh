#!/usr/bin/env bash
# The Mac's part of a release, from the workstation (the release skill; the mac-dev skill has the Mac itself). The Mac
# is the maintainer's everyday laptop: this copies the checkout there, runs mac/apple.sh in a Terminal window of the
# maintainer's session, where signing reaches the login keychain, waits for it over SSH and copies its results back.
#
#   ci/mac.sh sync                    this checkout to the Mac, work not yet committed included, without --delete;
#                                     then the files the Mac's copy has that this checkout has not (git deleted them
#                                     here), neither tracked nor ignored there, removed, each named
#   ci/mac.sh run RUN [--put FILE]... -- ARGUMENTS...
#                                     mac/apple.sh RUN ARGUMENTS... in a Terminal window there, from a command file
#                                     made from mac/apple.command.in; each FILE is copied into its folder first
#                                     (mac/build/runs/RUN/, where ARGUMENTS name it so); waits for its end, printing a
#                                     line as each step ends, then its summary, and exits as it did
#   ci/mac.sh get PATH DIRECTORY      a file of the Mac's checkout, copied into DIRECTORY here
#   ci/mac.sh put FILE DIRECTORY      a file from here into DIRECTORY of the Mac's checkout
#   ci/mac.sh sh COMMAND              a command in the Mac's checkout, in a login shell
#
# Reads from the environment, else from the git-ignored ci/.env.local (KEY=value lines): MAC_HOST, user@address of the
# Mac; MAC_SSH_OPTIONS, the ssh options that reach it (-i KEY -o IdentitiesOnly=yes); MAC_CHECKOUT, the checkout there
# (default Developer/Private/verso, under the home folder); MAC_RUN_MINUTES, how long a run may take (default 150);
# MAC_SYNC_SOURCE, the tree `sync` copies (default this checkout; ci/release.sh build gives its worktree of the commit,
# with MAC_CHECKOUT a checkout of the builds' own there, never the everyday one).
# --dry-run, anywhere on the line, prints what would change on the Mac instead.
set -euo pipefail
cd "$(dirname "$0")/.."

dry_run=no
arguments=()
for argument in "$@"; do
  case $argument in
    --dry-run) dry_run=yes ;;
    *) arguments+=("$argument") ;;
  esac
done
set -- ${arguments[@]+"${arguments[@]}"}

if [ -f ci/.env.local ]; then
  set -a
  # shellcheck source=/dev/null
  . ci/.env.local
  set +a
fi
: "${MAC_HOST:?MAC_HOST (user@address of the Mac) is not set: put it in ci/.env.local}"
checkout=${MAC_CHECKOUT:-Developer/Private/verso}
# One connection, kept for ten minutes, so each call costs a round trip and not a handshake.
# shellcheck disable=SC2206 # the options are words
ssh_options=(${MAC_SSH_OPTIONS:-} -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=30
  -o ControlMaster=auto -o "ControlPath=$HOME/.ssh/cm-verso-mac-%C" -o ControlPersist=10m)

die() {
  echo "ci/mac.sh: $*" >&2
  exit 1
}

# remote COMMAND: run it in a login zsh in the Mac's checkout (Homebrew's tools and rustup are found only there).
remote() {
  # shellcheck disable=SC2029 # expanded here, on purpose
  ssh "${ssh_options[@]}" "$MAC_HOST" "zsh -lc $(printf '%q' "cd $checkout && $1")" </dev/null
}

sync_checkout() {
  [ $# -eq 0 ] || die "usage: ci/mac.sh sync"
  local stale
  # What only the Mac has stays: its signing team (mac/Config/Local.xcconfig), its key IDs (mac/.env.local), its
  # builds. The lab's credentials never go, nor agents' worktrees, nor the workstation's own builds.
  local rsync_command=(rsync -a --exclude /target/ --exclude /mac/build/ --exclude /mac/Verso/build/
    --exclude '/mac/Verso/*.xcodeproj/' --exclude /ios/build/ --exclude '/ios/*.xcodeproj/' --exclude '.env*.local'
    --exclude __pycache__ --exclude /.claude/worktrees/ --exclude /press/)
  if [ "$dry_run" = yes ]; then
    echo "dry run, would copy ${MAC_SYNC_SOURCE:-this checkout} to $MAC_HOST:$checkout/ with rsync, then remove what git deleted here"
    return
  fi
  if [ -n "${MAC_SYNC_SOURCE:-}" ]; then
    cd "$MAC_SYNC_SOURCE" || die "no tree $MAC_SYNC_SOURCE to copy"
    ssh "${ssh_options[@]}" "$MAC_HOST" "mkdir -p $checkout" </dev/null
    "${rsync_command[@]}" --exclude /.git -e "ssh ${ssh_options[*]}" ./ "$MAC_HOST:$checkout/"
    # The history with its tags (ci/version.sh reads them), as a repository of its own on the Mac: a worktree's .git
    # is a file naming the main checkout's, so its shared part goes, with this worktree's index and HEAD.
    local git_dir common_dir head
    git_dir=$(git rev-parse --absolute-git-dir)
    common_dir=$(cd "$(git rev-parse --git-common-dir)" && pwd)
    rsync -a --delete --exclude /worktrees/ --exclude /index --exclude /HEAD -e "ssh ${ssh_options[*]}" \
      "$common_dir/" "$MAC_HOST:$checkout/.git/"
    rsync -a -e "ssh ${ssh_options[*]}" "$git_dir/index" "$MAC_HOST:$checkout/.git/index"
    if head=$(git symbolic-ref -q HEAD); then head="ref: $head"; else head=$(git rev-parse HEAD); fi
    printf '%s\n' "$head" | ssh "${ssh_options[@]}" "$MAC_HOST" "cat > $checkout/.git/HEAD"
  else
    "${rsync_command[@]}" -e "ssh ${ssh_options[*]}" ./ "$MAC_HOST:$checkout/"
  fi
  # A file deleted here stays on the Mac after a copy without --delete: there it is neither tracked nor ignored, and
  # here it is not at all. Untracked work copied from here is in both lists, and stays.
  stale=$(comm -13 <(git ls-files --others --exclude-standard | sort) \
    <(remote 'git ls-files --others --exclude-standard' | sort))
  stale=$(printf '%s\n%s\n' "$stale" "$(git ls-files --deleted)" | sed '/^$/d' | sort -u)
  if [ -n "$stale" ]; then
    echo "Removed on the Mac, as git deleted them here:"
    printf '%s\n' "$stale" | sed 's/^/  /'
    # shellcheck disable=SC2029
    printf '%s\n' "$stale" | tr '\n' '\0' | ssh "${ssh_options[@]}" "$MAC_HOST" "cd $checkout && xargs -0 rm -f --"
  fi
  echo "The Mac's checkout is this one: $(git log -1 --format='%h %s')"
}

run_on_mac() {
  local run=${1:?usage: ci/mac.sh run RUN [--put FILE]... -- ARGUMENTS...} puts=() folder command log seen=0 status
  shift
  case $run in -* | */*) die "a run's name is a word: $run" ;; esac
  while [ "${1:-}" = --put ]; do
    puts+=("${2:?--put FILE}")
    shift 2
  done
  [ "${1:-}" != -- ] || shift
  folder=mac/build/runs/$run
  log=$folder/run.log
  command=$(sed -e "s|@RUN@|$run|g" -e "s|@ARGUMENTS@|$(printf '%q ' "$@" | sed 's/[|&\\]/\\&/g')|" mac/apple.command.in)
  if [ "$dry_run" = yes ]; then
    echo "dry run, would run on the Mac, in a Terminal window: mac/apple.sh $run $*"
    for file in ${puts[@]+"${puts[@]}"}; do echo "  with $file in $folder/"; done
    return
  fi
  remote "rm -rf $folder && mkdir -p $folder"
  for file in ${puts[@]+"${puts[@]}"}; do
    scp -q "${ssh_options[@]}" "$file" "$MAC_HOST:$checkout/$folder/"
  done
  # shellcheck disable=SC2029
  printf '%s\n' "$command" | ssh "${ssh_options[@]}" "$MAC_HOST" "cat > $checkout/$folder/run.command && chmod +x $checkout/$folder/run.command"
  remote "open -g -a Terminal $folder/run.command"
  echo "Running mac/apple.sh $run $* on the Mac, in a Terminal window; its log there is $checkout/$log"
  local deadline=$((SECONDS + ${MAC_RUN_MINUTES:-150} * 60)) lines
  while :; do
    # The steps' lines as they come: each step's start and end.
    lines=$(remote "[ -f $log ] && sed -n '$((seen + 1)),\$p' $log || true")
    if [ -n "$lines" ]; then
      seen=$((seen + $(printf '%s\n' "$lines" | wc -l)))
      printf '%s\n' "$lines" | grep -E '^== [a-z-]+: (ok|failed|skipped)' | sed 's/^== /  /' || true
      if status=$(printf '%s\n' "$lines" | sed -n 's/^exit \([0-9][0-9]*\)$/\1/p' | tail -n 1) && [ -n "$status" ]; then
        break
      fi
    fi
    [ "$SECONDS" -lt "$deadline" ] || die "the run on the Mac has not ended after ${MAC_RUN_MINUTES:-150} minutes; its log there is $checkout/$log"
    sleep 20
  done
  remote "sed -n '/^Summary of /,\$p' $log" | grep -v '^exit [0-9]*$'
  return "$status"
}

get_file() {
  local path=${1:?usage: ci/mac.sh get PATH DIRECTORY} directory=${2:?usage: ci/mac.sh get PATH DIRECTORY}
  mkdir -p "$directory"
  scp -q "${ssh_options[@]}" "$MAC_HOST:$checkout/$path" "$directory/"
  echo "$directory/$(basename "$path")"
}

put_file() {
  local file=${1:?usage: ci/mac.sh put FILE DIRECTORY} directory=${2:?usage: ci/mac.sh put FILE DIRECTORY}
  if [ "$dry_run" = yes ]; then
    echo "dry run, would copy $file to the Mac's $directory/"
    return
  fi
  remote "mkdir -p $(printf '%q' "$directory")"
  scp -q "${ssh_options[@]}" "$file" "$MAC_HOST:$checkout/$directory/"
}

case ${1:-} in
  sync) shift; sync_checkout "$@" ;;
  run) shift; run_on_mac "$@" ;;
  get) shift; get_file "$@" ;;
  put) shift; put_file "$@" ;;
  sh) shift; remote "$*" ;;
  *) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
