#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf 'install-apalache: %s\n' "$*" >&2
  exit 1
}

[[ $# -eq 5 ]] || fail "expected archive, checksum, version, temporary directory, and GITHUB_PATH arguments"

archive_path=$1
checksum_path=$2
expected_version=$3
temporary_dir=$4
github_path=$5

[[ -f $archive_path && ! -L $archive_path ]] || fail "archive is not a regular file: $archive_path"
[[ -f $checksum_path && ! -L $checksum_path ]] || fail "checksum file is not a regular file: $checksum_path"
[[ $expected_version =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || \
  fail "expected version must be canonical stable major.minor.patch"
[[ -d $temporary_dir ]] || fail "temporary directory does not exist: $temporary_dir"
[[ -n $github_path ]] || fail "GITHUB_PATH destination must not be empty"

archive_name=$(basename "$archive_path")
expected_archive=apalache-$expected_version.tgz
[[ $archive_name == "$expected_archive" ]] || fail "expected archive name $expected_archive, got $archive_name"

checksums=()
while IFS= read -r checksum; do
  checksums+=("$checksum")
done < <(
  awk -v archive="$archive_name" '
    NF == 2 {
      name = $2
      sub(/^\*/, "", name)
      if (name == archive) print $1
    }
  ' "$checksum_path"
)

[[ ${#checksums[@]} -eq 1 ]] || fail "expected exactly one checksum entry for $archive_name"
expected_checksum=${checksums[0]}
[[ $expected_checksum =~ ^[[:xdigit:]]{64}$ ]] || fail "invalid SHA-256 checksum for $archive_name"

actual_checksum=$(sha256sum "$archive_path" | awk '{ print $1 }')
actual_checksum=$(printf '%s' "$actual_checksum" | tr '[:upper:]' '[:lower:]')
expected_checksum=$(printf '%s' "$expected_checksum" | tr '[:upper:]' '[:lower:]')
[[ $actual_checksum == "$expected_checksum" ]] || fail "SHA-256 checksum mismatch for $archive_name"

extract_dir=$temporary_dir/extracted
[[ ! -e $extract_dir ]] || fail "extraction destination already exists: $extract_dir"
mkdir "$extract_dir"
tar -xzf "$archive_path" -C "$extract_dir"

shopt -s dotglob nullglob
top_level=("$extract_dir"/*)
shopt -u dotglob nullglob
[[ ${#top_level[@]} -eq 1 && -d ${top_level[0]} && ! -L ${top_level[0]} ]] || \
  fail "expected exactly one top-level archive directory"

apalache_root=${top_level[0]}
bin_dir=$apalache_root/bin
lib_dir=$apalache_root/lib
executable=$bin_dir/apalache-mc
jar=$lib_dir/apalache.jar

[[ -d $bin_dir ]] || fail "archive does not contain directory bin"
[[ -d $lib_dir ]] || fail "archive does not contain directory lib"
[[ -f $executable ]] || fail "archive does not contain regular file bin/apalache-mc"
[[ -f $jar ]] || fail "archive does not contain regular file lib/apalache.jar"

resolved_extract_dir=$(realpath "$extract_dir")
resolved_root=$(realpath "$apalache_root")
resolved_bin=$(realpath "$bin_dir")
resolved_lib=$(realpath "$lib_dir")
resolved_executable=$(realpath "$executable")
resolved_jar=$(realpath "$jar")

require_below() {
  local boundary=$1 candidate=$2 label=$3
  case "$candidate" in
    "$boundary"/*) ;;
    *) fail "$label resolves outside $boundary" ;;
  esac
}

require_below "$resolved_extract_dir" "$resolved_root" "archive root"
require_below "$resolved_root" "$resolved_bin" "bin"
require_below "$resolved_root" "$resolved_lib" "lib"
require_below "$resolved_root" "$resolved_executable" "bin/apalache-mc"
require_below "$resolved_root" "$resolved_jar" "lib/apalache.jar"

[[ ! -L $bin_dir ]] || fail "archive bin directory must not be a symbolic link"
[[ ! -L $lib_dir ]] || fail "archive lib directory must not be a symbolic link"
[[ ! -L $executable ]] || fail "archive bin/apalache-mc must not be a symbolic link"
[[ ! -L $jar ]] || fail "archive lib/apalache.jar must not be a symbolic link"

chmod +x "$executable"
[[ -x $executable ]] || fail "bin/apalache-mc is not executable"
if ! installed_version=$("$executable" version 2>&1); then
  fail "bin/apalache-mc version probe failed"
fi
[[ $installed_version == "$expected_version" || $installed_version == "v$expected_version" ]] || \
  fail "expected Apalache $expected_version, got: $installed_version"

printf '%s\n' "$resolved_bin" >> "$github_path"
