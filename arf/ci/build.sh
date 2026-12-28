#!/usr/bin/env bash
# Build this fork's facetimehd module against Arch's kernels and check its patches. For Arch Linux.
#
#   arf/ci/build.sh --deps        print the packages needed, one per line
#   arf/ci/build.sh [BUILD_DIR]   build and check
#                                 (default BUILD_DIR: _arf-build in the checkout)
#
# Everything written goes into BUILD_DIR. The module is not installed or loaded.
# The only network use is `git ls-remote` of upstream, to find the tag that the
# patches are on; ARF_BASE=<commit> names it instead.
#
# Exit status 0 means that every build and check above was made and passed.
# The checks of the patch in arf/tests run before the builds.
# Style findings of checkpatch are reported and do not fail the run. Loading the
# module and the camera are never run here; the summary says so.

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)

upstream=https://github.com/patjak/facetimehd.git
kernels=(linux linux-lts)

if [[ ${1-} == --deps ]]; then
  sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$root/arf/ci/packages"
  exit 0
fi

if [[ ${1-} == -* || $# -gt 1 ]]; then
  echo "usage: $0 --deps | [BUILD_DIR]" >&2
  exit 2
fi

out=$(realpath -m -- "${1:-$root/_arf-build}")
if [[ $root/ == "$out"/* ]]; then
  echo "BUILD_DIR must not be the checkout or a directory above it: $out" >&2
  exit 2
fi
# kbuild splits its M= argument at spaces.
if [[ $out =~ [[:space:]:] ]]; then
  echo "BUILD_DIR must not contain spaces or colons: $out" >&2
  exit 2
fi
# This script deletes parts of BUILD_DIR, so it only takes one of its own.
if [[ -e $out && ! -e $out/.arf-build ]] && [[ -n $(ls -A -- "$out") ]]; then
  echo "BUILD_DIR exists, is not empty and was not made by this script: $out" >&2
  exit 2
fi
mkdir -p "$out/tmp" "$out/logs"
touch "$out/.arf-build"
echo '*' > "$out/.gitignore"
rm -f "$out/logs/"*
export TMPDIR=$out/tmp
export LC_ALL=C
cd "$root"

results=()
failed=0

# record STATUS NAME [REASON]
# "report" is for style findings; every other status but "passed" fails the run.
record () {
  results+=("$(printf '%-8s %s%s' "$1" "$2" "${3:+  ($3)}")")
  [[ $1 == passed || $1 == report ]] || failed=1
}

# The source as it is now: tracked and new files, without BUILD_DIR.
copy_source () {
  rm -rf "$1"
  mkdir -p "$1"
  git ls-files -z --cached --others --exclude-standard |
    while IFS= read -r -d '' file; do
      if [[ -e $file || -L $file ]]; then
        printf '%s\0' "$file"
      fi
    done |
    tar --null --no-recursion --files-from=- -cf - |
    tar -C "$1" -xf -
}

# headers_of KERNEL: the files of the package KERNEL-headers. pacman also answers
# for a package that only provides that name (linux-t2-headers for
# linux-headers), which is another kernel: that is not an answer here.
headers_of () {
  [[ $(pacman -Qq "$1-headers" 2>/dev/null) == "$1-headers" ]] && pacman -Qlq "$1-headers"
}

# kdir_of KERNEL: the build folder that the package KERNEL-headers has, if it has just one.
kdir_of () {
  local files
  local -a dirs
  files=$(headers_of "$1") || return 1
  mapfile -t dirs < <(sed -n 's|^\(/usr/lib/modules/[^/]*/build\)/Makefile$|\1|p' <<< "$files")
  ((${#dirs[@]} == 1)) && printf '%s\n' "${dirs[0]}"
}

# patch_checks KERNEL: arf/tests, compiling for the headers of that kernel package.
# Its last line counts what passed; without that line it did not finish.
patch_checks () {
  local pkg=$1 name="patch checks against $1" kdir log status=0 total
  if ! kdir=$(kdir_of "$pkg"); then
    record 'not run' "$name" "$pkg-headers is not installed"
    return
  fi

  echo "== Patch checks against $pkg"
  log=$out/logs/checks-$pkg.log
  python3 -B arf/tests/test_distribution.py "$root" "$kdir" 2>&1 | tee "$log" || status=$?
  total=$(sed -n 's|^\([0-9]*/[0-9]*\) passed$|\1|p' "$log")
  if ((status == 0)) && [[ -n $total ]]; then
    record passed "$name" "$total"
  else
    record FAILED "$name" "${total:-it did not finish, status $status}"
  fi
}

# build_for PACKAGE: the module against the headers of that kernel package.
build_for () {
  local pkg=$1 kdir release src log module vermagic

  if ! kdir=$(kdir_of "$pkg"); then
    record 'not run' "build against $pkg" "$pkg-headers is not installed"
    record 'not run' "modinfo for $pkg" 'no module'
    return
  fi
  release=${kdir#/usr/lib/modules/}
  release=${release%/build}

  echo "== Building against $pkg $release"
  src=$out/$pkg
  log=$out/logs/build-$pkg.log
  copy_source "$src"
  # KCFLAGS reaches the files of this module only: the kernel is built already.
  # modpost's warnings are not the compiler's, so they are looked for in the log.
  if ! make -C "$kdir" M="$src" KCFLAGS=-Werror modules 2>&1 | tee "$log"; then
    record FAILED "build against $pkg" "$release"
    record 'not run' "modinfo for $pkg" 'the build failed'
    return
  fi
  if grep -q '^WARNING: ' "$log"; then
    record FAILED "build against $pkg" "$release: modpost warned"
  else
    record passed "build against $pkg" "$release, warnings are errors"
  fi

  echo "== modinfo, $pkg"
  module=$src/facetimehd.ko
  if ! modinfo "$module" | tee "$out/logs/modinfo-$pkg.log"; then
    record FAILED "modinfo for $pkg"
    return
  fi
  vermagic=$(modinfo -F vermagic "$module")
  if [[ ${vermagic%% *} == "$release" ]]; then
    record passed "modinfo for $pkg" "vermagic $release"
  else
    record FAILED "modinfo for $pkg" "vermagic ${vermagic%% *}, not $release"
  fi
}

# Print the commit of the newest upstream release tag in the history of HEAD.
upstream_base () {
  if [[ -n ${ARF_BASE-} ]]; then
    git rev-parse --verify --quiet "$ARF_BASE^{commit}"
    return
  fi
  local list sha ref distance best='' least=''
  list=$(GIT_TERMINAL_PROMPT=0 git ls-remote --tags "$upstream") || return 1
  while read -r sha ref; do
    # an annotated tag has a second line, "<tag>^{}", with its commit
    [[ ${ref%'^{}'} =~ ^refs/tags/[0-9]+(\.[0-9]+)+$ ]] || continue
    git merge-base --is-ancestor "$sha" HEAD 2>/dev/null || continue
    distance=$(git rev-list --count "$sha..HEAD")
    if [[ -z $least ]] || ((distance < least)); then
      least=$distance
      best=$sha
    fi
  done <<< "$list"
  [[ -n $best ]] && git rev-parse --verify --quiet "$best^{commit}"
}

# The kernel's style check on what the series changes: everything that differs
# from the upstream tag, apart from the fork's own files.
check_style () {
  local files dir script='' base pkg diff log status=0 total
  for pkg in "${kernels[@]}"; do
    files=$(headers_of "$pkg") || continue
    dir=$(sed -n 's|^\(/usr/lib/modules/[^/]*/build/scripts/checkpatch\.pl\)$|\1|p' <<< "$files")
    if [[ -n $dir ]]; then
      script=$dir
      break
    fi
  done
  if [[ -z $script ]]; then
    record 'not run' checkpatch 'no headers package here has scripts/checkpatch.pl'
    return
  fi
  if ! base=$(upstream_base); then
    record 'not run' checkpatch 'no upstream tag found in the history (needs the full history and the network, or ARF_BASE)'
    return
  fi

  echo "== checkpatch, changes since $(git rev-parse --short "$base")"
  diff=$out/series.diff
  git diff --no-ext-diff --no-color "$base" -- . ':(exclude)arf' ':(exclude)ARF-README.md' \
    ':(exclude)AGENTS.md' ':(exclude)AGENTS-override.md' ':(exclude).github' > "$diff"
  if [[ ! -s $diff ]]; then
    record passed checkpatch 'the series changes no file'
    return
  fi
  git apply --stat "$diff"

  log=$out/logs/checkpatch.log
  perl "$script" --no-tree --no-signoff - < "$diff" > "$log" 2>&1 || status=$?
  cat "$log"
  # 0: clean, 1: findings. Without its count line it did not finish.
  total=$(sed -n 's/^total: \(.* lines checked\)$/\1/p' "$log")
  if ((status > 1)) || [[ -z $total ]]; then
    record FAILED checkpatch "it ended with status $status"
  elif ((status)); then
    record report checkpatch "style only: $total"
  else
    record passed checkpatch "$total"
  fi
}

for pkg in "${kernels[@]}"; do
  patch_checks "$pkg"
done
for pkg in "${kernels[@]}"; do
  build_for "$pkg"
done
check_style

echo
echo '== Summary'
printf '%s\n' "${results[@]}"
echo 'not run: loading the module and the camera (needs the hardware)'
if ((failed)); then
  echo 'RESULT: FAILED'
else
  echo 'RESULT: passed (of what was run)'
fi
exit "$failed"
