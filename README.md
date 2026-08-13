# setup-apalache

`setup-apalache` is an Ubuntu-only composite GitHub Action. It installs the exact official Apalache release that a `.tool-versions` file declares.

## Use

Pin the action to the full commit SHA of a revision that passed this repository's CI:

```yaml
- uses: actions/setup-java@b6effb05e454b25005698d916606bdc6ffcbf961 # v5.7.0
  with:
    distribution: temurin
    java-version-file: .tool-versions
- uses: kokjinsam/setup-apalache@<full-commit-sha>
  with:
    version-file: .tool-versions
```

`version-file` is the only input. It is required and must not be empty. A relative path starts at `GITHUB_WORKSPACE`. An absolute path is also accepted. The file must contain exactly one `apalache` entry with exactly one canonical stable `major.minor.patch` version. Other tool entries are ignored. Aliases, ranges, prerelease versions, build metadata, duplicate entries, and multiple values are rejected.

The action supports Ubuntu GitHub-hosted runners only. The caller must install Java before it uses this action. The action has no outputs and adds only the installed Apalache `bin` directory to `GITHUB_PATH`.

## Trust boundary

The action downloads `apalache-<VERSION>.tgz` and `sha256sum.txt` from the matching official `apalache-mc/apalache` GitHub release. It requires one checksum entry for the exact archive and verifies SHA-256 before extraction. It does not discover releases, accept download URLs, or cache files.

Always use a full immutable commit SHA. A branch or tag is not an immutable action reference.

## Development

This repository uses the parent policy exception for a repository whose sole product is a GitHub Action. It has no root Justfile or replacement task runner. The root `.tool-versions` file remains the complete tool version authority.

Local installation uses asdf 0.16.5 directly from the repository root. Register the existing Java and Apalache plugins if they are not already registered, and then install the exact selections:

```bash
asdf plugin add java https://github.com/halcyon/asdf-java.git
asdf plugin add apalache https://github.com/kokjinsam/asdf-apalache.git
asdf install
```

Run syntax validation and the focused tests directly:

```bash
bash -n scripts/setup.sh scripts/install_archive.sh tests/input_contract_test.sh tests/archive_installation_test.sh
tests/input_contract_test.sh
tests/archive_installation_test.sh
```
