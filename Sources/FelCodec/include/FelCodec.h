#pragma once
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
#pragma GCC visibility push(default)
typedef struct FelZEncoder FelZEncoder;
FelZEncoder *fel_z_create(void);
void fel_z_destroy(FelZEncoder *context);
size_t fel_z_pack(FelZEncoder *context, void *out, size_t capacity, const void *source, size_t size);
int fel_z_read(void *destination, size_t expected, const void *frame, size_t count);
int fel_columns(void *output, const void *input, size_t bytes, size_t width, size_t period, int reverse);
int fel_valid_locale(const char *tag);
int fel_valid_message(const uint16_t *pattern, int32_t length, const char *locale);
int32_t fel_message_number(const uint16_t *pattern, int32_t length, const char *locale,
                           double value, uint16_t *output, int32_t capacity);
int32_t fel_message_select(const uint16_t *pattern, int32_t length, const char *locale,
                           const uint16_t *value, uint16_t *output, int32_t capacity);
#pragma GCC visibility pop
#ifdef __cplusplus
}
#endif
