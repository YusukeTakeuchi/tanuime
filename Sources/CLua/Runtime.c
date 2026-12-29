#include "include/Runtime.h"
#include "lua/lauxlib.h"
#include "lua/lualib.h"
#include <stdlib.h>
#include <CoreFoundation/CoreFoundation.h>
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

void tanu_check_search(lua_State *L) {
    void *ud;
    lua_getallocf(L, &ud);
    Runtime *vm = ud;
    if (clock_gettime_nsec_np(CLOCK_MONOTONIC) >= vm->deadline)
        luaL_error(L, "search timeout");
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

static int date_string(lua_State *L) {
    size_t len;
    const char *format = luaL_checklstring(L, 1, &len);
    if (len > 128) return luaL_error(L, "date format too long");
    char buffer[1024];
    time_t now = time(NULL);
    struct tm local;
    localtime_r(&now, &local);
    size_t size = strftime(buffer, sizeof(buffer), format, &local);
    if (!size) return luaL_error(L, "invalid date");
    lua_pushlstring(L, buffer, size);
    return 1;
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
    lua_pushcfunction(L, date_string);
    lua_setglobal(L, "date_string");
    if (luaL_loadstring(L, lua_touserdata(L, 1)) ||
        luaL_loadbufferx(L, lua_touserdata(L, 2), lua_tointeger(L, 3), "@init.lua", "t"))
        return lua_error(L);
    lua_call(L, 1, 2);
    lua_setfield(L, LUA_REGISTRYINDEX, "dispatch");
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
    return lua_pcall(L, 3, 1, 0) || clock_gettime_nsec_np(CLOCK_MONOTONIC) >= vm->deadline;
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

// Input is a Swift-owned snapshot of strings, integers, booleans, lists
// and string-keyed dictionaries, with bounded nesting.
static void push_value(lua_State *L, CFTypeRef value) {
    CFTypeID type = CFGetTypeID(value);
    if (type == CFStringGetTypeID()) {
        CFIndex length = CFStringGetLength(value), size;
        char buffer[16384];
        if (CFStringGetBytes(value, CFRangeMake(0, length), kCFStringEncodingUTF8,
                             0, false, (UInt8 *)buffer, sizeof(buffer), &size) != length)
            luaL_error(L, "context too long");
        lua_pushlstring(L, buffer, size);
    } else if (type == CFArrayGetTypeID()) {
        CFIndex n = CFArrayGetCount(value);
        lua_createtable(L, (int)n, 0);
        for (CFIndex i = 0; i < n; ++i) {
            push_value(L, CFArrayGetValueAtIndex(value, i));
            lua_rawseti(L, -2, i + 1);
        }
    } else if (type == CFDictionaryGetTypeID()) {
        CFIndex n = CFDictionaryGetCount(value);
        const void *keys[32], *values[32];
        if (n > 32) luaL_error(L, "too many fields");
        CFDictionaryGetKeysAndValues(value, keys, values);
        lua_createtable(L, 0, (int)n);
        for (CFIndex i = 0; i < n; ++i) {
            push_value(L, keys[i]);
            push_value(L, values[i]);
            lua_rawset(L, -3);
        }
    } else if (type == CFBooleanGetTypeID()) {
        lua_pushboolean(L, CFBooleanGetValue(value));
    } else if (type == CFNumberGetTypeID()) {
        int64_t number;
        CFNumberGetValue(value, kCFNumberSInt64Type, &number);
        lua_pushinteger(L, number);
    } else luaL_error(L, "invalid snapshot");
}

static int dispatch(lua_State *L) {
    lua_getfield(L, LUA_REGISTRYINDEX, "dispatch");
    lua_pushvalue(L, 1);
    push_value(L, lua_touserdata(L, 2));
    lua_call(L, 2, 1);
    return 1;
}

int runtime_call(Runtime *vm, int id, const void *context) {
    lua_State *L = vm->L;
    lua_settop(L, 0);
    vm->ticks = 250;
    vm->deadline = clock_gettime_nsec_np(CLOCK_MONOTONIC) + 10000000;
    lua_pushcfunction(L, dispatch);
    lua_pushinteger(L, id);
    lua_pushlightuserdata(L, (void *)context);
    return lua_pcall(L, 2, 1, 0) || clock_gettime_nsec_np(CLOCK_MONOTONIC) >= vm->deadline;
}
