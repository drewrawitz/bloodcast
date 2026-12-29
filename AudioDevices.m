#import "AudioDevices.h"
#import <CoreAudio/CoreAudio.h>

@implementation AudioDevice
- (BOOL)matches:(NSString *)query {
    NSString *kind = self.input ? @"input microphone" : @"output";
    for (NSString *term in [query componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]) {
        if (term.length && ![self.name localizedStandardContainsString:term] &&
            ![kind localizedStandardContainsString:term]) return NO;
    }
    return YES;
}
@end

static const AudioObjectID systemObject = kAudioObjectSystemObject;

static AudioObjectPropertyAddress property(AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    return (AudioObjectPropertyAddress){selector, scope, kAudioObjectPropertyElementMain};
}

static UInt32 number(AudioObjectID obj, AudioObjectPropertyAddress key) {
    UInt32 result = 0, size = sizeof(result);
    return AudioObjectGetPropertyData(obj, &key, 0, NULL, &size, &result) == noErr ? result : 0;
}

static NSString *stringValue(AudioObjectID obj, AudioObjectPropertySelector selector) {
    AudioObjectPropertyAddress key = property(selector, kAudioObjectPropertyScopeGlobal);
    CFStringRef value = NULL;
    UInt32 size = sizeof(value);
    if (AudioObjectGetPropertyData(obj, &key, 0, NULL, &size, &value)) return nil;
    return CFBridgingRelease(value);
}

static AudioObjectPropertyAddress defaultKey(BOOL input) {
    return property(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
                    kAudioObjectPropertyScopeGlobal);
}

static BOOL eligible(AudioDeviceID device, BOOL input) {
    AudioObjectPropertyScope scope = input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput;
    return number(device, property(kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal)) &&
           !number(device, property(kAudioDevicePropertyIsHidden, kAudioObjectPropertyScopeGlobal)) &&
           number(device, property(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope));
}

@implementation AudioDevices
+ (NSArray<AudioDevice *> *)available {
    AudioObjectPropertyAddress key = property(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal);
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(systemObject, &key, 0, NULL, &size)) return nil;
    if (!size) return @[];
    NSMutableData *data = [NSMutableData dataWithLength:size];
    AudioDeviceID *ids = data.mutableBytes;
    if (AudioObjectGetPropertyData(systemObject, &key, 0, NULL, &size, ids)) return nil;
    NSMutableArray *devices = [NSMutableArray array];
    for (NSNumber *direction in @[@NO, @YES]) {
        BOOL input = direction.boolValue;
        AudioDeviceID current = number(systemObject, defaultKey(input));
        for (NSUInteger i = 0; i < size / sizeof(*ids); i++) {
            if (!eligible(ids[i], input)) continue;
            AudioDevice *device = [AudioDevice new];
            device.name = stringValue(ids[i], kAudioObjectPropertyName);
            device.uid = stringValue(ids[i], kAudioDevicePropertyDeviceUID);
            device.input = input;
            device.current = current == ids[i];
            if (device.name.length && device.uid.length) [devices addObject:device];
        }
    }
    return [devices sortedArrayUsingComparator:^NSComparisonResult(AudioDevice *a, AudioDevice *b) {
        if (a.input != b.input) return a.input ? NSOrderedDescending : NSOrderedAscending;
        if (a.current != b.current) return a.current ? NSOrderedAscending : NSOrderedDescending;
        return [a.name localizedStandardCompare:b.name];
    }];
}

+ (BOOL)selectDevice:(AudioDevice *)device {
    // Resolve the stable UID again. The device may have disconnected since the scan.
    AudioObjectPropertyAddress translate = property(kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal);
    CFStringRef uid = (__bridge CFStringRef)device.uid;
    AudioDeviceID target = kAudioObjectUnknown;
    UInt32 size = sizeof(target);
    if (!uid || AudioObjectGetPropertyData(systemObject, &translate, sizeof(uid), &uid, &size, &target) ||
        target == kAudioObjectUnknown || !eligible(target, device.input)) return NO;
    AudioObjectPropertyAddress key = defaultKey(device.input);
    if (number(systemObject, key) == target) return YES;
    if (AudioObjectSetPropertyData(systemObject, &key, 0, NULL, sizeof(target), &target)) return NO;
    // The HAL applies default changes asynchronously.
    for (int i = 0; i < 20; i++) {
        [NSThread sleepForTimeInterval:0.05];
        if (number(systemObject, key) == target) return YES;
    }
    return NO;
}
@end
