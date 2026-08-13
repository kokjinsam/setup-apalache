#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
install_script=$root/scripts/install_archive.sh
test_root=$(mktemp -d "${TMPDIR:-/tmp}/setup-apalache-archive.XXXXXX")
version=0.58.3
tests=0

fail() {
  printf 'archive installation test: %s\n' "$*" >&2
  exit 1
}

pass() {
  tests=$((tests + 1))
}

new_case() {
  local name=$1 case_dir=$test_root/$1
  mkdir "$case_dir"
  printf '%s\n' "$case_dir"
}

make_archive() {
  local case_dir=$1 reported_version=$2 mode=${3:-normal}
  local source_dir=$case_dir/source archive_root=$case_dir/source/apalache-$version
  local archive=$case_dir/apalache-$version.tgz
  mkdir -p "$archive_root/bin" "$archive_root/lib"

  printf '#!/usr/bin/env bash\nprintf "%%s\\n" %q\n' "$reported_version" > "$archive_root/bin/apalache-mc"
  printf 'fake jar\n' > "$archive_root/lib/apalache.jar"

  case "$mode" in
    normal) ;;
    two-roots)
      mkdir "$source_dir/extra"
      printf 'extra\n' > "$source_dir/extra/file"
      ;;
    missing-executable)
      mv "$archive_root/bin/apalache-mc" "$case_dir/omitted-apalache-mc"
      ;;
    missing-jar)
      mv "$archive_root/lib/apalache.jar" "$case_dir/omitted-apalache.jar"
      ;;
    symbolic-bin)
      mv "$archive_root/bin" "$archive_root/real-bin"
      ln -s real-bin "$archive_root/bin"
      ;;
    symbolic-lib)
      mv "$archive_root/lib" "$archive_root/real-lib"
      ln -s real-lib "$archive_root/lib"
      ;;
    outside-executable)
      mv "$archive_root/bin/apalache-mc" "$case_dir/outside-apalache-mc"
      ln -s "$case_dir/outside-apalache-mc" "$archive_root/bin/apalache-mc"
      ;;
    *) fail "unknown archive mode: $mode" ;;
  esac

  tar -czf "$archive" -C "$source_dir" .
  printf '%s  %s\n' "$(sha256sum "$archive" | awk '{ print $1 }')" "$(basename "$archive")" > \
    "$case_dir/sha256sum.txt"
}

install_case() {
  local case_dir=$1
  "$install_script" \
    "$case_dir/apalache-$version.tgz" \
    "$case_dir/sha256sum.txt" \
    "$version" \
    "$case_dir" \
    "$case_dir/github-path"
}

expect_failure() {
  local name=$1 diagnostic=$2 case_dir=$3
  local stderr_file=$case_dir/stderr
  if install_case "$case_dir" > /dev/null 2> "$stderr_file"; then
    fail "$name unexpectedly succeeded"
  fi
  grep -Fq "$diagnostic" "$stderr_file" || fail "$name did not report: $diagnostic"
  pass
}

assert_not_extracted() {
  local name=$1 case_dir=$2
  [[ ! -e $case_dir/extracted ]] || fail "$name extracted the archive before checksum verification"
}

assert_success() {
  local name=$1 reported_version=$2 case_dir resolved_case_dir path_line executable
  case_dir=$(new_case "$name")
  resolved_case_dir=$(realpath "$case_dir")
  make_archive "$case_dir" "$reported_version"
  install_case "$case_dir"
  [[ $(wc -l < "$case_dir/github-path") -eq 1 ]] || fail "$name wrote an incorrect PATH count"
  path_line=$(sed -n '1p' "$case_dir/github-path")
  case "$path_line" in
    "$resolved_case_dir"/*/bin) ;;
    *) fail "$name wrote a PATH entry outside temporary storage" ;;
  esac
  executable=$path_line/apalache-mc
  [[ -x $executable ]] || fail "$name did not install an executable below temporary storage"
  case "$executable" in
    "$resolved_case_dir"/*) ;;
    *) fail "$name executable is outside temporary storage" ;;
  esac
  pass
}

case_dir=$(new_case missing-checksum)
make_archive "$case_dir" "$version"
printf '%064d  other.tgz\n' 0 > "$case_dir/sha256sum.txt"
expect_failure missing-checksum 'expected exactly one checksum entry' "$case_dir"
assert_not_extracted missing-checksum "$case_dir"

case_dir=$(new_case duplicate-checksum)
make_archive "$case_dir" "$version"
line=$(sed -n '1p' "$case_dir/sha256sum.txt")
printf '%s\n%s\n' "$line" "$line" > "$case_dir/sha256sum.txt"
expect_failure duplicate-checksum 'expected exactly one checksum entry' "$case_dir"
assert_not_extracted duplicate-checksum "$case_dir"

case_dir=$(new_case checksum-mismatch)
make_archive "$case_dir" "$version"
printf '%064d  apalache-%s.tgz\n' 0 "$version" > "$case_dir/sha256sum.txt"
expect_failure checksum-mismatch 'SHA-256 checksum mismatch' "$case_dir"
assert_not_extracted checksum-mismatch "$case_dir"

for case_entry in \
  'multiple-roots|two-roots|expected exactly one top-level archive directory' \
  'missing-executable|missing-executable|archive does not contain regular file bin/apalache-mc' \
  'missing-jar|missing-jar|archive does not contain regular file lib/apalache.jar' \
  'symbolic-bin|symbolic-bin|archive bin directory must not be a symbolic link' \
  'symbolic-lib|symbolic-lib|archive lib directory must not be a symbolic link' \
  'required-containment|outside-executable|bin/apalache-mc resolves outside'; do
  name=${case_entry%%|*}
  remainder=${case_entry#*|}
  mode=${remainder%%|*}
  diagnostic=${remainder#*|}
  case_dir=$(new_case "$name")
  make_archive "$case_dir" "$version" "$mode"
  expect_failure "$name" "$diagnostic" "$case_dir"
done

case_dir=$(new_case installed-version-mismatch)
make_archive "$case_dir" 0.58.2
expect_failure installed-version-mismatch 'expected Apalache 0.58.3' "$case_dir"

case_dir=$(new_case extra-version-output)
make_archive "$case_dir" $'0.58.3\nextra output'
expect_failure extra-version-output 'expected Apalache 0.58.3' "$case_dir"

assert_success bare-version "$version"
assert_success v-prefixed-version "v$version"

printf 'archive installation test: %d checks passed; temporary files: %s\n' "$tests" "$test_root"
