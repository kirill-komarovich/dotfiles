local kpp = require "kpp"
local private = package.searchpath("private", package.path) and require "private" or {}

kpp.projects(private.projects or {})

require "git"
require "ardia"(private.ardia or {})
