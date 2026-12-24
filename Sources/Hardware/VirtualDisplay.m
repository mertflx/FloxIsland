#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "Hardware.h"

// Unpublished CoreGraphics interfaces. Resolve by name so older or newer
// WindowServer implementations can leave this capability unavailable.
@interface FloxVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(copy) NSString *name;
@property uint32_t serialNum;
@property uint32_t serialNumber;
@property uint32_t vendorID;
@property uint32_t productID;
@property uint32_t maxPixelsWide;
@property uint32_t maxPixelsHigh;
@property CGSize sizeInMillimeters;
@property CGPoint whitePoint;
@property CGPoint redPrimary;
@property CGPoint greenPrimary;
@property CGPoint bluePrimary;
@end

@interface FloxVirtualDisplaySettings : NSObject
@property uint32_t hiDPI;
@property(copy) NSArray *modes;
@end

@interface FloxVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)rate;
@end

@interface FloxVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(FloxVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(FloxVirtualDisplaySettings *)settings;
@property(readonly) uint32_t displayID;
@end

#if __has_feature(objc_arc)
#define FLOX_SCOPED(object) (object)
#define FLOX_DISCARD(object) do { (object) = nil; } while (0)
#else
#define FLOX_SCOPED(object) [(object) autorelease]
#define FLOX_DISCARD(object) [(object) release]
#endif

void *flox_virtual_display_create(uint32_t serial, uint32_t *display_id) {
    Class descriptorClass = NSClassFromString(@"CGVirtualDisplayDescriptor");
    Class settingsClass = NSClassFromString(@"CGVirtualDisplaySettings");
    Class modeClass = NSClassFromString(@"CGVirtualDisplayMode");
    Class displayClass = NSClassFromString(@"CGVirtualDisplay");
    if (!descriptorClass || !settingsClass || !modeClass || !displayClass || !display_id) return NULL;

    FloxVirtualDisplay *display = nil;
    @try {
        FloxVirtualDisplayDescriptor *descriptor = FLOX_SCOPED([[descriptorClass alloc] init]);
        descriptor.queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
        descriptor.name = @"Flox HiDPI";
        descriptor.vendorID = 0x464C;
        descriptor.productID = 1;
        if ([descriptor respondsToSelector:@selector(setSerialNum:)]) descriptor.serialNum = serial;
        if ([descriptor respondsToSelector:@selector(setSerialNumber:)]) descriptor.serialNumber = serial;
        descriptor.maxPixelsWide = 3840;
        descriptor.maxPixelsHigh = 2160;
        descriptor.sizeInMillimeters = CGSizeMake(530, 298);
        descriptor.whitePoint = CGPointMake(0.3127, 0.3290);
        descriptor.redPrimary = CGPointMake(0.640, 0.330);
        descriptor.greenPrimary = CGPointMake(0.300, 0.600);
        descriptor.bluePrimary = CGPointMake(0.150, 0.060);

        display = [[displayClass alloc] initWithDescriptor:descriptor];
        FloxVirtualDisplaySettings *settings = FLOX_SCOPED([[settingsClass alloc] init]);
        settings.hiDPI = 1;
        FloxVirtualDisplayMode *mode = FLOX_SCOPED([[modeClass alloc] initWithWidth:1920 height:1080 refreshRate:60]);
        if (!display || !mode || !settings) {
            FLOX_DISCARD(display);
            return NULL;
        }
        settings.modes = @[ mode ];
        if (![display applySettings:settings] || !display.displayID) {
            FLOX_DISCARD(display);
            return NULL;
        }
        *display_id = display.displayID;
#if __has_feature(objc_arc)
        return (__bridge_retained void *)display;
#else
        return display;
#endif
    } @catch (__unused NSException *exception) {
        FLOX_DISCARD(display);
        return NULL;
    }
}

void flox_virtual_display_destroy(void *handle) {
#if __has_feature(objc_arc)
    id display = (__bridge_transfer id)handle;
    (void)display;
#else
    [(id)handle release];
#endif
}
