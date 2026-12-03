-- The "Install Prova" step: it picks the archive for the runner, checks the published checksum,
-- and puts prova on PATH. Hermetic: `uname` and `curl` are stand-ins, and the "release" is a
-- tarball built here, so a tampered or missing checksum can be proven to fail the step.
local action = dofile(prova.root .. "/proofs/action.lua")
local INSTALL = action.script("Install Prova")
local VERSION = "v9.9.9"
local D = "docs/design/installing.md#"

--- A sandbox: stand-in uname and curl, and a fake release for `platform-arch`.
--- `tamper` corrupts the archive after its checksum is written; `no_sum` omits the checksum.
local function sandbox(t, os_name, arch, opts)
  opts = opts or {}
  local root = t:tempdir()
  local bin, release, runner = root .. "/bin", root .. "/release", root .. "/runner"
  fs.mkdir(release)
  fs.mkdir(runner)

  action.shim(bin, "uname", [[
case "$1" in -s) echo "$FAKE_OS" ;; -m) echo "$FAKE_ARCH" ;; *) /usr/bin/uname "$@" ;; esac]])
  -- curl -LO <url>: log the URL, then copy the file by name out of the fake release, or fail
  -- the way curl --fail does on a 404.
  action.shim(bin, "curl", [[
url="${@: -1}"; echo "$url" >> "$CURL_LOG"; f="$RELEASE_DIR/$(basename "$url")"
[ -f "$f" ] && cp "$f" . || { echo "curl: (22) 404 $url" >&2; exit 22; }]])

  if opts.platform then
    local prefix = "prova-" .. VERSION .. "-" .. opts.platform
    local build = root .. "/build/" .. prefix
    fs.mkdir(build)
    fs.write(build .. "/prova", "#!/usr/bin/env bash\necho 'prova 9.9.9'\n")
    shell.run({ "chmod", "+x", build .. "/prova" }, { check = true })
    local archive = prefix .. ".tar.gz"
    shell.run({ "tar", "-czf", release .. "/" .. archive, "-C", root .. "/build", prefix }, { check = true })
    if not opts.no_sum then
      shell.run("(sha256sum " .. archive .. " 2>/dev/null || shasum -a 256 " .. archive .. ") > "
        .. archive .. ".sha256", { cwd = release, check = true })
    end
    if opts.tamper then
      shell.run("printf x >> " .. archive, { cwd = release, check = true })
    end
  end

  local r = action.run(INSTALL, bin, {
    FAKE_OS = os_name, FAKE_ARCH = arch, VERSION = VERSION,
    RUNNER_TEMP = runner, GITHUB_PATH = root .. "/github_path",
    RELEASE_DIR = release, CURL_LOG = root .. "/curl.log",
  })
  local log = fs.exists(root .. "/curl.log") and fs.read(root .. "/curl.log") or ""
  return r, runner, root, log
end

for _, c in ipairs({
  { os = "Linux", arch = "x86_64", platform = "linux-x86_64" },
  { os = "Linux", arch = "amd64", platform = "linux-x86_64" },
  { os = "Linux", arch = "aarch64", platform = "linux-arm64" },
  { os = "Linux", arch = "arm64", platform = "linux-arm64" },
  { os = "Darwin", arch = "arm64", platform = "macos-arm64" },
}) do
  prova.test("installs the " .. c.platform .. " archive on " .. c.os .. "/" .. c.arch, {
    covers = { D .. "archive-per-runner", D .. "release-url", D .. "prova-on-path" },
  }, function(t)
    local r, runner, root, log = sandbox(t, c.os, c.arch, { platform = c.platform })
    t:expect(r.code, r.stdout .. r.stderr):equals(0)
    t:expect(log):contains("/releases/download/" .. VERSION .. "/prova-" .. VERSION .. "-" .. c.platform .. ".tar.gz")
    t:expect(log, "the checksum is fetched beside the archive"):contains(".tar.gz.sha256")
    t:expect(shell.run({ runner .. "/prova" }).stdout):contains("prova 9.9.9")
    t:expect(fs.read(root .. "/github_path"), "prova's directory is added to PATH"):contains(runner)
  end)
end

prova.test("a tampered archive fails the step and installs nothing", { covers = D .. "checksum-before-extract" }, function(t)
  local r, runner = sandbox(t, "Linux", "x86_64", { platform = "linux-x86_64", tamper = true })
  t:expect(r.code, "the step must fail on a checksum mismatch"):never():equals(0)
  t:expect(r.stdout .. r.stderr):contains("FAILED")
  t:expect(fs.exists(runner .. "/prova"), "nothing from the archive may land"):equals(false)
end)

prova.test("a missing checksum file fails the step", { covers = D .. "checksum-required" }, function(t)
  local r, runner = sandbox(t, "Linux", "x86_64", { platform = "linux-x86_64", no_sum = true })
  t:expect(r.code):never():equals(0)
  t:expect(fs.exists(runner .. "/prova")):equals(false)
end)

prova.test("Intel macOS is refused: no archive is published for it", { covers = D .. "intel-mac-refused" }, function(t)
  local r, _, _, log = sandbox(t, "Darwin", "x86_64")
  t:expect(r.code):equals(1)
  t:expect(r.stdout):contains("no macos-x86_64 archive")
  t:expect(log, "nothing is downloaded"):equals("")
end)

prova.test("an unsupported OS is refused", { covers = D .. "unsupported-os-refused" }, function(t)
  local r, _, _, log = sandbox(t, "MINGW64_NT-10.0", "x86_64")
  t:expect(r.code):equals(1)
  t:expect(r.stdout):contains("Linux and macOS runners only")
  t:expect(log, "nothing is downloaded"):equals("")
end)

prova.test("an unsupported architecture is refused", { covers = D .. "unsupported-arch-refused" }, function(t)
  local r, _, _, log = sandbox(t, "Linux", "riscv64")
  t:expect(r.code):equals(1)
  t:expect(r.stdout):contains("unsupported runner architecture riscv64")
  t:expect(log, "nothing is downloaded"):equals("")
end)

-- The real release, through real curl and uname: the one proof that needs the network.
prova.test("installs a real release from GitHub", {
  requires = { "internet" },
  covers = D .. "release-layout",
}, function(t)
  local root = t:tempdir()
  fs.mkdir(root .. "/runner")
  local r = action.run(INSTALL, root .. "/nobin", {
    VERSION = "v0.30.14", RUNNER_TEMP = root .. "/runner", GITHUB_PATH = root .. "/github_path",
  })
  t:expect(r.code, r.stdout .. r.stderr):equals(0)
  t:expect(r.stdout .. r.stderr, "the checksum is checked"):contains(": OK")
  t:expect(shell.run({ root .. "/runner/prova", "--version" }).stdout):contains("0.30.14")
end)
