#include <stddef.h>
typedef struct Runtime Runtime;
// Return the UTF-8 byte count, or -1 if unavailable or too large.
typedef ptrdiff_t (*ClipboardReader)(unsigned char *buffer, size_t capacity);
Runtime *runtime_new(ClipboardReader reader);
void runtime_free(Runtime *vm);
int runtime_load(Runtime *vm, const char *api, const char *script, size_t size, const char *directory);
size_t runtime_count(Runtime *vm);
const char *runtime_field(Runtime *vm, int row, int column, size_t *size);
int runtime_call(Runtime *vm, int id, const void *context);
// After a failed load or call. The string is valid until the next call or free.
const char *runtime_error(Runtime *vm, size_t *size);
unsigned int runtime_timeout_ms(Runtime *vm);
