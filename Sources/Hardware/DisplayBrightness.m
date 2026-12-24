#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include "Hardware.h"

@interface NSObject (FloxDisplayBrightness)
- (id)copyPropertyForKey:(NSString *)key andDisplay:(unsigned long long)display;
- (BOOL)setProperty:(id)value withKey:(NSString *)key andDisplay:(unsigned long long)display;
@end

static id brightnessClient(void) {
    static id client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY);
        client = [[NSClassFromString(@"BrightnessSystemClient") alloc] init];
    });
    return client;
}

int flox_display_auto_brightness(uint32_t display_id) {
    id client = brightnessClient();
    if (![client respondsToSelector:@selector(copyPropertyForKey:andDisplay:)] ||
        ![client respondsToSelector:@selector(setProperty:withKey:andDisplay:)]) {
        return -1;
    }
    id value = [client copyPropertyForKey:@"DisplayBrightnessAuto" andDisplay:display_id];
    int state = [value isKindOfClass:[NSNumber class]] ? [value boolValue] : -1;
#if !__has_feature(objc_arc)
    [value release];
#endif
    return state;
}

int flox_set_display_auto_brightness(uint32_t display_id, int enabled) {
    id client = brightnessClient();
    return [client respondsToSelector:@selector(setProperty:withKey:andDisplay:)] &&
        [client setProperty:@(enabled != 0) withKey:@"DisplayBrightnessAuto" andDisplay:display_id];
}
