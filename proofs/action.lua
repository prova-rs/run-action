-- Helpers shared by the proofs: read action.yaml, find a step's script, and run it in a
-- sandbox whose PATH starts with a directory of stand-in commands.
local M = {}

M.action = yaml.decode(fs.read(prova.root .. "/action.yaml"))

--- The `run:` script of the step with this name.
function M.script(name)
  for _, s in ipairs(M.action.runs.steps) do
    if s.name == name then
      assert(s.run, "step " .. name .. " has no run script")
      return s.run
    end
  end
  error("no step named " .. name .. " in action.yaml")
end

--- Write an executable stand-in command into `bin`.
function M.shim(bin, name, body)
  fs.mkdir(bin)
  local path = bin .. "/" .. name
  fs.write(path, "#!/usr/bin/env bash\n" .. body .. "\n")
  shell.run({ "chmod", "+x", path }, { check = true })
  return path
end

--- Run `script` under bash with `bin` first on PATH and `env` added.
function M.run(script, bin, env)
  local e = { PATH = bin .. ":" .. os.getenv("PATH") }
  for k, v in pairs(env or {}) do
    e[k] = v
  end
  return shell.run({ "bash", "-c", script }, { env = e, timeout = "120s" })
end

return M
