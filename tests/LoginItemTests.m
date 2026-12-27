#import "../LoginItem.h"

// Exercise the same decisions as the app without changing the Mac's login items.
@interface TestService : NSObject
@property SMAppServiceStatus status;
@property NSInteger changes;
@property BOOL fail;
@end

@implementation TestService
- (BOOL)registerAndReturnError:(NSError **)error {
    self.changes++;
    if (self.fail) {
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil];
        return NO;
    }
    self.status = SMAppServiceStatusEnabled;
    return YES;
}
- (BOOL)unregisterAndReturnError:(NSError **)error {
    self.changes++;
    self.status = SMAppServiceStatusNotRegistered;
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        TestService *fake = [TestService new];
        SMAppService *service = (id)fake;
        NSError *error = nil;
        NSCAssert(setLoginItem(service, NO, &error) && fake.changes == 0, @"disabled by default");
        NSCAssert(setLoginItem(service, YES, &error) && fake.status == SMAppServiceStatusEnabled, @"register");
        NSCAssert(setLoginItem(service, YES, &error) && fake.changes == 1, @"already enabled");
        fake.status = SMAppServiceStatusRequiresApproval;
        NSCAssert(setLoginItem(service, YES, &error) && fake.changes == 1, @"respect macOS approval");
        NSCAssert(setLoginItem(service, NO, &error) && fake.status == SMAppServiceStatusNotRegistered, @"unregister");
        fake.fail = YES;
        NSCAssert(!setLoginItem(service, YES, &error) && error && fake.status == SMAppServiceStatusNotRegistered,
                  @"propagate registration failures");
    }
    return 0;
}
