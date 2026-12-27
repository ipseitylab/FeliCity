#include "FelCodec.h"
#include <unicode/utypes.h>

// macOS includes the stable ICU C entry points in libicucore but only
// ships a subset of its public C headers. Keep the ABI declarations here.
typedef void *UMessageFormat;
extern UMessageFormat *umsg_open(const UChar *, int32_t, const char *, void *, UErrorCode *);
extern int32_t umsg_format(const UMessageFormat *, UChar *, int32_t, UErrorCode *, ...);
extern void umsg_close(UMessageFormat *);
extern int32_t uloc_forLanguageTag(const char *, char *, int32_t, int32_t *, UErrorCode *);

int fel_valid_locale(const char *tag) {
    UErrorCode status = U_ZERO_ERROR;
    int32_t consumed = 0;
    char converted[256];
    uloc_forLanguageTag(tag, converted, sizeof converted, &consumed, &status);
    return U_SUCCESS(status) && consumed > 0 && !tag[consumed];
}

int fel_valid_message(const uint16_t *pattern, int32_t length, const char *locale) {
    UErrorCode status = U_ZERO_ERROR;
    UMessageFormat *message = umsg_open(pattern, length, locale, NULL, &status);
    if (message) umsg_close(message);
    return U_SUCCESS(status);
}

// ICU's C API is variadic and positional. The Swift compiler emits only
// single-operand templates here. Never call umsg_format on a raw pack.
static int32_t format(const uint16_t *pattern, int32_t length, const char *locale,
                      double value, const uint16_t *selection, uint16_t *output, int32_t capacity) {
    UErrorCode status = U_ZERO_ERROR;
    UMessageFormat *message = umsg_open(pattern, length, locale, NULL, &status);
    if (!message) return -1;
    if (U_FAILURE(status)) {
        umsg_close(message);
        return -1;
    }
    int32_t n = selection ? umsg_format(message, output, capacity, &status, selection)
                          : umsg_format(message, output, capacity, &status, value);
    umsg_close(message);
    return U_SUCCESS(status) && n <= capacity ? n : -1;
}

int32_t fel_message_number(const uint16_t *pattern, int32_t length, const char *locale,
                           double value, uint16_t *output, int32_t capacity) {
    return format(pattern, length, locale, value, NULL, output, capacity);
}
int32_t fel_message_select(const uint16_t *pattern, int32_t length, const char *locale,
                           const uint16_t *value, uint16_t *output, int32_t capacity) {
    return format(pattern, length, locale, 0, value, output, capacity);
}
