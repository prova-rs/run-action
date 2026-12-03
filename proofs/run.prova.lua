-- The "Run Prova" step: how the inputs become prova's command line. A stand-in `prova` in
-- RUNNER_TEMP records the arguments it was given, one per line.
local action = dofile(prova.root .. "/proofs/action.lua")
local RUN = action.script("Run Prova")
local D = "docs/design/running.md#"

local DEFAULTS = {
  PATHS = "", MANIFEST = "", PROFILE = "", JOBS = "", FORMAT = "console",
  EXTRA_ARGS = "", PACKAGES = "", LEGACY_PLUGINS = "",
}

--- Run the step with these inputs and a stand-in `prova` that exits with `exit_code`.
local function step(t, inputs, exit_code)
  local runner = t:tempdir()
  action.shim(runner, "prova", 'printf "%s\\n" "$@" > "$ARGS_OUT"; exit ' .. (exit_code or 0))
  local env = { RUNNER_TEMP = runner, ARGS_OUT = runner .. "/args" }
  for k, v in pairs(DEFAULTS) do env[k] = v end
  for k, v in pairs(inputs or {}) do env[k] = v end
  return action.run(RUN, runner .. "/none", env), runner
end

--- Run the step with these inputs; return prova's argv as a list.
local function argv(t, inputs)
  local r, runner = step(t, inputs)
  t:expect(r.code, r.stdout .. r.stderr):equals(0)
  local out = {}
  for line in fs.read(runner .. "/args"):gmatch("[^\n]+") do out[#out + 1] = line end
  return out
end

prova.test("defaults run the manifest's suite with console output", {
  covers = { D .. "default-command", D .. "format-input" },
}, function(t)
  t:expect(argv(t)):equals({ "--format", "console" })
end)

prova.test("manifest and profile are passed for a manifest-driven run", {
  covers = { D .. "manifest-and-profile", D .. "jobs-in-both-modes" },
}, function(t)
  t:expect(argv(t, { MANIFEST = ".prova/prova.toml", PROFILE = "ci", JOBS = "4" }))
    :equals({ "--format", "console", "--manifest", ".prova/prova.toml", "--profile", "ci", "--jobs", "4" })
end)

prova.test("explicit paths bypass the manifest and profile", { covers = D .. "paths-bypass-manifest" }, function(t)
  t:expect(argv(t, { PATHS = "proofs/a proofs/b", MANIFEST = "m.toml", PROFILE = "ci" }))
    :equals({ "--format", "console", "proofs/a", "proofs/b" })
end)

prova.test("packages become --package flags, whitespace normalized, blank lines skipped", {
  covers = D .. "packages-become-flags",
}, function(t)
  t:expect(argv(t, { PACKAGES = "redis = acme/prova-redis@v1\n\n  kind=prova-rs/prova-kind@v1  \n" }))
    :equals({ "--format", "console", "--package", "redis=acme/prova-redis@v1",
              "--package", "kind=prova-rs/prova-kind@v1" })
end)

prova.test("the deprecated plugins input still reaches prova as --package", {
  covers = D .. "plugins-still-honored",
}, function(t)
  t:expect(argv(t, { PACKAGES = "a = x/a@v1", LEGACY_PLUGINS = "b = x/b@v1" }))
    :equals({ "--format", "console", "--package", "a=x/a@v1", "--package", "b=x/b@v1" })
end)

prova.test("extra args are word-split", { covers = { D .. "args-word-split", D .. "format-input" } }, function(t)
  t:expect(argv(t, { EXTRA_ARGS = "--tags static -U", FORMAT = "json" }))
    :equals({ "--format", "json", "--tags", "static", "-U" })
end)

prova.test("every input set: the flags come in a fixed order, args before paths", {
  covers = { D .. "argument-order", D .. "jobs-in-both-modes" },
}, function(t)
  t:expect(argv(t, {
    PATHS = "proofs/a proofs/b", JOBS = "2", PACKAGES = "a = x/a@v1",
    LEGACY_PLUGINS = "b = x/b@v1", EXTRA_ARGS = "--tags static", FORMAT = "json",
  })):equals({ "--format", "json", "--jobs", "2", "--package", "a=x/a@v1", "--package", "b=x/b@v1",
               "--tags", "static", "proofs/a", "proofs/b" })
  t:expect(argv(t, { MANIFEST = "m.toml", PROFILE = "ci", JOBS = "2", PACKAGES = "a = x/a@v1", EXTRA_ARGS = "-U" }))
    :equals({ "--format", "console", "--manifest", "m.toml", "--profile", "ci", "--jobs", "2",
              "--package", "a=x/a@v1", "-U" })
end)

prova.test("a failing suite fails the step with prova's exit code", {
  covers = D .. "exit-code-is-the-result",
}, function(t)
  local r = step(t, {}, 3)
  t:expect(r.code, "the step's exit code is prova's"):equals(3)
end)
