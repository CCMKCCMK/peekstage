#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

/// Adds a display that exists only in software, for as long as the returned object lives.
/// nil when this version of macOS does not allow it.
id _Nullable PSCreateDisplay(NSString *_Nonnull name, CGSize size, CGDirectDisplayID *_Nonnull displayID, void (^_Nonnull gone)(void));
