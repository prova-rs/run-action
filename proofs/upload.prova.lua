-- The upload: the "Resolve the upload" script is run with stand-in inputs, and the two upload steps'
-- conditions and settings are read from action.yaml as data (GitHub evaluates them, not bash).
local action = dofile(prova.root .. "/proofs/action.lua")
local RESOLVE = action.script("Resolve the upload")
local D = "docs/design/uploading.md#"

local function find(name)
  for _, s in ipairs(action.action.runs.steps) do
    if s.name == name then return s end
  end
  error("no step named " .. name)
end

local calls = 0

--- Run the resolve script with these inputs; return its GITHUB_OUTPUT as a table.
local function resolved(t, inputs)
  -- A fresh output file per call: GITHUB_OUTPUT is appended to, and a test may resolve twice.
  calls = calls + 1
  local dir = t:tempdir() .. "/" .. calls
  fs.mkdir(dir)
  local env = {
    NAME = "", UPLOAD_PATH = "", WORKDIR = ".", JOB = "test", OS = "Linux", ARCH = "X64",
    GITHUB_OUTPUT = dir .. "/out",
  }
  for k, v in pairs(inputs or {}) do env[k] = v end
  local r = action.run(RESOLVE, dir .. "/none", env)
  t:expect(r.code, r.stdout .. r.stderr):equals(0)
  local text = fs.read(dir .. "/out")
  local out = { name = text:match("name=([^\n]*)") }
  out.path = text:match("path<<PROVA_UPLOAD_PATHS\n(.-)\nPROVA_UPLOAD_PATHS")
  return out
end

prova.test("both upload steps run only when upload is true, and after a red run too", {
  covers = { D .. "upload-off-by-default", D .. "upload-runs-on-red" },
}, function(t)
  t:expect(action.action.inputs.upload.default, "off unless asked"):equals("false")
  for _, name in ipairs({ "Resolve the upload", "Upload the results" }) do
    local cond = find(name)["if"]
    t:expect(cond, name .. " is conditioned on the input"):contains("inputs.upload == 'true'")
    t:expect(cond, name .. " runs after a failed step"):contains("always()")
  end
end)

prova.test("the default name is unique per job and runner type", { covers = D .. "default-artifact-name" }, function(t)
  t:expect(resolved(t, { JOB = "prova", OS = "Linux", ARCH = "ARM64" }).name):equals("prova-results-prova-Linux-ARM64")
end)

prova.test("the default paths are the JUnit files and the run record under the working directory", {
  covers = D .. "default-upload-paths",
}, function(t)
  t:expect(resolved(t).path):equals("./.prova/var/*.xml\n./.prova/var/last-run.json")
  t:expect(resolved(t, { WORKDIR = "test/failing/" }).path)
    :equals("test/failing/.prova/var/*.xml\ntest/failing/.prova/var/last-run.json")
end)

prova.test("a set name and paths are used as given", { covers = D .. "upload-inputs-override" }, function(t)
  local out = resolved(t, { NAME = "mine", UPLOAD_PATH = "a/*.xml\nb/report.json" })
  t:expect(out.name):equals("mine")
  t:expect(out.path):equals("a/*.xml\nb/report.json")
end)

prova.test("the upload includes hidden files, warns when empty, and is pinned by SHA", {
  covers = D .. "hidden-files-included",
}, function(t)
  local step = find("Upload the results")
  t:expect(step.uses, "pinned to a 40-hex commit"):matches("^actions/upload%-artifact@%x+$")
  t:expect(#step.uses:match("@(%x+)$")):equals(40)
  t:expect(step.with["include-hidden-files"]):equals(true)
  t:expect(step.with["if-no-files-found"]):equals("warn")
end)

prova.test("retention-days reaches the upload, and empty keeps the repository's default", {
  covers = D .. "retention-days",
}, function(t)
  t:expect(action.action.inputs["retention-days"].default, "empty by default"):equals("")
  t:expect(find("Upload the results").with["retention-days"]):equals("${{ inputs.retention-days || 0 }}")
end)

local SUMMARIZE = action.script("Summarize the evidence")

--- Run the summary step over a run record (nil: none written); return what it appended.
local function summarized(t, rec, env_in)
  calls = calls + 1
  local dir = t:tempdir() .. "/s" .. calls
  fs.mkdir(dir .. "/.prova/var")
  if rec then fs.write(dir .. "/.prova/var/last-run.json", json.encode(rec)) end
  local env = { WORKDIR = dir, UPLOAD = "false", UPLOAD_NAME = "", RETENTION = "", GITHUB_STEP_SUMMARY = dir .. "/summary.md" }
  for k, v in pairs(env_in or {}) do env[k] = v end
  local r = action.run(SUMMARIZE, dir .. "/none", env)
  t:expect(r.code, r.stdout .. r.stderr):equals(0)
  return fs.read(dir .. "/summary.md")
end

local function rec(verdict, failures, extra)
  local r = { verdict = verdict, run_id = "run-1", tree = "git:abc", commit = string.rep("c", 40),
    summary = { failed = 0, flaky = 0 }, failures = failures or {} }
  local n = 0
  for _ in pairs(r.failures) do n = n + 1 end
  r.summary.failed = n
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end

prova.test("the summary names the verdict, commit, tree and run, and infra-only reads rerun", {
  covers = D .. "evidence-summary",
}, function(t)
  local green = summarized(t, rec("green"))
  t:expect(green):contains("#### prova evidence")
  t:expect(green):contains("| green | `" .. string.rep("c", 40) .. "` | `git:abc` | `run-1` |")

  local infra = summarized(t, rec("red", { ["a › b"] = { message = "x", cause = "infra" } }))
  t:expect(infra, "every failure infra"):contains("| infra: rerun |")

  local mixed = summarized(t, rec("red", { ["a › b"] = { message = "x", cause = "infra" }, ["a › c"] = { message = "y" } }))
  t:expect(mixed, "one real red keeps it red"):contains("| red |")
  t:expect(mixed):never():contains("infra: rerun")

  local flaky = rec("red", { ["a › b"] = { message = "x", cause = "infra" } })
  flaky.summary.flaky = 1
  t:expect(summarized(t, flaky), "a flake is never rerun advice"):contains("| red |")

  local old = rec("green")
  old.commit = nil
  t:expect(summarized(t, old), "an older prova's record"):contains("`not recorded`")
end)

prova.test("the summary names the artifact when uploading, and says when no record was left", {
  covers = D .. "evidence-summary",
}, function(t)
  t:expect(find("Summarize the evidence")["if"], "after a red run too"):equals("${{ always() }}")
  local up = summarized(t, rec("green"), { UPLOAD = "true", UPLOAD_NAME = "prova-results-test-Linux-X64", RETENTION = "90" })
  t:expect(up):contains("Results: artifact `prova-results-test-Linux-X64`, kept for 90 days.")
  local default = summarized(t, rec("green"), { UPLOAD = "true", UPLOAD_NAME = "n" })
  t:expect(default):contains("kept for the repository's default retention.")
  t:expect(summarized(t, rec("green")), "no upload, no artifact line"):never():contains("Results: artifact")
  t:expect(summarized(t, nil)):contains("No run record")
end)
