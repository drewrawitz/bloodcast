#import "SystemPanes.h"

@implementation SystemPane {
    NSString *_name, *_keywords;
}

- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol route:(NSString *)route terms:(NSString *)terms {
    if ((self = [super init])) {
        _title = title;
        _symbol = symbol;
        _url = [NSURL URLWithString:[@"x-apple.systempreferences:com.apple." stringByAppendingString:route]];
        _name = title.lowercaseString;
        _keywords = [@" " stringByAppendingString:terms];
    }
    return self;
}

+ (NSArray<SystemPane *> *)all {
    static NSArray *panes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Only fixed macOS routes are opened. User input is never part of a URL.
        SystemPane *(^pane)(NSString *, NSString *, NSString *, NSString *) =
            ^(NSString *title, NSString *symbol, NSString *route, NSString *terms) {
                return [[SystemPane alloc] initWithTitle:title symbol:symbol route:route terms:terms];
            };
        panes = @[
            pane(@"About This Mac", @"info.circle", @"SystemProfiler.AboutExtension", @"macos version hardware serial"),
            pane(@"Accessibility", @"accessibility", @"Accessibility-Settings.extension", @"voiceover zoom motion contrast"),
            pane(@"AirDrop & Handoff", @"airplayaudio", @"AirDrop-Handoff-Settings.extension", @"continuity airplay"),
            pane(@"Apple Account", @"person.crop.circle", @"systempreferences.AppleIDSettings", @"icloud apple id"),
            pane(@"Apple Intelligence & Siri", @"waveform", @"Siri-Settings.extension", @"assistant"),
            pane(@"Appearance", @"circle.lefthalf.filled", @"Appearance-Settings.extension", @"dark light mode accent color"),
            pane(@"Battery", @"battery.75percent", @"Battery-Settings.extension", @"energy power charging"),
            pane(@"Bluetooth", @"antenna.radiowaves.left.and.right", @"BluetoothSettings", @"pair devices airpods"),
            pane(@"Control Center", @"switch.2", @"ControlCenter-Settings.extension", @"menu bar"),
            pane(@"Date & Time", @"clock", @"Date-Time-Settings.extension", @"clock timezone zone"),
            pane(@"Desktop & Dock", @"dock.rectangle", @"Desktop-Settings.extension", @"mission control stage manager hot corners windows"),
            pane(@"Displays", @"display", @"Displays-Settings.extension", @"monitor brightness resolution external screen"),
            pane(@"Focus", @"moon", @"Focus-Settings.extension", @"do not disturb dnd"),
            pane(@"General", @"gearshape", @"systempreferences.GeneralSettings", @""),
            pane(@"Internet Accounts", @"at", @"Internet-Accounts-Settings.extension", @"email mail calendars"),
            pane(@"Keyboard", @"keyboard", @"Keyboard-Settings.extension", @"shortcuts dictation text replacement function keys"),
            pane(@"Language & Region", @"globe", @"Localization-Settings.extension", @"locale formats"),
            pane(@"Lock Screen", @"lock", @"Lock-Screen-Settings.extension", @"screensaver sleep password"),
            pane(@"Login Items & Extensions", @"arrow.right.circle", @"LoginItems-Settings.extension", @"startup launch background apps"),
            pane(@"Mouse", @"computermouse", @"Mouse-Settings.extension", @"scroll tracking"),
            pane(@"Network", @"network", @"Network-Settings.extension", @"vpn ethernet dns firewall proxy"),
            pane(@"Notifications", @"bell", @"Notifications-Settings.extension", @"alerts badges banners"),
            pane(@"Printers & Scanners", @"printer", @"Print-Scan-Settings.extension", @"print scan"),
            pane(@"Privacy & Security", @"hand.raised", @"settings.PrivacySecurity.extension", @"permissions filevault"),
            pane(@"Screen Time", @"hourglass", @"Screen-Time-Settings.extension", @"limits"),
            pane(@"Sharing", @"square.and.arrow.up", @"Sharing-Settings.extension", @"remote login ssh file sharing"),
            pane(@"Software Update", @"arrow.triangle.2.circlepath", @"Software-Update-Settings.extension", @"macos updates upgrade"),
            pane(@"Sound", @"speaker.wave.2", @"Sound-Settings.extension", @"volume audio devices input output"),
            pane(@"Spotlight", @"magnifyingglass", @"Spotlight-Settings.extension", @"index search"),
            pane(@"Storage", @"internaldrive", @"settings.Storage", @"disk space"),
            pane(@"Time Machine", @"clock.arrow.circlepath", @"Time-Machine-Settings.extension", @"backups"),
            pane(@"Touch ID & Password", @"touchid", @"Touch-ID-Settings.extension", @"fingerprint"),
            pane(@"Trackpad", @"rectangle", @"Trackpad-Settings.extension", @"gestures scrolling"),
            pane(@"Users & Groups", @"person.2", @"Users-Groups-Settings.extension", @"accounts guest"),
            pane(@"Wallpaper", @"photo", @"Wallpaper-Settings.extension", @"background picture"),
            pane(@"Wi-Fi", @"wifi", @"wifi-settings-extension", @"wifi wi fi wireless internet hotspot"),
            pane(@"Accessibility Permissions", @"hand.raised", @"preference.security?Privacy_Accessibility", @"privacy accessibility access"),
            pane(@"Camera Permissions", @"camera", @"preference.security?Privacy_Camera", @"privacy"),
            pane(@"Full Disk Access", @"internaldrive", @"preference.security?Privacy_AllFiles", @"privacy permissions"),
            pane(@"Input Monitoring", @"keyboard", @"preference.security?Privacy_ListenEvent", @"privacy permissions"),
            pane(@"Location Services", @"location", @"preference.security?Privacy_LocationServices", @"privacy permissions"),
            pane(@"Microphone Permissions", @"mic", @"preference.security?Privacy_Microphone", @"privacy mic"),
            pane(@"Screen Recording", @"record.circle", @"preference.security?Privacy_ScreenCapture", @"privacy screen capture permissions")
        ];
    });
    return panes;
}

// A scoped search can browse the full list. Keep short app searches uncluttered.
- (NSUInteger)scoreForQuery:(NSString *)query {
    BOOL scoped = NO;
    if ([query isEqual:@"settings"] || [query isEqual:@"system settings"]) return 1;
    for (NSString *prefix in @[@"settings ", @"system settings "]) {
        if ([query hasPrefix:prefix]) {
            query = [query substringFromIndex:prefix.length];
            scoped = YES;
            break;
        }
    }
    if ([query hasSuffix:@" settings"]) {
        query = [query substringToIndex:query.length - 9];
        scoped = YES;
    }
    if (!scoped && query.length < 3) return 0;
    if ([_name isEqual:query]) return 990;
    if ([_name hasPrefix:query]) return 790;
    NSUInteger score = 590;
    for (NSString *term in [query componentsSeparatedByString:@" "]) {
        if (!term.length) continue;
        NSString *word = [@" " stringByAppendingString:term];
        if ([_name hasPrefix:term] || [_name containsString:word]) continue;
        if (![_keywords containsString:word]) return 0;
        score = 390;
    }
    return score;
}
@end
