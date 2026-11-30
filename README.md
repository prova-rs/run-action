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

`plugins` and `cache-plugins` still work as deprecated spellings of the last two.

The action also puts `prova` on `PATH`, so later steps in the same job can call it directly.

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
      - uses: actions/checkout@v4
      - uses: prova-rs/run-action@v1
        with:
          profile: ci
```

## Development

The action proves itself with prova. `prova` at the repository root runs proofs that pull each
`run:` script out of `action.yaml` and execute it with stand-ins for `uname`, `curl` and `prova`:
platform detection, the checksum check (including a tampered archive), and how inputs become
flags. The [Test](.github/workflows/test.yaml) workflow runs the same suite through the action
(`uses: ./`) on Linux x86_64, Linux arm64 and macOS arm64, plus a pinned version, a suite that must
fail, and the `packages` input.
