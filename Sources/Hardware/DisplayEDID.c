#include "Hardware.h"
#include <CoreGraphics/CoreGraphics.h>
#include <IOKit/IOKitLib.h>
#include <dlfcn.h>
#include <string.h>

typedef CFDictionaryRef (*DisplayInfo)(CGDirectDisplayID);
typedef CFTypeRef (*CreateService)(CFAllocatorRef, io_service_t);
typedef IOReturn (*SetOverride)(CFTypeRef, uint32_t, CFDataRef);

static bool is_external_proxy(io_registry_entry_t entry) {
    io_name_t name = {0};
    if (IORegistryEntryGetName(entry, name) != kIOReturnSuccess || strcmp(name, "DCPAVServiceProxy")) return false;
    CFTypeRef location = IORegistryEntryCreateCFProperty(entry, CFSTR("Location"), kCFAllocatorDefault, 0);
    bool external = location && CFEqual(location, CFSTR("External"));
    if (location) CFRelease(location);
    return external;
}

static io_service_t external_proxy(CGDirectDisplayID id, DisplayInfo info) {
    CFDictionaryRef dictionary = info(id);
    if (!dictionary) return 0;
    CFTypeRef value = CFDictionaryGetValue(dictionary, CFSTR("IODisplayLocation"));
    char path[1024] = {0};
    bool found = value && CFGetTypeID(value) == CFStringGetTypeID() &&
        CFStringGetCString(value, path, sizeof(path), kCFStringEncodingUTF8);
    CFRelease(dictionary);
    if (!found) return 0;

    io_registry_entry_t display = IORegistryEntryFromPath(kIOMainPortDefault, path);
    if (!display) return 0;
    if (is_external_proxy(display)) return display;
    io_iterator_t children = 0;
    kern_return_t status = IORegistryEntryCreateIterator(display, kIOServicePlane, kIORegistryIterateRecursively, &children);
    IOObjectRelease(display);
    if (status != KERN_SUCCESS) return 0;

    io_service_t exact = 0, child;
    while ((child = IOIteratorNext(children))) {
        if (is_external_proxy(child)) {
            if (exact) {
                // Ambiguous paths must never apply a timing to the wrong monitor.
                IOObjectRelease(exact);
                IOObjectRelease(child);
                exact = 0;
                break;
            }
            exact = child;
        } else {
            IOObjectRelease(child);
        }
    }
    IOObjectRelease(children);
    return exact;
}

int flox_set_virtual_edid(uint32_t display_id, const uint8_t *bytes, uint32_t length) {
    if (!display_id || !CGDisplayIsOnline(display_id) || CGDisplayIsBuiltin(display_id)) return -1;
    void *core = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY);
    void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
    if (!core || !io) {
        if (core) dlclose(core);
        if (io) dlclose(io);
        return -1;
    }
    DisplayInfo info = (DisplayInfo)dlsym(core, "CoreDisplay_DisplayCreateInfoDictionary");
    CreateService create = (CreateService)dlsym(io, "IOAVServiceCreateWithService");
    SetOverride set = (SetOverride)dlsym(io, "IOAVServiceSetVirtualEDIDMode");
    int result = -1;
    io_service_t entry = info && create && set ? external_proxy(display_id, info) : 0;
    if (entry) {
        CFTypeRef service = create(kCFAllocatorDefault, entry);
        if (service) {
            CFDataRef edid = bytes ? CFDataCreate(kCFAllocatorDefault, bytes, length) : NULL;
            result = (!bytes || edid) ? set(service, bytes ? 1 : 0, edid) : -1;
            if (edid) CFRelease(edid);
            CFRelease(service);
        }
        IOObjectRelease(entry);
    }
    dlclose(io);
    dlclose(core);
    return result;
}
