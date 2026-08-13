#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
setup_script=$root/scripts/setup.sh
test_root=$(mktemp -d "${TMPDIR:-/tmp}/setup-apalache-input.XXXXXX")
curl_dir=$test_root/curl-bin
curl_record=$test_root/curl-record
tests=0

fail() {
  printf 'input contract test: %s\n' "$*" >&2
  exit 1
}

pass() {
  tests=$((tests + 1))
}

mkdir "$curl_dir"
# The single quotes preserve the stub's variables until the stub runs.
# shellcheck disable=SC2016
printf '%s\n' '#!/usr/bin/env bash' \
  'set -euo pipefail' \
  'url=${!#}' \
  'printf "%s\\n" "$url" >> "$CURL_RECORD"' \
  'output=' \
  'while [[ $# -gt 0 ]]; do' \
  '  if [[ $1 == --output ]]; then output=$2; shift 2; else shift; fi' \
  'done' \
  '[[ -n $output ]]' \
  ': > "$output"' > "$curl_dir/curl"
chmod +x "$curl_dir/curl"

run_setup() {
  local version_file=$1 runner_os=${2:-Linux} runner_environment=${3-github-hosted}
  PATH="$curl_dir:$PATH" \
    CURL_RECORD=$curl_record \
    RUNNER_OS=$runner_os \
    RUNNER_ENVIRONMENT=$runner_environment \
    GITHUB_WORKSPACE=$test_root \
    RUNNER_TEMP=$test_root \
    GITHUB_PATH=$test_root/github-path \
    GITHUB_ACTION_PATH=$root \
    INPUT_VERSION_FILE=$version_file \
    "$setup_script"
}

write_versions() {
  local name=$1 content=$2
  printf '%s\n' "$content" > "$test_root/$name"
}

expect_input_failure() {
  local name=$1 diagnostic=$2 version_file=$3 runner_os=${4:-Linux} runner_environment=${5-github-hosted}
  local stderr_file=$test_root/$name.stderr
  : > "$curl_record"
  if run_setup "$version_file" "$runner_os" "$runner_environment" > /dev/null 2> "$stderr_file"; then
    fail "$name unexpectedly succeeded"
  fi
  grep -Fq "$diagnostic" "$stderr_file" || fail "$name did not report: $diagnostic"
  [[ ! -s $curl_record ]] || fail "$name called curl"
  pass
}

assert_fixed_downloads() {
  local name=$1 version_file=$2
  local stderr_file=$test_root/$name.stderr
  local version=0.58.3 release=https://github.com/apalache-mc/apalache/releases/download/v0.58.3
  : > "$curl_record"
  if run_setup "$version_file" > /dev/null 2> "$stderr_file"; then
    fail "$name unexpectedly completed with stub downloads"
  fi
  [[ $(wc -l < "$curl_record") -eq 2 ]] || fail "$name did not call curl exactly twice"
  [[ $(sed -n '1p' "$curl_record") == "$release/apalache-$version.tgz" ]] || \
    fail "$name used an incorrect archive URL"
  [[ $(sed -n '2p' "$curl_record") == "$release/sha256sum.txt" ]] || \
    fail "$name used an incorrect checksum URL"
  pass
}

write_versions valid 'apalache 0.58.3'
expect_input_failure unsupported-os 'RUNNER_OS must be Linux' valid Darwin github-hosted
expect_input_failure missing-runner-environment 'RUNNER_ENVIRONMENT is required' valid Linux ''
expect_input_failure self-hosted 'RUNNER_ENVIRONMENT must be github-hosted' valid Linux self-hosted
expect_input_failure empty-version-file 'version-file is required and must not be empty' ''
expect_input_failure missing-file 'version file does not exist' does-not-exist

write_versions missing-entry 'java temurin-17.0.20+8'
expect_input_failure missing-entry 'expected exactly one apalache entry' missing-entry
write_versions duplicate $'apalache 0.58.3\napalache 0.58.3'
expect_input_failure duplicate 'expected exactly one apalache entry' duplicate
write_versions multiple 'apalache 0.58.3 0.58.2'
expect_input_failure multiple 'must contain exactly one version token' multiple

for case_entry in \
  'invalid|apalache nope' \
  'leading-zero|apalache 00.58.3' \
  'prerelease|apalache 0.58.3-rc.1' \
  'build-metadata|apalache 0.58.3+build.1' \
  'alias|apalache latest' \
  'range|apalache ^0.58.3'; do
  name=${case_entry%%|*}
  content=${case_entry#*|}
  write_versions "$name" "$content"
  expect_input_failure "$name" 'must be canonical stable major.minor.patch' "$name"
done

write_versions unrelated $'java temurin-17.0.20+8\napalache 0.58.3\nnodejs 24.5.0'
assert_fixed_downloads unrelated unrelated
assert_fixed_downloads relative valid
assert_fixed_downloads absolute "$test_root/valid"

printf 'input contract test: %d checks passed; temporary files: %s\n' "$tests" "$test_root"
