// The CGVirtualDisplay classes live in CoreGraphics but are not documented,
// so a macOS update can change them. Everything that depends on them is here.
#import "Display.h"

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(NSUInteger)w height:(NSUInteger)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(retain) NSArray<CGVirtualDisplayMode *> *modes;
@property unsigned int hiDPI;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue;
@property(retain) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, vendorID, productID, serialNum;
@property CGSize sizeInMillimeters;
@property(copy) void (^terminationHandler)(id, id);
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@property(readonly) unsigned int displayID;
@end

id PSCreateDisplay(NSString *name, CGSize size, CGDirectDisplayID *displayID, void (^gone)(void)) {
    Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), S = NSClassFromString(@"CGVirtualDisplaySettings"),
          M = NSClassFromString(@"CGVirtualDisplayMode"), V = NSClassFromString(@"CGVirtualDisplay");
    if (!D || !S || !M || !V) return nil;
    CGVirtualDisplayDescriptor *d = [D new];
    d.queue = dispatch_get_main_queue();
    d.name = name;
    d.maxPixelsWide = MAX(size.width * 2, 3840);
    d.maxPixelsHigh = MAX(size.height * 2, 2400);
    d.sizeInMillimeters = CGSizeMake(302, 302 * size.height / size.width);
    // Always the same numbers: macOS keeps a record of every display it has ever seen.
    d.vendorID = 0x5053; d.productID = 1; d.serialNum = 1;
    d.terminationHandler = ^(id a, id b) { gone(); };
    CGVirtualDisplay *display = [[V alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [S new];
    s.hiDPI = 1;
    s.modes = @[[[M alloc] initWithWidth:size.width height:size.height refreshRate:60],
                [[M alloc] initWithWidth:1920 height:1200 refreshRate:60],
                [[M alloc] initWithWidth:1920 height:1080 refreshRate:60],
                [[M alloc] initWithWidth:1280 height:800 refreshRate:60]];
    if (!display || ![display applySettings:s] || !display.displayID) return nil;
    *displayID = display.displayID;
    return display;
}
