#include "include/Runtime.h"
#include "lua/lauxlib.h"
#include "lua/lualib.h"
#include <stdlib.h>
#include <time.h>

struct Runtime {
    lua_State *L;
    size_t used;
    int ticks;
    uint64_t deadline;
};

static void *allocate(void *ud, void *ptr, size_t old, size_t size) {
    Runtime *vm = ud;
    size_t base = vm->used - (ptr ? old : 0);
    if (!size) {
        free(ptr);
        vm->used = base;
        return NULL;
    }
    if (size > 8 * 1024 * 1024 - base) return NULL;
    void *result = realloc(ptr, size);
    if (result) vm->used = base + size;
    return result;
}

static void check(lua_State *L, lua_Debug *ar) {
    void *ud;
    lua_getallocf(L, &ud);
    Runtime *vm = ud;
    if (--vm->ticks <= 0 || clock_gettime_nsec_np(CLOCK_MONOTONIC) >= vm->deadline)
        luaL_error(L, "execution limit");
}

Runtime *runtime_new(void) {
    Runtime *vm = calloc(1, sizeof(Runtime));
    if (vm && !(vm->L = lua_newstate(allocate, vm))) {
        free(vm);
        return NULL;
    }
    return vm;
}

void runtime_free(Runtime *vm) {
    lua_close(vm->L);
    free(vm);
}

// Keep all allocating Lua operations inside a protected C call. Lua errors
// (including allocator failures) must never longjmp across Swift frames.
static int bind_env(lua_State *L) {
    lua_setupvalue(L, 1, 1);
    return 0;
}

static int initialize(lua_State *L) {
    luaL_requiref(L, "_G", luaopen_base, 1);
    luaL_requiref(L, "string", luaopen_string, 1);
    luaL_requiref(L, "math", luaopen_math, 1);
    luaL_requiref(L, "table", luaopen_table, 1);
    luaL_requiref(L, "utf8", luaopen_utf8, 1);
    lua_settop(L, 3);
    lua_pushcfunction(L, bind_env);
    lua_setglobal(L, "bind");
    if (luaL_loadstring(L, lua_touserdata(L, 1)) ||
        luaL_loadbufferx(L, lua_touserdata(L, 2), lua_tointeger(L, 3), "@init.lua", "t"))
        return lua_error(L);
    lua_call(L, 1, 1);
    return 1;
}

int runtime_load(Runtime *vm, const char *api, const char *script, size_t size) {
    lua_State *L = vm->L;
    vm->ticks = 2000;
    vm->deadline = clock_gettime_nsec_np(CLOCK_MONOTONIC) + 50000000;
    lua_sethook(L, check, LUA_MASKCOUNT, 1000);
    lua_pushcfunction(L, initialize);
    lua_pushlightuserdata(L, (void *)api);
    lua_pushlightuserdata(L, (void *)script);
    lua_pushinteger(L, size);
    return lua_pcall(L, 3, 1, 0);
}

size_t runtime_count(Runtime *vm) {
    return lua_rawlen(vm->L, 1);
}

const char *runtime_field(Runtime *vm, int row, int column, size_t *size) {
    lua_State *L = vm->L;
    lua_rawgeti(L, 1, row);
    lua_rawgeti(L, -1, column);
    const char *value = lua_type(L, -1) == LUA_TSTRING ? lua_tolstring(L, -1, size) : NULL;
    lua_pop(L, 2);
    return value;
}
