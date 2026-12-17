// Author: Kyle D. Gilsdorf
#define _GNU_SOURCE

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

struct ftdi_context;

typedef int (*ftdi_open_by_id_fn)(
    struct ftdi_context *,
    int,
    int
);

typedef int (*ftdi_open_by_string_fn)(
    struct ftdi_context *,
    const char *
);

static void *lookup_next(const char *name)
{
    const char *error;
    void *symbol;

    dlerror();
    symbol = dlsym(RTLD_NEXT, name);
    error = dlerror();

    if (error != NULL) {
        fprintf(
            stderr,
            "usbblaster-select: cannot locate %s: %s\n",
            name,
            error
        );
        return NULL;
    }

    return symbol;
}

__attribute__((constructor))
static void preload_loaded(void)
{
    const char *selector =
        getenv("OPENOCD_USB_BLASTER_DEVICE");

    if (selector != NULL && selector[0] != '\0') {
        fprintf(
            stderr,
            "usbblaster-select: preload active for %s\n",
            selector
        );
    }
}

int ftdi_usb_open(
    struct ftdi_context *ftdi,
    int vendor,
    int product
)
{
    const char *selector =
        getenv("OPENOCD_USB_BLASTER_DEVICE");

    if (selector != NULL && selector[0] != '\0') {
        union {
            void *object;
            ftdi_open_by_string_fn function;
        } open_string = {
            .object = lookup_next("ftdi_usb_open_string")
        };

        if (open_string.object == NULL)
            return -1;

        fprintf(
            stderr,
            "usbblaster-select: selecting %s\n",
            selector
        );

        return open_string.function(ftdi, selector);
    }

    union {
        void *object;
        ftdi_open_by_id_fn function;
    } open_by_id = {
        .object = lookup_next("ftdi_usb_open")
    };

    if (open_by_id.object == NULL)
        return -1;

    return open_by_id.function(ftdi, vendor, product);
}
