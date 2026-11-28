#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

BOOL SMNativeVisibilityIsAvailable(void);

void SMNativeVisibilityActivate(
    NSArray<NSNumber *> *allowedSystemItems,
    NSArray<NSString *> *allowedBundleIdentifiers,
    void (^completion)(id _Nullable assertion, NSError * _Nullable error)
);

void SMNativeVisibilityInvalidate(id assertion);

NS_ASSUME_NONNULL_END
