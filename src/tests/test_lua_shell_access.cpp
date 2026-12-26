#define BOOST_TEST_MODULE lua_shell_access

#include "../otpch.h"

#include "../luascript.h"

#include <boost/test/unit_test.hpp>

namespace {

struct ClosedState
{
	ClosedState()
	{
		luaL_openlibs(L);
		tfs::lua::closeShellAccess(L);
	}
	~ClosedState() { lua_close(L); }

	bool holds(std::string_view expression)
	{
		const std::string source = "return " + std::string{expression};
		if (luaL_dostring(L, source.data()) != 0) {
			BOOST_ERROR(lua_tostring(L, -1));
			lua_pop(L, 1);
			return false;
		}
		const bool result = lua_toboolean(L, -1) != 0;
		lua_pop(L, 1);
		return result;
	}

	lua_State* L = luaL_newstate();
};

} // namespace

BOOST_FIXTURE_TEST_CASE(test_scripts_cannot_start_programs, ClosedState)
{
	BOOST_TEST(holds("os.execute == nil"));
	BOOST_TEST(holds("io.popen == nil"));
	BOOST_TEST(holds("os.exit == nil"));
	BOOST_TEST(holds("package.loaded.os.execute == nil"));
}

BOOST_FIXTURE_TEST_CASE(test_scripts_cannot_load_native_code, ClosedState)
{
	BOOST_TEST(holds("package.loadlib == nil"));
	BOOST_TEST(holds("package.cpath == ''"));
	BOOST_TEST(holds("not pcall(require, 'ffi')"));
	BOOST_TEST(holds("#(package.searchers or package.loaders) == 2"));
	BOOST_TEST(holds("(function() package.cpath = './?.so' local ok, err = pcall(require, 'no_such_native_module') "
	                 "return not ok and not err:find('%.so') end)()"));
}

BOOST_FIXTURE_TEST_CASE(test_scripts_keep_files_clock_and_lua_modules, ClosedState)
{
	BOOST_TEST(holds("type(io.open) == 'function'"));
	BOOST_TEST(holds("type(os.time) == 'function' and type(os.date) == 'function' and type(os.clock) == 'function'"));
	BOOST_TEST(holds("type(require) == 'function' and type(dofile) == 'function'"));
	BOOST_TEST(holds("type(debug.traceback) == 'function'"));
}

BOOST_FIXTURE_TEST_CASE(test_closing_twice_leaves_the_stack_alone, ClosedState)
{
	tfs::lua::closeShellAccess(L);
	BOOST_TEST(holds("os.execute == nil and package.cpath == ''"));
	BOOST_TEST(lua_gettop(L) == 0);
}
