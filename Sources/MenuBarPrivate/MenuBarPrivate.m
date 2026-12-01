//
//  MenuBarPrivate.m
//  Icon Hider
//

#import "MenuBarPrivate.h"
#import <dlfcn.h>

static NSString *const MBPFrameworkPath =
    @"/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore";
static NSString *const MBPConfigurationClassName = @"MBAssessmentModeConfiguration";
static NSString *const MBPAssertionClassName = @"MBAssessmentModeAssertion";
static NSString *const MBPErrorDomain = @"IconHider.MenuBarPrivate";

// Nur für den Compiler: So weiß ARC, dass init… ein Initialisierer ist und
// Speicher korrekt verwaltet wird. Ob die Klassen die Methoden wirklich haben,
// prüft MBPAssessmentUnavailableReason vor jeder Benutzung.
@protocol MBPConfiguration <NSObject>
- (instancetype)initWithAllowedSystemItems:(NSArray<NSNumber *> *)systemItems
                  allowedBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers;
@end

@protocol MBPAssertion <NSObject>
- (void)activateWithConfiguration:(id)configuration
                completionHandler:(void (^)(NSError * _Nullable error))completionHandler;
- (void)invalidate;
@end

static NSError *MBPError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:MBPErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

NSString *MBPAssessmentUnavailableReason(void) {
    static NSString *reason = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!dlopen(MBPFrameworkPath.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL)) {
            const char *details = dlerror();
            reason = [NSString stringWithFormat:@"MenuBarClientCore lässt sich nicht laden (erst ab macOS 27 vorhanden): %s",
                      details ? details : "unbekannt"];
            return;
        }
        Class configuration = NSClassFromString(MBPConfigurationClassName);
        Class assertion = NSClassFromString(MBPAssertionClassName);
        if (!configuration || !assertion) {
            reason = @"Die Klassen des Prüfungsmodus fehlen – Apple hat das Framework geändert.";
            return;
        }
        SEL init = NSSelectorFromString(@"initWithAllowedSystemItems:allowedBundleIdentifiers:");
        SEL activate = NSSelectorFromString(@"activateWithConfiguration:completionHandler:");
        SEL invalidate = NSSelectorFromString(@"invalidate");
        if (![configuration instancesRespondToSelector:init]
            || ![assertion instancesRespondToSelector:activate]
            || ![assertion instancesRespondToSelector:invalidate]) {
            reason = @"Die Methoden des Prüfungsmodus haben sich geändert – Apple hat das Framework geändert.";
        }
    });
    return reason;
}

BOOL MBPAssessmentIsAvailable(void) {
    return MBPAssessmentUnavailableReason() == nil;
}

void MBPAssessmentActivate(NSArray<NSNumber *> *allowedSystemItems,
                           NSArray<NSString *> *allowedBundleIdentifiers,
                           void (^completion)(id _Nullable assertion, NSError * _Nullable error)) {
    void (^finish)(id, NSError *) = ^(id assertion, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(assertion, error);
        });
    };

    NSString *reason = MBPAssessmentUnavailableReason();
    if (reason) {
        finish(nil, MBPError(1, reason));
        return;
    }

    @try {
        Class configurationClass = NSClassFromString(MBPConfigurationClassName);
        Class assertionClass = NSClassFromString(MBPAssertionClassName);
        // Beide Listen müssen echte NSArrays sein: Das Framework greift per Index zu.
        id<MBPConfiguration> configuration =
            [(id<MBPConfiguration>)[configurationClass alloc] initWithAllowedSystemItems:[allowedSystemItems copy]
                                                                allowedBundleIdentifiers:[allowedBundleIdentifiers copy]];
        id<MBPAssertion> assertion = (id<MBPAssertion>)[[assertionClass alloc] init];
        if (!configuration || !assertion) {
            finish(nil, MBPError(2, @"Konfiguration oder Assertion ließ sich nicht anlegen."));
            return;
        }
        [assertion activateWithConfiguration:configuration completionHandler:^(NSError *error) {
            finish(error ? nil : assertion, error);
        }];
    } @catch (NSException *exception) {
        finish(nil, MBPError(3, [NSString stringWithFormat:@"%@: %@", exception.name, exception.reason]));
    }
}

void MBPAssessmentInvalidate(id assertion) {
    @try {
        if ([assertion respondsToSelector:@selector(invalidate)]) {
            [(id<MBPAssertion>)assertion invalidate];
        }
    } @catch (NSException *exception) {
        NSLog(@"IconHider: invalidate warf %@: %@", exception.name, exception.reason);
    }
}
