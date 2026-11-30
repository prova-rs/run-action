-- The "Run Prova" step: how the inputs become prova's command line. A stand-in `prova` in
-- RUNNER_TEMP records the arguments it was given, one per line.
local action = dofile(prova.root .. "/proofs/action.lua")
local RUN = action.script("Run Prova")

local DEFAULTS = {
  PATHS = "", MANIFEST = "", PROFILE = "", JOBS = "", FORMAT = "console",
  EXTRA_ARGS = "", PACKAGES = "", LEGACY_PLUGINS = "",
}

--- Run the step with these inputs; return prova's argv as a list.
local function argv(t, inputs)
  local runner = t:tempdir()
  action.shim(runner, "prova", 'printf "%s\\n" "$@" > "$ARGS_OUT"')
  local env = { RUNNER_TEMP = runner, ARGS_OUT = runner .. "/args" }
  for k, v in pairs(DEFAULTS) do env[k] = v end
  for k, v in pairs(inputs or {}) do env[k] = v end
  local r = action.run(RUN, runner .. "/none", env)
  t:expect(r.code, r.stdout .. r.stderr):equals(0)
  local out = {}
  for line in fs.read(runner .. "/args"):gmatch("[^\n]+") do out[#out + 1] = line end
  return out
end

prova.test("defaults run the manifest's suite with console output", function(t)
  t:expect(argv(t)):equals({ "--format", "console" })
end)

prova.test("manifest and profile are passed for a manifest-driven run", function(t)
  t:expect(argv(t, { MANIFEST = ".prova/prova.toml", PROFILE = "ci", JOBS = "4" }))
    :equals({ "--format", "console", "--manifest", ".prova/prova.toml", "--profile", "ci", "--jobs", "4" })
end)

prova.test("explicit paths bypass the manifest and profile", function(t)
  t:expect(argv(t, { PATHS = "proofs/a proofs/b", MANIFEST = "m.toml", PROFILE = "ci" }))
    :equals({ "--format", "console", "proofs/a", "proofs/b" })
end)

prova.test("packages become --package flags, whitespace normalized, blank lines skipped", function(t)
  t:expect(argv(t, { PACKAGES = "redis = acme/prova-redis@v1\n\n  kind=prova-rs/prova-kind@v1  \n" }))
    :equals({ "--format", "console", "--package", "redis=acme/prova-redis@v1",
              "--package", "kind=prova-rs/prova-kind@v1" })
end)

prova.test("the deprecated plugins input still reaches prova as --package", function(t)
  t:expect(argv(t, { PACKAGES = "a = x/a@v1", LEGACY_PLUGINS = "b = x/b@v1" }))
    :equals({ "--format", "console", "--package", "a=x/a@v1", "--package", "b=x/b@v1" })
end)

prova.test("extra args are word-split before the paths", function(t)
  t:expect(argv(t, { EXTRA_ARGS = "--tags static -U", FORMAT = "json" }))
    :equals({ "--format", "json", "--tags", "static", "-U" })
end)
