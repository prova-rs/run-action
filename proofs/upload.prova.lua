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
    UPLOAD = "true", PROVA = dir .. "/no-prova",
    NAME = "", UPLOAD_PATH = "", WORKDIR = ".", JOB = "test", OS = "Linux", ARCH = "X64",
    GITHUB_OUTPUT = dir .. "/out",
  }
  for k, v in pairs(inputs or {}) do env[k] = v end
  local r = action.run(RESOLVE, dir .. "/none", env)
  t:expect(r.code, r.stdout .. r.stderr):equals(0)
  local text = fs.read(dir .. "/out")
  local out = { name = text:match("\nname=([^\n]*)"), enabled = text:match("enabled=([^\n]*)"), said = r.stdout }
  out.path = text:match("path<<PROVA_UPLOAD_PATHS\n(.-)\nPROVA_UPLOAD_PATHS")
  return out
end

prova.test("upload is auto by default; the upload runs only when resolved on, and after a red run too", {
  covers = { D .. "upload-auto-by-default", D .. "upload-runs-on-red" },
}, function(t)
  t:expect(action.action.inputs.upload.default):equals("auto")
  t:expect(find("Resolve the upload")["if"]):equals("${{ always() && inputs.upload != 'false' }}")
  t:expect(find("Upload the results")["if"]):equals("${{ always() && steps.upload.outputs.enabled == 'true' }}")
  t:expect(find("Summarize the evidence").env.UPLOAD, "the summary says what was resolved"):equals("${{ steps.upload.outputs.enabled }}")
end)

--- A stand-in prova that prints this version line.
local function prova_saying(t, line)
  calls = calls + 1
  local bin = t:tempdir() .. "/bin" .. calls
  return action.shim(bin, "prova", "echo '" .. line .. "'")
end

prova.test("auto uploads from prova 0.30.25 or newer, the first that masks its artifacts", {
  covers = D .. "upload-auto-by-default",
}, function(t)
  for _, v in ipairs({ "0.30.25", "0.30.26", "0.31.0", "1.0.0", "0.30.25+dev.43d8a343b", "0.30.100" }) do
    local out = resolved(t, { UPLOAD = "auto", PROVA = prova_saying(t, "prova " .. v) })
    t:expect(out.enabled, v):equals("true")
    t:expect(out.name, v):equals("prova-results-test-Linux-X64")
  end
  for _, v in ipairs({ "0.30.24", "0.30.24+dev.1", "0.29.99", "0.9.30" }) do
    local out = resolved(t, { UPLOAD = "auto", PROVA = prova_saying(t, "prova " .. v) })
    t:expect(out.enabled, v):equals("false")
    t:expect(out.name, v .. ": nothing resolved"):equals(nil)
    t:expect(out.said, v):contains("doesn't mask secret values")
  end
  local none = resolved(t, { UPLOAD = "auto" })
  t:expect(none.enabled, "no prova installed"):equals("false")
  t:expect(none.said):contains("no installed prova")
  local odd = resolved(t, { UPLOAD = "auto", PROVA = prova_saying(t, "prova nightly") })
  t:expect(odd.enabled, "an unreadable version"):equals("false")
end)

prova.test("true uploads from any prova, and a value other than auto, true or false is refused", {
  covers = D .. "upload-true-and-false",
}, function(t)
  local old = resolved(t, { UPLOAD = "true", PROVA = prova_saying(t, "prova 0.30.13") })
  t:expect(old.enabled):equals("true")
  t:expect(old.name):equals("prova-results-test-Linux-X64")
  local dir = t:tempdir() .. "/bad"
  fs.mkdir(dir)
  local r = action.run(RESOLVE, dir .. "/none", { UPLOAD = "yes", PROVA = "/none", GITHUB_OUTPUT = dir .. "/out" })
  t:expect(r.code):equals(1)
  t:expect(r.stdout):contains('upload must be "auto", "true" or "false", not "yes"')
end)

prova.test("the default name is unique per job, runner type and matrix leg", { covers = D .. "default-artifact-name" }, function(t)
  t:expect(resolved(t, { JOB = "prova", OS = "Linux", ARCH = "ARM64" }).name):equals("prova-results-prova-Linux-ARM64")
  t:expect(resolved(t, { JOB = "prova", OS = "Linux", ARCH = "X64", LEG = "0", LEGS = "1" }).name, "a job with no matrix")
    :equals("prova-results-prova-Linux-X64")
  local a = resolved(t, { JOB = "prova", OS = "Linux", ARCH = "X64", LEG = "0", LEGS = "2" }).name
  local b = resolved(t, { JOB = "prova", OS = "Linux", ARCH = "X64", LEG = "1", LEGS = "2" }).name
  t:expect(a):equals("prova-results-prova-Linux-X64-0")
  t:expect(b, "two legs on one runner type"):equals("prova-results-prova-Linux-X64-1")
  t:expect(resolved(t, { NAME = "mine", LEG = "1", LEGS = "2" }).name, "a set name is used as given"):equals("mine")
end)

prova.test("the default path is the run record under the working directory", {
  covers = D .. "default-upload-paths",
}, function(t)
  t:expect(resolved(t).path):equals("./.prova/var/last-run.json")
  t:expect(resolved(t, { WORKDIR = "test/failing/" }).path):equals("test/failing/.prova/var/last-run.json")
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

prova.test("with no jq on the runner, the summary says so rather than printing a broken table", {
  covers = D .. "evidence-summary",
}, function(t)
  -- A PATH of only the commands the script needs besides jq.
  calls = calls + 1
  local bin = t:tempdir() .. "/nojq" .. calls
  fs.mkdir(bin)
  for _, c in ipairs({ "bash", "cat", "dirname" }) do
    local where = shell.run({ "bash", "-c", "command -v " .. c }).stdout:gsub("%s+$", "")
    if where ~= "" then shell.run({ "ln", "-s", where, bin .. "/" .. c }, { check = true }) end
  end
  local dir = t:tempdir() .. "/nojq-run" .. calls
  fs.mkdir(dir .. "/.prova/var")
  fs.write(dir .. "/.prova/var/last-run.json", json.encode(rec("green")))
  local r = shell.run({ bin .. "/bash", "-c", SUMMARIZE }, { env = {
    PATH = bin, WORKDIR = dir, UPLOAD = "false", UPLOAD_NAME = "", RETENTION = "",
    GITHUB_STEP_SUMMARY = dir .. "/summary.md" } })
  t:expect(r.code, r.stdout .. r.stderr):equals(0)
  local text = fs.read(dir .. "/summary.md")
  t:expect(text):contains("No jq on this runner")
  t:expect(text):never():contains("| verdict |")
end)
