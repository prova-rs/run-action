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
