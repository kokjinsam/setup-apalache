#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf 'setup-apalache: %s\n' "$*" >&2
  exit 1
}

[[ ${RUNNER_OS:-} == Linux ]] || fail "RUNNER_OS must be Linux"
[[ -n ${RUNNER_ENVIRONMENT:-} ]] || fail "RUNNER_ENVIRONMENT is required"
[[ $RUNNER_ENVIRONMENT == github-hosted ]] || fail "RUNNER_ENVIRONMENT must be github-hosted"

version_input=${INPUT_VERSION_FILE:-}
[[ -n $version_input ]] || fail "version-file is required and must not be empty"

if [[ $version_input == /* ]]; then
  version_file=$version_input
else
  [[ -n ${GITHUB_WORKSPACE:-} ]] || fail "GITHUB_WORKSPACE is required for a relative version-file"
  version_file=$GITHUB_WORKSPACE/$version_input
fi
[[ -f $version_file ]] || fail "version file does not exist: $version_file"

entries=()
while IFS=$'\t' read -r field_count candidate; do
  entries+=("$field_count:$candidate")
done < <(awk '$1 == "apalache" { print NF "\t" $2 }' "$version_file")

[[ ${#entries[@]} -eq 1 ]] || fail "expected exactly one apalache entry in $version_file"
entry=${entries[0]}
field_count=${entry%%:*}
version=${entry#*:}
[[ $field_count -eq 2 ]] || fail "the apalache entry must contain exactly one version token"
[[ $version =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || \
  fail "the apalache version must be canonical stable major.minor.patch: $version"

[[ -n ${RUNNER_TEMP:-} && -d $RUNNER_TEMP ]] || fail "RUNNER_TEMP must be an existing directory"
[[ -n ${GITHUB_PATH:-} ]] || fail "GITHUB_PATH is required"

archive_name=apalache-$version.tgz
release_url=https://github.com/apalache-mc/apalache/releases/download/v$version
work_dir=$(mktemp -d "$RUNNER_TEMP/setup-apalache-$version.XXXXXX")
archive_path=$work_dir/$archive_name
checksum_path=$work_dir/sha256sum.txt

curl --fail --location --silent --show-error --output "$archive_path" "$release_url/$archive_name"
curl --fail --location --silent --show-error --output "$checksum_path" "$release_url/sha256sum.txt"

"$GITHUB_ACTION_PATH/scripts/install_archive.sh" \
  "$archive_path" \
  "$checksum_path" \
  "$version" \
  "$work_dir" \
  "$GITHUB_PATH"
