#import <ServiceManagement/ServiceManagement.h>

// A denied login item stays registered. macOS owns the approval decision.
static inline BOOL loginItemRegistered(SMAppService *service) {
    SMAppServiceStatus status = service.status;
    return status == SMAppServiceStatusEnabled || status == SMAppServiceStatusRequiresApproval;
}

static inline BOOL setLoginItem(SMAppService *service, BOOL enabled, NSError **error) {
    if (loginItemRegistered(service) == enabled) return YES;
    return enabled ? [service registerAndReturnError:error] : [service unregisterAndReturnError:error];
}
