# Prova Run Github Action

Run a [Prova](https://github.com/prova-rs/prova) acceptance-test suite inside a GitHub Workflow.
The action installs a released `prova` binary (no Rust toolchain, no build from source) and runs
your suite.

## Basic usage

Run the suite declared in `./prova.toml`:

```yaml
- uses: prova-rs/run-action@v1
```

Run a manifest profile:

```yaml
- uses: prova-rs/run-action@v1
  with:
    profile: ci
```

Run specific files or directories (this bypasses the manifest):

```yaml
- uses: prova-rs/run-action@v1
  with:
    paths: "tests/acceptance"
    jobs: "8"
```

## Inputs

| Input | Default | Description |
| --- | --- | --- |
| `version` | see [`action.yaml`](./action.yaml) | The [Prova release](https://github.com/prova-rs/prova/releases) to install. **Pin it explicitly in your workflow.** The default tracks releases only as fast as this action is updated, and a number restated here drifts from `action.yaml` independently — it said `v0.2.6` while the action said `v0.10.0` — so it is deliberately not repeated. |
| `paths` | — | Files/dirs to run. Set this and the manifest is bypassed. |
| `manifest` | `prova.toml` | Path to the suite manifest |
| `profile` | — | Manifest profile to run |
| `jobs` | — | Run up to N units concurrently |
| `format` | `console` | `console` or `json` (JSONL event stream) |
| `working-directory` | `.` | Directory to run `prova` from |
| `args` | — | Extra arguments appended to the invocation |
| `packages` | — | Ad-hoc packages, one `name = source` per line, layered over the manifest |
| `cache-packages` | `true` | Cache fetched git packages across runs (`false` to disable) |
| `upload` | `auto` | Upload the run record, after a red run too: `auto` from prova 0.30.25 on, `true` always, `false` never |
| `upload-name` | `prova-results-<job>-<os>-<arch>`, plus `-<leg>` in a matrix | The artifact's name |
| `upload-path` | `.prova/var/last-run.json` | What to upload, one path or glob per line |
| `retention-days` | the repository's default | How many days the artifact is kept |

`plugins` and `cache-plugins` still work as deprecated spellings of the last two.

The action also puts `prova` on `PATH`, so later steps in the same job can call it directly.

## Uploading the results

By default the action uploads the run record (`.prova/var/last-run.json` under `working-directory`)
as a workflow artifact, whether the suite passed or failed. The job still fails when the suite does.

The default, `upload: "auto"`, uploads only from prova 0.30.25 or newer, the first release that
masks secret values in what it writes; with an older `version` it uploads nothing and says why.
`"true"` uploads from any version, and `"false"` turns the upload off:

```yaml
- uses: prova-rs/run-action@v1
  with:
    profile: ci
    upload: "false"
```

The artifact is named `prova-results-<job>-<os>-<arch>`, and a matrix leg appends its
`strategy.job-index` (`-0`, `-1`, …). Set `upload-name` for a name of your own, and `upload-path`
(one path or glob per line, from the repository root) to upload something else. prova writes a
JUnit report only where `--junit` or the manifest's `junit` key says, so name that path to upload
it beside the record:

```yaml
- uses: prova-rs/run-action@v1
  with:
    args: --junit target/prova.xml
    upload-path: |
      .prova/var/last-run.json
      target/prova.xml
```
To gate on claims across several jobs, download each job's record and pass it to
`prova attest --record <path>`.
Set `retention-days` to keep the artifact longer or shorter than the repository's default.

After every run, passed or failed, the action appends a "prova evidence" table to the job summary:
the verdict, the commit and tree the run was for, and its run id, read from the run record. A red
run whose every failure is infra reads `infra: rerun`. With `upload` on, the table also names the
artifact and how long it is kept. It needs `jq`, which GitHub's hosted runners have; without it the
summary says so.

## Supply chain

- The release archive is checked against the `.sha256` file published beside it before anything
  from it runs. A mismatch fails the job.
- The one action this action calls, `actions/cache`, is pinned to a commit SHA. Pin this action the
  same way if your policy requires it:
  `uses: prova-rs/run-action@<commit-sha> # v1.x.y`.

## Packages

**Declare packages in `prova.toml`'s `[dependencies]`, not here.** Prova fetches, pins, and caches them the same way
locally and in CI, so `prova` behaves identically everywhere — the whole point. This action needs
*nothing* for declared packages beyond running `prova`; it just adds a cache
(`~/.cache/prova/plugins`, keyed on the manifest) so pinned packages clone once and reuse across runs.
Disable with `cache-packages: false`.

The `packages:` input is an **escape hatch**, not a second place to declare dependencies — reach for
it only when the package is a fact about *this CI job*, not the project:

- a **CI-only** capability you don't want every contributor to fetch locally (e.g. a nightly load
  test), or
- a job that **generates its suite on the fly** and needs a package for the generated code (there's
  no committed manifest to hold it).

Anything a contributor should also get when they run `prova` locally belongs in `prova.toml`. Used as
the escape hatch, it takes one `name = source` per line (path, git URL, or `org/repo@ref` shorthand)
and layers over the manifest:

```yaml
- uses: prova-rs/run-action@v1
  with:
    profile: nightly
    packages: |
      loadtest = acme/prova-loadtest@v2   # CI-only; not in prova.toml on purpose
```

Runners: Linux (x86_64/arm64) and macOS (arm64).

## Example: suite against a CI-provided Postgres

The same suite runs against ephemeral containers on a laptop (via Prova's `docker` module) or
against CI-provided services here — the tests only see connection details through env, set by the
manifest profile.

```yaml
name: acceptance
on: [push, pull_request]

jobs:
  prova:
    runs-on: ubuntu-latest
    services:
      postgres:
        image: postgres:16
        env:
          POSTGRES_PASSWORD: secret
          POSTGRES_DB: orders
        ports:
          - 5432:5432
        options: >-
          --health-cmd "pg_isready"
          --health-interval 5s
          --health-timeout 5s
          --health-retries 10
    env:
      DATABASE_URL: postgres://postgres:secret@localhost:5432/orders
    steps:
      - uses: actions/checkout@v5
      - uses: prova-rs/run-action@v1
        with:
          profile: ci
```

## Design

The action's behavior is specified in two design documents:

- [Installing Prova](docs/design/installing.md): which release archive the action picks for the
  runner, how it verifies the checksum, and which runners it refuses.
- [Running the suite](docs/design/running.md): how the inputs become `prova`'s command line, and
  how the suite's result becomes the step's result.

Where this README and the design documents disagree, the design documents are the specification.

## Development

The action proves itself with prova. `prova` at the repository root runs proofs that pull each
`run:` script out of `action.yaml` and execute it with stand-ins for `uname`, `curl` and `prova`:
platform detection, the checksum check (including a tampered archive), and how inputs become
flags. The [Test](.github/workflows/test.yaml) workflow runs the same suite through the action
(`uses: ./`) on Linux x86_64, Linux arm64 and macOS arm64, plus a pinned version, a suite that must
fail, and the `packages` input.

Each normative statement in the design documents carries a `<!-- claim: id -->` anchor, and each
proof names the claims it proves with `covers`. The design documents are declared as Prova's spec
source in `prova.toml`, which links the documents, the claims, and the proofs into one chain.

From the repository root, use the following commands:

- Run the proofs: `prova`
- List claims that no proof covers: `prova owed`
- List proofs that no claim backs: `prova specs backfill`

When you change the action's behavior, update the design document first, then the proof that
covers the claim, then `action.yaml`. In the Test workflow, each self-test job runs `prova attest`
and `prova specs backfill` after the suite, so a claim without a passing proof, or a proof without a
claim, fails the job.
