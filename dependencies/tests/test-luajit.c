#include <lua.h>
#include <lauxlib.h>
#include <lualib.h>
#include <luajit.h>
#include <stdio.h>

int main(void)
{
    printf("LuaJIT version: %s\n", LUAJIT_VERSION);
    fflush(stdout);

    lua_State *L = luaL_newstate();

    if (!L) {
        fprintf(stderr, "Lua state creation failed\n");
        return 1;
    }

    luaL_openlibs(L);

    puts("Lua state initialization: PASS");
    fflush(stdout);

    if (!luaJIT_setmode(
        L, 0, LUAJIT_MODE_ENGINE | LUAJIT_MODE_ON
    )) {
        fprintf(stderr, "JIT initialization failed\n");
        lua_close(L);
        return 2;
    }

    const char *code =
        "local sum = 0\n"
        "for i = 1,10000 do sum = sum+i end\n"
        "local enabled = require('jit').status()\n"
        "return sum, enabled\n";

    if (luaL_dostring(L, code)) {
        fprintf(stderr, "Lua error: %s\n",
                lua_tostring(L, -1));
        lua_close(L);
        return 3;
    }

    int count = lua_gettop(L);

    printf("Returned values: %d\n", count);

    if (count != 2 ||
        !lua_isnumber(L, 1) ||
        !lua_isboolean(L, 2)) {

        fprintf(stderr, "Unexpected Lua return values\n");
        lua_close(L);
        return 4;
    }

    double result = lua_tonumber(L, 1);
    int enabled = lua_toboolean(L, 2);

    printf("Script result: %.0f\n", result);
    printf("JIT enabled: %s\n",
           enabled ? "yes" : "no");

    if (result != 50005000.0 || !enabled) {
        fprintf(stderr, "Functional result mismatch\n");
        lua_close(L);
        return 5;
    }

    lua_close(L);

    puts("Lua script execution: PASS");
    puts("JIT engine status: PASS");
    puts("Resource cleanup: PASS");

    return 0;
}
