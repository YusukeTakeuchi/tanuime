#include "include/Runtime.h"
#include "lua/lauxlib.h"
#include "lua/lualib.h"
#include <stdlib.h>
#include <CoreFoundation/CoreFoundation.h>
#include <time.h>
#include <string.h>

struct Runtime {
    lua_State *L;
    ClipboardReader read_clipboard;
    size_t used;
    bool loading;
    uint64_t callback_ms;
    uint64_t started;
    uint64_t deadline;
    unsigned int timeout_ms;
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
    if (clock_gettime_nsec_np(CLOCK_MONOTONIC) >= vm->deadline) {
        // luaL_error would blame the caller of the interrupted function.
        luaL_where(L, 0);
        lua_pushliteral(L, "execution limit");
        lua_concat(L, 2);
        lua_error(L);
    }
}

void tanu_check_search(lua_State *L) {
    void *ud;
    lua_getallocf(L, &ud);
    Runtime *vm = ud;
    if (clock_gettime_nsec_np(CLOCK_MONOTONIC) >= vm->deadline)
        luaL_error(L, "search timeout");
}

Runtime *runtime_new(ClipboardReader reader) {
    Runtime *vm = calloc(1, sizeof(Runtime));
    if (vm && !(vm->L = lua_newstate(allocate, vm))) {
        free(vm);
        return NULL;
    }
    if (vm) vm->read_clipboard = reader;
    return vm;
}

void runtime_free(Runtime *vm) {
    lua_close(vm->L);
    free(vm);
}

// Keep all allocating Lua operations inside a protected C call. Lua errors
// (including allocator failures) must never longjmp across Swift frames.
static void set_deadline(Runtime *vm, uint64_t ms) {
    vm->timeout_ms = 0;
    vm->deadline = ms ? vm->started + ms * 1000000 : UINT64_MAX;
}

// A blocking call can return successfully after the deadline, leaving a table
// instead of an error string on the stack.
static int finish_call(Runtime *vm, int status) {
    if (clock_gettime_nsec_np(CLOCK_MONOTONIC) >= vm->deadline)
        vm->timeout_ms = (unsigned int)((vm->deadline - vm->started) / 1000000);
    return status || vm->timeout_ms;
}

unsigned int runtime_timeout_ms(Runtime *vm) { return vm->timeout_ms; }

const char *runtime_error(Runtime *vm, size_t *size) {
    // Never coerce values here: conversion can allocate outside lua_pcall.
    return lua_type(vm->L, -1) == LUA_TSTRING ? lua_tolstring(vm->L, -1, size) : NULL;
}

static int set_timeout(lua_State *L) {
    void *ud;
    lua_getallocf(L, &ud);
    Runtime *vm = ud;
    if (!lua_isnil(L, 1)) {
        if (!vm->loading) return luaL_error(L, "load_ms only applies during configuration");
        set_deadline(vm, luaL_checkinteger(L, 1));
    }
    if (!lua_isnil(L, 2)) {
        vm->callback_ms = luaL_checkinteger(L, 2);
        if (!vm->loading) set_deadline(vm, vm->callback_ms);
    }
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

static int clipboard(lua_State *L) {
    void *ud;
    lua_getallocf(L, &ud);
    Runtime *vm = ud;
    const size_t capacity = 256 * 1024;
    luaL_Buffer buffer;
    char *bytes = luaL_buffinitsize(L, &buffer, capacity);
    ptrdiff_t size = vm->read_clipboard((unsigned char *)bytes, capacity);
    if (size < 0 || (size_t)size > capacity) {
        luaL_pushresultsize(&buffer, 0);
        lua_pushnil(L);
    } else {
        luaL_pushresultsize(&buffer, size);
    }
    return 1;
}

static int initialize(lua_State *L) {
    luaL_openlibs(L);
    const char *api = lua_touserdata(L, 1);
    if (luaL_loadbuffer(L, api, strlen(api), "@TanuIME.lua") ||
        luaL_loadbufferx(L, lua_touserdata(L, 2), lua_tointeger(L, 3), "@init.lua", "t"))
        return lua_error(L);
    lua_pushcfunction(L, date_string);
    lua_pushcfunction(L, set_timeout);
    lua_pushstring(L, (const char *)lua_touserdata(L, 4));
    lua_pushcfunction(L, clipboard);
    lua_call(L, 5, 2);
    lua_setfield(L, LUA_REGISTRYINDEX, "dispatch");
    return 1;
}

int runtime_load(Runtime *vm, const char *api, const char *script, size_t size, const char *directory) {
    lua_State *L = vm->L;
    vm->loading = true;
    vm->callback_ms = 10;
    vm->started = clock_gettime_nsec_np(CLOCK_MONOTONIC);
    set_deadline(vm, 50);
    lua_sethook(L, check, LUA_MASKCOUNT, 1000);
    lua_pushcfunction(L, initialize);
    lua_pushlightuserdata(L, (void *)api);
    lua_pushlightuserdata(L, (void *)script);
    lua_pushinteger(L, size);
    lua_pushlightuserdata(L, (void *)directory);
    int status = lua_pcall(L, 4, 1, 0);
    vm->loading = false;
    return finish_call(vm, status);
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
    vm->started = clock_gettime_nsec_np(CLOCK_MONOTONIC);
    set_deadline(vm, vm->callback_ms);
    lua_pushcfunction(L, dispatch);
    lua_pushinteger(L, id);
    lua_pushlightuserdata(L, (void *)context);
    return finish_call(vm, lua_pcall(L, 2, 1, 0));
}
