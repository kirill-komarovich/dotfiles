local kpp = require "kpp"

if package.searchpath("private", package.path) then
  kpp.projects(require("private").projects)
end

require "git"
