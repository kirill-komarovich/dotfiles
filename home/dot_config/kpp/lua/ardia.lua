local kpp = require "kpp"

local function set(list)
  local found = {}
  for word in list:gmatch "%S+" do found[word] = true end
  return found
end

kpp.program("ardia", { valued = { "--data-dir", "--port", "--ws", "--timeout" } })
kpp.program("ardia browse", {
  valued = {
    "--session", "--namespace", "--data-dir", "--port", "--cdp", "--ws", "--max-output",
    "--idle-timeout", "--screenshot-dir", "--screenshot-format", "--screenshot-quality",
    "--init-script", "--profile", "--label", "--enable", "--timeout", "-s", "--selector", "--links",
    "--limit", "--max-chars", "--filter", "--block", "--fields", "--where", "--match", "--out", "--tags",
  },
})

local OPENING = set "open goto navigate visit"
local READING = set "a11y vitals"
local OWN_TAB = set [[
  text perf react flow read-urls links click dblclick type fill press key keydown keyup keyboard hover
  focus check uncheck select drag edit-cell upload download scroll scrollintoview wait screenshot shot
  pdf snapshot snap eval evaluate js close quit exit back forward reload refresh pushstate get is form
  query find mouse set network storage cookies state frame dialog console errors issues styles
  logpoint highlight trace profiler record session
]]
local DOCS = set "methods commands guide"
local HARMLESS = {
  skills = set "get list",
  config = set "get list path check",
}

local function wants_help(call) return call:has("-h", "--help", "--version", "--skill") end

local function browse(call)
  local verb = call:positional(2)
  if not verb or OPENING[verb] or OWN_TAB[verb] or verb == "script" or verb == "read" then return end
  if verb == "here" then return "deny", "browse here takes the user's tab; open one with ardia browse open <url>" end
  if verb == "tab" then
    local target = call:positional(3)
    if target == "new" or target == "close" then return end
    return "deny", "tab " .. (target or "list") .. " reaches the user's tabs; use the tab your session opened"
  end
  if READING[verb] and not call:positional(3) then return end
  if verb == "diff" and call:positional(3) ~= "url" then return end
  return "ask", "browse " .. verb .. " may reach beyond the agents' profile"
end

kpp.on("ardia", function(call)
  if wants_help(call) then return end
  local area = call:positional(1)
  if not area or DOCS[area] or area == "repl" then return end
  if HARMLESS[area] and HARMLESS[area][call:positional(2)] then return end
  if area == "browse" then return browse(call) end
  return "ask", area .. " reaches every Ardia profile, not just the agents'"
end)

local DATA = {
  "com%.ardia%.browser", "ardiacontrol", "ardia%-core", "ardia%-libc", "programsv3", "application support/ardia",
}
local POSIX = "[(word) (string) (raw_string) (concatenation) (heredoc_body)] @word"

kpp.query({
  bash = POSIX,
  zsh = POSIX,
  fish = "[(word) (double_quote_string) (single_quote_string) (concatenation)] @word",
}, function(m)
  local text = m.word:value():lower()
  for _, pattern in ipairs(DATA) do
    if text:find(pattern) then
      return "deny", "Ardia's data folder, control socket and core binary are off limits; use ardia browse"
    end
  end
end)

return function(settings)
  local profile = settings.profile
  local name = settings.name and settings.name:lower()
  local missing = "no agents' profile is set: ardia = { profile = \"<id>\" } in private.lua"

  local function open_in_profile(call)
    if wants_help(call) then return end
    if not profile then return "deny", missing end
    local given = call:value "--profile"
    if given and (given == profile or given:lower() == name) then return end
    if given then
      local where = kpp.unknown(given) and "a profile known only at run time" or "the " .. given .. " profile"
      return "ask", "opens a tab in " .. where .. ", with its logins; leave --profile out for the agents' one"
    end
    call:insert("--profile", profile)
  end
  kpp.on("ardia browse open|goto|navigate|visit", open_in_profile)
  kpp.on("ardia browse tab new", open_in_profile)

  local function run_in_profile(mode)
    return function(call)
      if wants_help(call) then return end
      if not profile then return "deny", missing end
      if #call.globals > 0 then return "ask", "flags before " .. mode .. " skip the agents' profile" end
      local script = os.getenv "HOME" .. "/.agent-shared/ardia-repl.sh"
      call:replace("env", "ARDIA_AGENT_PROFILE_ID=" .. profile, "bash", script, mode)
    end
  end
  kpp.on("ardia repl", run_in_profile "repl")
  kpp.on("ardia browse script", run_in_profile "script")

  local read_in_profile = run_in_profile "read"
  kpp.on("ardia browse read", function(call)
    local own_tab = not call:positional(1) and not call:has "--stdin"
    if own_tab or call:has("--http", "--auto") then return end
    return read_in_profile(call)
  end)
end
