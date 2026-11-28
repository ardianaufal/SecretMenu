#import "SMNativeVisibilityShim.h"
#import <dlfcn.h>
#import <objc/message.h>

static NSString *const SMNativeVisibilityErrorDomain = @"com.ardianaufal.SecretMenu.NativeVisibility";
static NSString *const SMFrameworkPath = @"/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore";
static NSString *const SMConfigurationClassName = @"MBAssessmentModeConfiguration";
static NSString *const SMAssertionClassName = @"MBAssessmentModeAssertion";

static NSError *SMNativeVisibilityError(NSString *reason) {
    return [NSError errorWithDomain:SMNativeVisibilityErrorDomain
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: reason}];
}

static SEL SMConfigurationInitSelector(void) {
    return @selector(initWithAllowedSystemItems:allowedBundleIdentifiers:);
}

static SEL SMActivateSelector(void) {
    return @selector(activateWithConfiguration:completionHandler:);
}

static SEL SMInvalidateSelector(void) {
    return @selector(invalidate);
}

BOOL SMNativeVisibilityIsAvailable(void) {
    static BOOL checked = NO;
    static BOOL available = NO;
    if (checked) {
        return available;
    }
    checked = YES;

    if (!dlopen(SMFrameworkPath.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL)) {
        available = NO;
        return NO;
    }

    Class configClass = NSClassFromString(SMConfigurationClassName);
    Class assertionClass = NSClassFromString(SMAssertionClassName);
    available = (configClass != Nil)
        && (assertionClass != Nil)
        && [configClass instancesRespondToSelector:SMConfigurationInitSelector()]
        && [assertionClass instancesRespondToSelector:SMActivateSelector()]
        && [assertionClass instancesRespondToSelector:SMInvalidateSelector()];
    return available;
}

void SMNativeVisibilityActivate(
    NSArray<NSNumber *> *allowedSystemItems,
    NSArray<NSString *> *allowedBundleIdentifiers,
    void (^completion)(id _Nullable assertion, NSError * _Nullable error)
) {
    void (^finish)(id _Nullable, NSError * _Nullable) = ^(id _Nullable assertion, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(assertion, error);
        });
    };

    if (!SMNativeVisibilityIsAvailable()) {
        finish(nil, SMNativeVisibilityError(@"MenuBarClientCore is unavailable on this macOS version."));
        return;
    }

    @try {
        Class configClass = NSClassFromString(SMConfigurationClassName);
        Class assertionClass = NSClassFromString(SMAssertionClassName);

        id configuration = ((id (*)(id, SEL, NSArray *, NSArray *))objc_msgSend)(
            [configClass alloc],
            SMConfigurationInitSelector(),
            [allowedSystemItems copy],
            [allowedBundleIdentifiers copy]
        );
        id assertion = [[assertionClass alloc] init];

        if (!configuration || !assertion) {
            finish(nil, SMNativeVisibilityError(@"Failed to allocate visibility configuration or assertion."));
            return;
        }

        ((void (*)(id, SEL, id, void (^)(NSError * _Nullable)))objc_msgSend)(
            assertion,
            SMActivateSelector(),
            configuration,
            ^(NSError * _Nullable error) {
                finish(error ? nil : assertion, error);
            }
        );
    } @catch (NSException *exception) {
        finish(nil, SMNativeVisibilityError([NSString stringWithFormat:@"%@: %@", exception.name, exception.reason]));
    }
}

void SMNativeVisibilityInvalidate(id assertion) {
    @try {
        if (assertion && [assertion respondsToSelector:SMInvalidateSelector()]) {
            ((void (*)(id, SEL))objc_msgSend)(assertion, SMInvalidateSelector());
        }
    } @catch (NSException *exception) {
        NSLog(@"SecretMenu: invalidate raised %@: %@", exception.name, exception.reason);
    }
}
