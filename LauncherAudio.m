#import "Launcher.h"

@implementation Launcher (Audio)
- (Entry *)audioEntry:(NSString *)title direction:(NSString *)direction {
    __weak Launcher *owner = self;
    BOOL input = [direction isEqual:@"input"];
    Entry *item = entry(title, input ? @"Switch microphone" : direction.length ? @"Switch speakers" : @"Input and output",
                        input ? @"mic" : direction.length ? @"speaker.wave.2" : @"headphones", ^{
        owner.audioDirection = direction;
        [owner showPage:LauncherAudio];
    });
    item.keepOpen = YES;
    if (input) item.key = @"audio input microphone mic";
    else if (direction.length) item.key = @"audio output speakers headphones";
    return item;
}

- (void)leaveAudio {
    self.audioRequest = nil;
    self.devices = nil;
    self.loadingAudio = NO;
    self.audioDirection = nil;
}

- (void)loadAudio {
    NSObject *request = [NSObject new];
    self.audioRequest = request;
    self.loadingAudio = YES;
    self.devices = nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *devices = AudioDevices.available;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.audioRequest != request) return;
            self.devices = devices;
            self.loadingAudio = NO;
            [self refresh];
        });
    });
}

- (void)addAudioDevices:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    if (!self.audioRequest) [self loadAudio];
    self.footer.stringValue = self.audioDirection.length ?
        [@"Audio " stringByAppendingString:self.audioDirection.capitalizedString] : @"Audio Devices";
    self.search.placeholderString = @"Search audio devices";
    self.empty.stringValue = self.loadingAudio ? @"Finding audio devices…" : !self.devices ?
        @"Couldn’t read audio devices" : self.devices.count ? @"No matching devices" : @"No audio devices available";
    for (AudioDevice *device in self.devices) {
        NSString *kind = device.input ? @"Input" : @"Output";
        if (self.audioDirection.length && ![self.audioDirection isEqual:kind.lowercaseString]) continue;
        if (![device matches:query]) continue;
        NSString *detail = device.current ? [@"✓  Current " stringByAppendingString:kind] : kind;
        Entry *item = entry(device.name, detail, device.input ? @"mic" : @"speaker.wave.2", ^{
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                BOOL ok = [AudioDevices selectDevice:device];
                dispatch_async(dispatch_get_main_queue(), ^{
                    showToast([NSString stringWithFormat:@"%@ · %@", ok ? kind : @"Couldn’t switch device", device.name]);
                });
            });
        });
        item.device = device;
        [results addObject:item];
    }
}
@end
