-- Checks that every method registered for Lua in the C++ sources has a type stub in data/cpplinter.lua, so that
-- the stubs editors and the Lua language server rely on do not fall behind the API.
--
-- usage: lua check-lua-stubs.lua data/cpplinter.lua src/luascript.cpp [more sources...]
local stubsPath = arg[1]
if not stubsPath or not arg[2] then
	print("usage: check-lua-stubs.lua <stubs.lua> <source.cpp>...")
	os.exit(2)
end

local function readFile(path)
	local file = assert(io.open(path, "r"))
	local content = file:read("*a")
	file:close()
	return content
end

-- methods that have a stub: "---@field name" below "---@class Class", "function Class.name(" / "function
-- Class:name(", or "---@alias Class.name"
local stubs = {}
local class
for line in readFile(stubsPath):gmatch("[^\n]+") do
	local name = line:match("^%-%-%-@class%s+([%w_]+)")
	if name then
		class = name
	else
		local field = line:match("^%-%-%-@field%s+([%w_]+)")
		if field and class then
			stubs[class .. "." .. field] = true
		end

		local owner, method = line:match("^function%s+([%w_]+)[.:]([%w_]+)%s*%(")
		if not owner then
			owner, method = line:match("^%-%-%-@alias%s+([%w_]+)%.([%w_]+)")
		end
		if owner then
			stubs[owner .. "." .. method] = true
		end
	end
end

-- registerMethod(L, "Class", "name", ...) in the sources; metamethods are not part of the scripting API
local missing = {}
local total = 0
for i = 2, #arg do
	local lineNumber = 0
	for line in (readFile(arg[i]) .. "\n"):gmatch("([^\n]*)\n") do
		lineNumber = lineNumber + 1
		local owner, method = line:match('registerMethod%(%s*L%s*,%s*"([%w_]+)"%s*,%s*"([%w_]+)"')
		if owner and method:sub(1, 2) ~= "__" then
			total = total + 1
			if not stubs[owner .. "." .. method] then
				missing[#missing + 1] = string.format("%s:%d: %s.%s has no stub in %s", arg[i], lineNumber, owner, method, stubsPath)
			end
		end
	end
end

for _, message in ipairs(missing) do
	print(message)
end
print(string.format("%d registered methods, %d without a stub", total, #missing))
os.exit(#missing == 0 and 0 or 1)
