#include <stddef.h>
typedef struct Runtime Runtime;
Runtime *runtime_new(void);
void runtime_free(Runtime *vm);
int runtime_load(Runtime *vm, const char *api, const char *script, size_t size, const char *directory);
size_t runtime_count(Runtime *vm);
const char *runtime_field(Runtime *vm, int row, int column, size_t *size);
int runtime_call(Runtime *vm, int id, const void *context);
