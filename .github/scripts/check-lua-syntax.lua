-- Compiles every file given on the command line without running it, like luac -p, and fails if any does not
-- compile. Works with every Lua runtime, including LuaJIT installs that do not ship the jit.* modules luajit -b needs.
local failed = 0
for _, path in ipairs(arg) do
	local chunk, err = loadfile(path)
	if not chunk then
		print(err)
		failed = failed + 1
	end
end
print(string.format("%s: %d files, %d with errors", jit and jit.version or _VERSION, #arg, failed))
os.exit(failed == 0 and 0 or 1)
