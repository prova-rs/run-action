# Installing Prova

This document describes how the action's "Install Prova" step picks, verifies, and installs a
released `prova` binary. For how the installed binary runs your suite, see
[Running the suite](running.md).

Each normative statement carries a `<!-- claim: id -->` anchor. A proof in
`proofs/install.prova.lua` names the claims it discharges with `covers`, and `prova owed` lists any
claim that no proof covers.

## Choosing the archive

Prova publishes one tarball per supported platform. The action never builds from source, so a
runner without a matching tarball can't be served.

<!-- claim: archive-per-runner -->
The action reads the runner's OS and architecture from `uname`. Linux maps to `linux` and macOS
(`Darwin`) maps to `macos`. An architecture of `x86_64` or `amd64` maps to `x86_64`, and `aarch64`
or `arm64` maps to `arm64`.

<!-- claim: release-url -->
The `version` input selects the release. The action downloads
`prova-<version>-<platform>-<arch>.tar.gz` from
`https://github.com/prova-rs/prova/releases/download/<version>/`.

<!-- claim: release-layout -->
The names the action computes are the names Prova publishes: a real release downloads, passes its
checksum, and yields a `prova` that reports the requested version.

## Runners the action refuses

The action fails fast on a runner it can't serve, before it downloads anything.

<!-- claim: unsupported-os-refused -->
An OS other than Linux or macOS fails the step with an error that names the supported runners.

<!-- claim: unsupported-arch-refused -->
An architecture other than x86_64 or arm64 fails the step with an error that names the
architecture.

<!-- claim: intel-mac-refused -->
macOS on x86_64 fails the step, because Prova publishes no `macos-x86_64` archive. Nothing is
downloaded.

## Verifying the download

Every release publishes a `.sha256` file beside each archive. Checking it catches a truncated or
tampered download.

<!-- claim: checksum-before-extract -->
The action fetches the `.sha256` file beside the archive and checks the archive against it before it
extracts anything. A mismatch fails the step, and no `prova` is installed.

<!-- claim: checksum-required -->
A release without a `.sha256` file fails the step. A missing checksum is never read as a passing
one.

## Putting prova on PATH

<!-- claim: prova-on-path -->
The action installs `prova` into `RUNNER_TEMP` and adds that directory to `GITHUB_PATH`, so later
steps in the same job can run `prova` directly.
