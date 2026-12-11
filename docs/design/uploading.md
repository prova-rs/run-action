# Uploading the results

This document describes how the action uploads a run's results as a workflow artifact, so a
workflow needs no `actions/upload-artifact` step of its own. For how the run itself is built, see
[Running the suite](running.md).

Each normative statement carries a `<!-- claim: id -->` anchor. A proof in `proofs/upload.prova.lua`
names the claims it discharges with `covers`.

## When it uploads

<!-- claim: upload-auto-by-default -->
`upload` is `"auto"` by default: the results are uploaded when the installed prova is 0.30.25 or
newer, the first release that masks secret values in its run record and JUnit report. An older
prova, or one whose version can't be read, uploads nothing and says why in a notice. A build suffix
(`0.30.25+dev.…`) is read as its release.

<!-- claim: upload-true-and-false -->
`"true"` uploads whatever prova's version, and `"false"` never uploads. Any other value is refused
by name.

<!-- claim: upload-runs-on-red -->
With `upload` set, the upload steps run whether or not "Run Prova" passed: each is conditioned on
`always()`. A red run is the one whose results are needed. The action's result is still the run's:
an upload that succeeds after a red run doesn't turn the action green.

## What it uploads, and as what

<!-- claim: default-artifact-name -->
The artifact is named `prova-results-<job>-<os>-<arch>` unless `upload-name` is set, and a leg of a
matrix appends its `strategy.job-index` (`prova-results-<job>-<os>-<arch>-<leg>`), so two jobs, two
runner types of one job, or two legs on one runner type never collide. A run with two artifacts of
one name can't be read by name, and with upload on by default every matrix would make one.

<!-- claim: default-upload-paths -->
Unless `upload-path` is set, the action uploads `<working-directory>/.prova/var/last-run.json`, the
run record `prova attest` reads. prova writes a JUnit report only where `--junit` or the manifest's
`junit` key says, and the action passes no `--junit` (it would override the manifest's), so a JUnit
report is uploaded by naming its path in `upload-path`.

<!-- claim: upload-inputs-override -->
A set `upload-name` or `upload-path` is used as given. `upload-path` takes one path or glob per line.

<!-- claim: hidden-files-included -->
The upload includes hidden files, because `.prova/` is a hidden directory and `upload-artifact`
leaves those out by default. A run that left nothing to upload warns rather than failing, and the
upload action is pinned to a commit SHA.

## Retention

<!-- claim: retention-days -->
`retention-days` sets how many days the uploaded artifact is kept. Empty, the default, keeps the
repository's default retention.

## The evidence in the job summary

<!-- claim: evidence-summary -->
After the run, whether it passed or failed, the action appends a "prova evidence" table to the job
summary, read from the run record (`.prova/var/last-run.json`): the verdict, the commit and tree the
run was for, and its run id. The verdict is the record's (`green`, `red`, `flaky`), except that a red
run whose every failure is infra, with nothing flaky, reads `infra: rerun`. A record from a prova
older than 0.30.25 has no commit, which reads `not recorded`. With `upload` on, it also names the
artifact and how long it is kept. A run that left no record says so, and so does a runner with no
`jq` to read it.
