#include "Hardware.h"
#include <IOKit/IOKitLib.h>
#include <math.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>

// AppleSMC user-client ABI. Reserved fields retain the driver's natural alignment.
typedef struct {
    uint32_t key;
    uint8_t version[8];
    uint8_t limits[16];
    uint32_t size;
    uint32_t type;
    uint8_t attributes;
    uint8_t reserved[3];
    uint8_t result;
    uint8_t status;
    uint8_t command;
    uint32_t index;
    uint8_t bytes[32];
} SMCRequest;

_Static_assert(sizeof(SMCRequest) == 80 && offsetof(SMCRequest, size) == 28 &&
               offsetof(SMCRequest, command) == 42 && offsetof(SMCRequest, bytes) == 48,
               "AppleSMC request layout");

static int call(io_connect_t connection, const SMCRequest *input, SMCRequest *output) {
    size_t size = sizeof(*output);
    memset(output, 0, size);
    return IOConnectCallStructMethod(connection, 2, input, sizeof(*input), output, &size)
        == KERN_SUCCESS && size == sizeof(*output) && output->result == 0;
}

static double read_temperature(io_connect_t connection, const char key[4]) {
    SMCRequest input = {0}, output = {0};
    for (int index = 0; index < 4; ++index) {
        input.key = (input.key << 8) | (uint8_t)key[index];
    }

    input.command = 9;
    if (!call(connection, &input, &output) || output.size != 4 ||
        output.type != 0x666c7420) { // 'flt '
        return NAN;
    }
    input.size = output.size;
    input.command = 5;
    if (!call(connection, &input, &output)) {
        return NAN;
    }

    float temperature;
    memcpy(&temperature, output.bytes, sizeof(temperature));
    return temperature >= 15 && temperature <= 120 ? temperature : NAN;
}

double flox_cpu_temperature(void) {
    const char *keys[] = {"Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j",
                         "Tp1h", "Tp1t", "Tp1p", "Tp1l"};
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return NAN;

    io_connect_t connection = IO_OBJECT_NULL;
    kern_return_t status = IOServiceOpen(service, mach_task_self(), 0, &connection);
    IOObjectRelease(service);
    if (status != KERN_SUCCESS) return NAN;

    double hottest = NAN;
    for (size_t index = 0; index < sizeof(keys) / sizeof(keys[0]); ++index) {
        hottest = fmax(hottest, read_temperature(connection, keys[index]));
    }
    IOServiceClose(connection);
    return hottest;
}
