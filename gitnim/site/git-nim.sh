#!/bin/sh
# gitnim bootstrap: put the Nim binaries that gitnim.lock names into bin/,
# build git-nim from gitnim/ with them, and run it.
# See docs/maintaining.md in https://github.com/nim-works/gitnim.
set -eu

die() {
  echo "git-nim: $*" >&2
  exit 1
}

bin=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
site=$(dirname -- "$bin")
lock="$site/gitnim.lock"
tool="$bin/.git-nim"
stamp="$bin/.git-nim.build"
files="$bin/.git-nim.files"
common=$(git -C "$site" rev-parse --path-format=absolute --git-common-dir)

detect() {
  case "$(uname -s)" in
    Linux) os=linux ;;
    Darwin) os=macosx ;;
    *) die "no binaries for the system $(uname -s)" ;;
  esac
  case "$(uname -m)" in
    x86_64) cpu=x64 ;;
    aarch64|arm64) cpu=arm64 ;;
    armv7l) cpu=armv7l ;;
    i386|i686) cpu=x32 ;;
    *) die "no binaries for the machine $(uname -m)" ;;
  esac
  echo "${os}_${cpu}"
}

digest() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d ' ' -f 1
  else
    shasum -a 256 "$1" | cut -d ' ' -f 1
  fi
}

# true when every file of the last materialization is in bin/
present() {
  [ -f "$files" ] || return 1
  while IFS= read -r name; do
    [ -e "$bin/$name" ] || return 1
  done < "$files"
  return 0
}

# fill the cache directory $1 from the url $2 with the digest $3
fill() {
  mkdir -p "$1"
  part=$(mktemp "$1/download.XXXXXX")
  if ! curl -fsSL -o "$part" "$2"; then
    rm -f "$part"
    die "unable to download $2"
  fi
  actual=$(digest "$part")
  if [ "$actual" != "$3" ]; then
    rm -f "$part"
    die "the digest of $2 is $actual, but gitnim.lock expects $3"
  fi
  stage=$(mktemp -d "$1/stage.XXXXXX")
  if ! tar -xJf "$part" -C "$stage"; then
    rm -rf "$part" "$stage"
    die "unable to extract $2"
  fi
  rm -f "$part"
  for dir in "$stage"/nim-*/bin; do
    if [ -d "$dir" ] && [ ! -d "$1/bin" ]; then
      mv "$dir" "$1/bin"
    fi
  done
  rm -rf "$stage"
  [ -d "$1/bin" ] || die "$2 has no bin/ directory"
}

# put the binaries for the platform $1 into bin/
materialize() {
  [ -f "$lock" ] || return 0
  build=$(awk '$1 == "build" { print $2 }' "$lock")
  [ -n "$build" ] || die "gitnim.lock names no build"
  line=$(awk -v p="$1" '$1 == p { print $2, $3 }' "$lock")
  [ -n "$line" ] || die "gitnim.lock has no binaries for $1"
  if [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$build $1" ] && present; then
    return 0
  fi
  cache="$common/gitnim/builds/$build/$1"
  [ -d "$cache/bin" ] || fill "$cache" "${line#* }" "${line%% *}"
  # forget the binaries of the previous build
  if [ -f "$files" ]; then
    while IFS= read -r name; do
      case "$name" in
        ''|git-nim|.git-nim*) ;;
        *) rm -f "$bin/$name" ;;
      esac
    done < "$files"
  fi
  list=$(mktemp "$bin/.git-nim.files.XXXXXX")
  for path in "$cache"/bin/*; do
    name=$(basename -- "$path")
    cp -pf "$path" "$bin/$name"
    echo "$name" >> "$list"
  done
  mv -f "$list" "$files"
  echo "$build $1" > "$stamp"
}

hook() {
  hooks="$common/hooks"
  [ -e "$hooks/post-checkout" ] && return 0
  mkdir -p "$hooks"
  cat > "$hooks/post-checkout" <<'EOF'
#!/bin/sh
# installed by gitnim: keep bin/ in step with gitnim.lock
[ "${3:-0}" = 1 ] || exit 0
top=$(git rev-parse --show-toplevel) || exit 0
[ -x "$top/bin/git-nim" ] || exit 0
exec "$top/bin/git-nim" --materialize
EOF
  chmod +x "$hooks/post-checkout"
}

if [ "${1:-}" = "--materialize" ]; then
  platform=""
  if [ "${2:-}" = "--platform" ]; then
    platform=${3:-}
    [ -n "$platform" ] || die "--platform needs a name"
  fi
  [ -n "$platform" ] || platform=$(detect)
  materialize "$platform"
  exit 0
fi

hook
if [ -f "$lock" ]; then
  platform=$(detect)
  materialize "$platform"
  tree=$(git -C "$site" rev-parse HEAD:gitnim)
  if [ ! -x "$tool" ] || [ "$(cat "$bin/.git-nim.tree" 2>/dev/null)" != "$tree" ]; then
    "$bin/nim" c --define:release --hints:off "--out:$tool" \
      "$site/gitnim/gitnim.nim" >&2 || die "unable to build git-nim"
    echo "$tree" > "$bin/.git-nim.tree"
  fi
fi
[ -x "$tool" ] || die "git-nim is not built; switch to a branch with gitnim.lock"
exec "$tool" "$@"
