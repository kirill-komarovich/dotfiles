local kpp = require "kpp"

local GUARDED = "am|branch|checkout|cherry-pick|clean|commit|fetch|merge|pull|push|rebase|reset|revert|switch|update-ref|worktree"
local COMMON = "add|blame|config|describe|diff|for-each-ref|grep|init|log|ls-files|ls-remote|merge-base|remote|restore|rev-list|rev-parse|show|stash|status|symbolic-ref|tag"

kpp.program("git", {
  abbreviated = true,
  valued = { "-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env", "--super-prefix", "--attr-source" },
})
kpp.program("git branch", { valued = { "-u", "--set-upstream-to" } })
kpp.program("git checkout", { valued = { "-b", "-B", "--orphan" } })
kpp.program("git clean", { valued = { "-e", "--exclude" } })
kpp.program("git commit", { valued = { "-m", "-F", "-C", "-c", "-t", "--message", "--file", "--author", "--date", "--trailer" } })
kpp.program("git fetch|pull", { valued = { "-j", "-o", "--depth" } })
kpp.program("git merge", { valued = { "-m", "-F", "-s", "-X" } })
kpp.program("git push", { valued = { "-o", "--push-option", "--repo", "--receive-pack", "--exec" } })
kpp.program("git switch", { valued = { "-c", "-C", "--create", "--force-create", "--orphan" } })
kpp.program("git update-ref", { valued = { "-m" } })

local function set(list)
  local found = {}
  for word in list:gmatch "[^|]+" do found[word] = true end
  return found
end

local FLOWS = {
  master_only = {
    commit = true,
    checkout = "deny",
    worktree = "deny",
    squash_merges = { "master", "main" },
  },
  worktrees = {
    commit = true,
    checkout = true,
    worktree = true,
    squash_only = { "master", "main" },
  },
  features = {
    commit = true,
    checkout = true,
    worktree = true,
    ask_on = { "master", "main", "develop", "staging", "production" },
  },
}

local function with_flow(settings)
  if not settings.flow then return settings end
  local flow = FLOWS[settings.flow] or error("no flow named " .. tostring(settings.flow))
  local all = {}
  for key, value in pairs(flow) do all[key] = value end
  for key, value in pairs(settings) do all[key] = value end
  return all
end

local guarded, common = set(GUARDED), set(COMMON)

local Repo = {}
Repo.__index = Repo
local repos = {}

function Repo:git(...)
  local argv = { "git", "-C", self.dir, table.unpack(self.options) }
  return (kpp.run(table.move({ ... }, 1, select("#", ...), #argv + 1, argv)))
end

local function open(call)
  local dir, options = call.cwd, {}
  local function pick(option, value)
    if value and kpp.unknown(value) then dir = nil end
    options[#options + 1] = option .. "=" .. (value or "")
  end
  if call.env.GIT_DIR then pick("--git-dir", call.env.GIT_DIR) end
  if call.env.GIT_WORK_TREE then pick("--work-tree", call.env.GIT_WORK_TREE) end
  for _, option in ipairs(call.globals) do
    local name, value = option.name, option.value or ""
    if name == "-C" then
      if kpp.unknown(value) then
        dir = nil
      elseif value:sub(1, 1) == "/" then
        dir = value
      else
        dir = dir and dir .. "/" .. value
      end
    elseif name == "--git-dir" or name == "--work-tree" then
      pick(name, value)
    end
  end
  if not dir or not kpp.run { "test", "-d", dir } then return nil, "unknown" end

  local place = setmetatable({ dir = dir, options = options }, Repo)
  local git_dir = place:git("rev-parse", "--absolute-git-dir")
  if not git_dir then return nil, "none", place end
  if not repos[git_dir] then
    local _, settings = kpp.project(git_dir)
    place.settings = with_flow(settings)
    place.branch = place:git("symbolic-ref", "--short", "-q", "HEAD")
    place.head = place.branch and "branch" or "detached"
    place.created = {}
    place.squashing = kpp.run { "test", "-e", git_dir .. "/SQUASH_MSG" } ~= nil
    repos[git_dir] = place
  end
  return repos[git_dir]
end

local function short(ref) return (ref:gsub("^refs/heads/", "")) end

local function glob(pattern, text)
  local lua = pattern:gsub("[%^%$%(%)%%%.%+%-]", "%%%0"):gsub("%*", ".*"):gsub("%?", ".")
  return text:match("^" .. lua .. "$") ~= nil
end

function Repo:protects(branch)
  for _, name in ipairs(self.settings.squash_only or {}) do
    if branch and short(branch) == name then return true end
  end
end

function Repo:squashes_into(branch)
  for _, name in ipairs(self.settings.squash_merges or {}) do
    if branch == name then return true end
  end
  return self:protects(branch)
end

function Repo:asks_on(branch)
  for _, pattern in ipairs(self.settings.ask_on or {}) do
    if branch and glob(pattern, short(branch)) then return true end
  end
end

function Repo:asks_on_head()
  if not self.settings.ask_on then return end
  if self.head ~= "branch" then return self.head .. " HEAD" end
  return self:asks_on(self.branch) and self.branch
end

function Repo:restricts(branch)
  return self:squashes_into(branch) or self:asks_on(branch)
end

function Repo:in_agent_worktree()
  local top = self.settings.worktree == true and self:git("rev-parse", "--show-toplevel")
  return top and top:find("/.claude/worktrees/", 1, true) ~= nil
end

function Repo:on(branch) self.head, self.branch = "branch", branch end

function Repo:off(head) self.head, self.branch = head, nil end

function Repo:has(ref) return self:git("rev-parse", "--verify", "-q", ref) end

function Repo:move_head(target)
  if target == "-" then
    local previous = self:git("rev-parse", "--abbrev-ref", "@{-1}")
    if previous and previous ~= "" then self:on(previous) else self:off "unknown" end
  elseif self.created[target] or self:has("refs/heads/" .. target) then
    self:on(target)
  elseif self:has(target .. "^{commit}") then
    self:off "detached"
  elseif (self:git("for-each-ref", "refs/remotes/*/" .. target) or "") ~= "" then
    self:on(target)
  end
end

local function rest(list, from) return table.move(list, from, #list, 1, {}) end

local function is_dry_push(call) return call:has("--dry-run", "-n") end

local function is_file_op(call, repo)
  local names = call:positionals()
  if call:has("--", "--patch", "-p") or #names > 1 then return true end
  return #names == 1 and names[1] ~= "-" and not names[1]:find "[~^@]" and not kpp.unknown(names[1]) and repo
    and not repo.created[names[1]]
    and not repo:has(names[1] .. "^{commit}")
    and (repo:git("for-each-ref", "refs/remotes/*/" .. names[1]) or "") == ""
end

local function creates_branch(call) return call:has("-b", "-B", "--orphan", "--track", "-t") end

local function names_work_tree(call)
  if call.env.GIT_DIR or call.env.GIT_WORK_TREE then return true end
  for _, option in ipairs(call.globals) do
    if option.name == "--git-dir" or option.name == "--work-tree" then return true end
  end
end

local function resets_own_work(call, repo)
  return repo and repo.head == "branch" and not repo:restricts(repo.branch)
    and not names_work_tree(call) and repo:in_agent_worktree()
end

local GATES = {
  commit = function() return "commit" end,
  checkout = function(call, repo)
    return (creates_branch(call) or not is_file_op(call, repo)) and "checkout"
  end,
  switch = function() return "checkout" end,
  worktree = function(call) return call:positionals()[1] == "add" and "worktree", "add" end,
  reset = function(call, repo)
    return call:has "--hard" and not resets_own_work(call, repo) and "reset", "--hard"
  end,
  clean = function(call)
    return call:has("--force", "-f") and not call:has("--dry-run", "-n") and "clean", "-f"
  end,
  push = function(call)
    if is_dry_push(call) then return end
    local force = call:has("--force", "-f", "--force-with-lease", "--mirror")
    for _, refspec in ipairs(rest(call:positionals(), 2)) do
      force = force or refspec:sub(1, 1) == "+"
    end
    return force and "force_push", "--force"
  end,
}

local MOVES_HEAD = set "merge|cherry-pick|revert|am|reset"

local function moved_branches(verb, call, repo)
  local names = call:positionals()
  if verb == "update-ref" then return { names[1] } end
  if verb == "checkout" then return { call:value "-B" } end
  if verb == "switch" then return { call:value("-C", "--force-create") } end
  if verb == "fetch" or verb == "pull" then
    local targets = {}
    for _, refspec in ipairs(rest(names, 2)) do targets[#targets + 1] = refspec:match ":(.*)$" end
    return targets
  end
  if verb ~= "branch" then return {} end
  if call:has("-d", "-D", "--delete") then return names end
  if call:has("-m", "-M", "--move") then
    if #names == 1 then names[2] = repo.branch end
    return names
  end
  if call:has("-c", "-C", "--copy") then return { names[#names] } end
  if call:has("-f", "--force") then return { names[1] } end
  return {}
end

local OFF = {
  checkout = "branches are off in this project, commit on the current one",
  worktree = "worktrees are off in this project",
}

local function turned_off(verb, call, repo)
  local names = call:positionals()
  if verb == "checkout" and names[1] and kpp.unknown(names[1]) then return end
  local key
  if verb == "branch" then
    local other = call:has("-d", "-D", "--delete", "-m", "-M", "--move", "-u", "--set-upstream-to",
      "-l", "--list", "-r", "-a", "--contains", "--merged", "--no-merged", "--points-at")
    key = #names > 0 and not other and "checkout"
  elseif GATES[verb] then
    key = GATES[verb](call, repo)
  end
  if key and repo.settings[key] == "deny" then return OFF[key] or key .. " is off in this project" end
end

local function denied(verb, call, repo)
  local off = turned_off(verb, call, repo)
  if off then return off end
  for _, branch in pairs(moved_branches(verb, call, repo)) do
    if repo:protects(branch) then
      return short(branch) .. " moves only by git merge --squash <branch> && git commit"
    end
  end
  if repo.head ~= "branch" or not repo:squashes_into(repo.branch) then return end
  if verb ~= "merge" and not repo:protects(repo.branch) then return end
  if not repo.created[repo.branch] and not repo:has "HEAD" then return end
  if verb == "reset" then
    local names = call:positionals()
    if #names == 0 or (#names == 1 and names[1] == "HEAD") or is_file_op(call, repo) then return end
  end
  local on = "on " .. repo.branch .. ", "
  if verb == "merge" and not call:has("--squash", "--abort") then
    return on .. "merge only with git merge --squash <branch>, then git commit -m '<subject>'"
  end
  if verb == "commit" and not repo.squashing then
    return on .. "commit only a squash: git merge --squash <branch> first; commit on a branch otherwise"
  end
  if MOVES_HEAD[verb] and verb ~= "merge" and not (verb == "reset" and call:has "--merge") then
    return on .. "only git merge --squash and its commit (git reset --merge drops a squash)"
  end
end

local function asked_push(call, repo)
  if is_dry_push(call) then return end
  if call:has("--all", "--branches", "--mirror") then return "every branch" end
  local targets = rest(call:positionals(), 2)
  if #targets == 0 then targets = { "HEAD" } end
  for _, target in ipairs(targets) do
    target = target:gsub("^%+", ""):gsub("^[^:]*:", "")
    if target == "HEAD" or target == "@" then
      if repo.head == "unknown" then return "a branch known only at run time" end
      target = repo.branch
    end
    if target and kpp.unknown(target) then return "a branch known only at run time" end
    if repo:protects(target) or repo:asks_on(target) then return "to " .. short(target) end
  end
end

local function asked(verb, call, repo)
  local key, detail
  if GATES[verb] then key, detail = GATES[verb](call, repo) end
  if key and not (repo and repo.settings[key] == true) then return true, detail end
  if not repo then return end
  local branch = verb == "commit" and repo:asks_on_head()
  if branch then return true, "on " .. branch end
  if not repo.settings.squash_only and not (verb == "push" and repo.settings.ask_on) then return end
  if verb == "push" then
    local target = asked_push(call, repo)
    return target, target
  end
  if repo.head == "unknown" and (MOVES_HEAD[verb] or verb == "commit") then
    return true, "on a branch known only at run time"
  end
end

local function follow(verb, call, repo)
  if verb == "merge" and call:has "--squash" then
    repo.squashing = true
  elseif verb == "commit" or (verb == "reset" and call:has "--merge") then
    repo.squashing = false
  elseif verb == "checkout" or verb == "switch" then
    local name = call:value("-b", "-B", "-c", "-C", "--create", "--force-create", "--orphan")
    local targets = call:positionals()
    if not name and #targets == 1 and call:has("--track", "-t") then name = targets[1]:match "/(.+)$" end
    if name then
      if kpp.unknown(name) then return repo:off "unknown" end
      repo.created[name] = true
      repo:on(name)
    elseif call:has "--detach" or (verb == "switch" and call:has "-d") then
      repo:off "detached"
    elseif #targets == 1 and not call:has "--" then
      if kpp.unknown(targets[1]) then return repo:off "unknown" end
      repo:move_head(targets[1])
    end
  end
end

local function skips_hooks(verb, call)
  if call.env.HK == "0" then return "HK=0" end
  if call:has "--no-verify" then return "--no-verify" end
  if verb == "commit" and call:has "-n" then return "commit -n" end
end

kpp.on("git " .. GUARDED, function(call)
  local verb = call.words[1]
  local bypass = skips_hooks(verb, call)
  if bypass then return "deny", bypass .. " skips the git hooks, which only the user may do: run it without, and fix what a hook says" end
  if kpp.unknown(verb) then return "ask", "a subcommand known only at run time" end
  if call:has("--help", "-h") then return end
  local repo, missing = open(call)
  if missing == "unknown" and (MOVES_HEAD[verb] or verb == "push") then
    return "ask", "in a folder known only at run time"
  end
  local deny = repo and denied(verb, call, repo)
  local ask, detail = asked(verb, call, repo)
  if repo then follow(verb, call, repo) end
  if deny then return "deny", deny end
  if ask then return "ask", detail end
end)

local function alias_of(verb, call, place)
  local key = "alias." .. verb:lower()
  for _, option in ipairs(call.globals) do
    local name, value = (option.value or ""):match "^([^=]+)=(.*)$"
    if option.name == "-c" and name and name:lower() == key then return value end
  end
  return place and place:git("config", "--get", key)
end

kpp.on("git", function(call)
  local words = call:positionals()
  local verb = words[1]
  if not verb or guarded[verb] or common[verb] or kpp.unknown(verb) then return end
  local repo, _, place = open(call)
  place = repo or place
  local alias = alias_of(verb, call, place)
  if not alias then return end

  local args, seen = {}, false
  for _, arg in ipairs(call.args) do
    if seen then args[#args + 1] = arg end
    seen = seen or arg == verb
  end
  local env = {}
  for _, option in ipairs(call.globals) do
    if option.name == "--git-dir" then env.GIT_DIR = option.value end
    if option.name == "--work-tree" then env.GIT_WORK_TREE = option.value end
  end
  local script = alias:match "^!(.*)$"
  local dir = place and place.dir
  if script then dir = place and place:git("rev-parse", "--show-toplevel") or dir end
  call:expand(script or "git " .. alias, { args = args, cwd = dir, env = env })
end)
