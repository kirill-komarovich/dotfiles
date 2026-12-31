local kpp = require "kpp"

kpp.program("ardia", { valued = { "--data-dir", "--port", "--ws", "--timeout" } })

local WRAPPER = os.getenv "HOME" .. "/.agent-shared/bin/ardia"

kpp.on("ardia", function(call)
  if call:positional(1) ~= "allow" then
    call:replace(WRAPPER)
    return
  end
  local target = call:positional(2)
  if not target or kpp.unknown(target) then return "deny", "name the space, the tab-… id or browser" end
  call:replace("env", "ARDIA_ALLOW_APPROVED=1", WRAPPER)
  if target == "browser" then return "ask", "the whole browser, every space, until this session ends" end
  if target:find "^tab%-" then return "ask", "your tab " .. target .. ", until this session ends" end
  return "ask", "the " .. target .. " space with its logins, until this session ends"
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
