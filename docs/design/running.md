# Running the suite

This document describes how the action's "Run Prova" step turns the action's inputs into a `prova`
command line. For how `prova` gets installed, see [Installing Prova](installing.md).

Each normative statement carries a `<!-- claim: id -->` anchor. A proof in `proofs/run.prova.lua`
names the claims it discharges with `covers`, and `prova owed` lists any claim that no proof covers.

## The default run

<!-- claim: default-command -->
With every input at its default, the action runs `prova --format console` and passes nothing else.
Prova then discovers the manifest itself in the working directory.

<!-- claim: format-input -->
The `format` input becomes `--format <format>`, the first flag on the command line.

## Manifest-driven runs and explicit paths

A run is either manifest-driven or path-driven. The `paths` input decides which.

<!-- claim: manifest-and-profile -->
When `paths` is empty, a non-empty `manifest` input becomes `--manifest <manifest>`, and a non-empty
`profile` input becomes `--profile <profile>`.

<!-- claim: paths-bypass-manifest -->
When `paths` is set, the action passes neither `--manifest` nor `--profile`, even when those inputs
are set. The paths are word-split and passed as positional arguments.

<!-- claim: jobs-in-both-modes -->
A non-empty `jobs` input becomes `--jobs <jobs>` in both manifest-driven and path-driven runs.

## Packages

<!-- claim: packages-become-flags -->
Each non-blank line of the `packages` input becomes one `--package name=source` flag. The action
trims whitespace around the line and around the `=`.

<!-- claim: plugins-still-honored -->
The deprecated `plugins` input is read the same way, and its packages follow those from `packages`.

## Extra arguments

<!-- claim: args-word-split -->
The `args` input is word-split the way a shell command line is, and each word becomes its own
argument.

<!-- claim: argument-order -->
The command line is built in this order: `--format`, then `--manifest` and `--profile`, then
`--jobs`, then the `--package` flags, then the words of `args`, then the paths.

## The result

<!-- claim: exit-code-is-the-result -->
The step exits with `prova`'s exit code. A suite that fails fails the step, so a red suite can't
show up as a green job.
