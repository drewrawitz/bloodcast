#import "AppConfig.h"

@interface AppConfig ()
@property NSURL *file;
@property NSDictionary *document, *localDocument;
@property NSURL *localFile;
@end

@implementation AppConfig
- (instancetype)init {
    NSString *root = NSProcessInfo.processInfo.environment[@"XDG_CONFIG_HOME"];
    if (!root.isAbsolutePath) root = [NSHomeDirectory() stringByAppendingPathComponent:@".config"];
    return [self initWithFile:[NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"bloodcast/config.json"]]];
}

- (instancetype)initWithFile:(NSURL *)file {
    if ((self = [super init])) {
        _file = file;
        _localFile = [file.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"private.json"];
        [self reload];
    }
    return self;
}

+ (NSString *)identifierForURL:(NSURL *)url {
    NSString *bundleID = [NSBundle bundleWithURL:url].bundleIdentifier;
    return bundleID.length ? bundleID : url.lastPathComponent;
}

- (BOOL)isHidden:(NSString *)identifier {
    return identifier && [self.document[@"apps"][identifier][@"hidden"] boolValue];
}

- (NSArray<NSString *> *)aliasesFor:(NSString *)identifier {
    return identifier ? self.document[@"apps"][identifier][@"aliases"] ?: @[] : @[];
}

- (Shortcut *)shortcutFor:(ShortcutAction)action {
    return [Shortcut parse:self.document[[Shortcut configKeyFor:action]]] ?: [Shortcut defaultFor:action];
}

- (NSArray<NSString *> *)configuredApps { return [self.document[@"apps"] allKeys]; }

- (BOOL)launchAtLogin {
    return [self.document[@"launchAtLogin"] boolValue];
}

- (BOOL)saveLaunchAtLogin:(BOOL)enabled error:(NSError **)error {
    return [self saveValue:@(enabled) key:@"launchAtLogin" identifier:nil error:error];
}

- (BOOL)showLauncherOnStartup {
    return [self.document[@"showLauncherOnStartup"] ?: @YES boolValue];
}

- (BOOL)saveShortcut:(Shortcut *)shortcut forAction:(ShortcutAction)action error:(NSError **)error {
    if (![self readDocument:error]) return NO;
    for (ShortcutAction other = 0; other < ShortcutCount; other++) {
        if (other != action && [[self shortcutFor:other].name isEqual:shortcut.name]) {
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"%@ is assigned to %@.", shortcut.label, [Shortcut titleFor:other]]
            }];
            return NO;
        }
    }
    NSMutableDictionary *json = self.document.mutableCopy;
    json[[Shortcut configKeyFor:action]] = shortcut.name;
    return [self writeDocument:json error:error];
}

- (BOOL)saveShowLauncherOnStartup:(BOOL)show error:(NSError **)error {
    return [self saveValue:@(show) key:@"showLauncherOnStartup" identifier:nil error:error];
}

- (BOOL)clipboardHistoryEnabled {
    return [self.document[@"clipboardHistoryEnabled"] boolValue];
}

- (BOOL)saveClipboardHistoryEnabled:(BOOL)enabled error:(NSError **)error {
    return [self saveValue:@(enabled) key:@"clipboardHistoryEnabled" identifier:nil error:error];
}

- (BOOL)snippetsEnabled { return [self.document[@"snippetsEnabled"] boolValue]; }

- (BOOL)saveSnippetsEnabled:(BOOL)enabled error:(NSError **)error {
    return [self saveValue:@(enabled) key:@"snippetsEnabled" identifier:nil error:error];
}

- (BOOL)isPrivateSnippet:(NSString *)trigger { return self.localDocument[@"snippets"][trigger] != nil; }

- (NSDictionary *)snippets {
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:self.document[@"snippets"]];
    [all addEntriesFromDictionary:self.localDocument[@"snippets"] ?: @{}];
    return all;
}

static BOOL invalidSnippet(NSError **error, NSString *message) {
    *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPropertyListReadCorruptError
                            userInfo:@{NSLocalizedDescriptionKey: message}];
    return NO;
}

static BOOL validateSnippets(NSDictionary *shared, NSDictionary *local, NSError **error) {
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSDictionary *doc in @[shared, local]) {
        NSDictionary *entries = doc[@"snippets"];
        if (entries && ![entries isKindOfClass:NSDictionary.class])
            return invalidSnippet(error, @"Snippets must be a dictionary of triggers and replacements.");
        for (NSString *key in entries) {
            if ([key rangeOfString:@"^:[a-zA-Z0-9_-]+\\z" options:NSRegularExpressionSearch].location == NSNotFound)
                return invalidSnippet(error, @"Start with : followed by letters, numbers, underscores or hyphens.");
            if (![entries[key] isKindOfClass:NSString.class] || ![entries[key] length])
                return invalidSnippet(error, @"Enter replacement text.");
            [keys addObject:key];
        }
    }
    [keys sortUsingSelector:@selector(compare:)];
    for (NSUInteger i = 1; i < keys.count; i++)
        if ([keys[i] hasPrefix:keys[i - 1]])
            return invalidSnippet(error, @"Triggers must be unique. One trigger cannot start with another.");
    return YES;
}

- (BOOL)saveSnippet:(NSString *)trigger replacement:(NSString *)text private:(BOOL)local
          replacing:(NSString *)old error:(NSError **)error {
    if (![self readDocument:error]) return NO;
    if (old && !(local ? self.localDocument : self.document)[@"snippets"][old])
        return invalidSnippet(error, @"This snippet has changed. Reopen Settings and try again.");
    NSMutableDictionary *doc = (local ? self.localDocument : self.document).mutableCopy;
    NSMutableDictionary *entries = [doc[@"snippets"] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (old) [entries removeObjectForKey:old];
    if (entries[trigger]) return invalidSnippet(error, @"That trigger is already in use.");
    entries[trigger] = text;
    doc[@"snippets"] = entries;
    if (!validateSnippets(local ? self.document : doc, local ? doc : self.localDocument, error)) return NO;
    if (!local) return [self writeDocument:doc error:error];
    if (![self writeJSON:doc file:self.localFile error:error]) return NO;
    self.localDocument = doc;
    return YES;
}

static BOOL validDocument(id json) {
    if (![json isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in @[@"snippetsEnabled", @"clipboardHistoryEnabled", @"showLauncherOnStartup", @"launchAtLogin"]) {
        id value = json[key];
        if (value && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()) return NO;
    }
    for (ShortcutAction action = 0; action < ShortcutCount; action++) {
        id name = json[[Shortcut configKeyFor:action]];
        if (name && ![Shortcut parse:name]) return NO;
    }
    NSDictionary *apps = json[@"apps"];
    if (apps && ![apps isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in apps) {
        NSDictionary *app = apps[key];
        if (![app isKindOfClass:NSDictionary.class]) return NO;
        if (app[@"hidden"] && CFGetTypeID((__bridge CFTypeRef)app[@"hidden"]) != CFBooleanGetTypeID()) return NO;
        NSArray *aliases = app[@"aliases"];
        if (aliases && ![aliases isKindOfClass:NSArray.class]) return NO;
        for (id alias in aliases) if (![alias isKindOfClass:NSString.class]) return NO;
    }
    return YES;
}

// Retain the last good configuration while a dotfiles sync or edit is in progress.
static NSDictionary *readJSON(NSURL *file, NSError **error) {
    NSData *bytes = [NSData dataWithContentsOfURL:file options:0 error:error];
    if (bytes) return [NSJSONSerialization JSONObjectWithData:bytes options:0 error:error];
    if (![(*error).domain isEqual:NSCocoaErrorDomain] || (*error).code != NSFileReadNoSuchFileError) return nil;
    *error = nil;
    return @{};
}

- (BOOL)readDocument:(NSError **)error {
    NSDictionary *json = readJSON(self.file, error);
    if (!json) return NO;
    NSDictionary *local = readJSON(self.localFile, error);
    if (!local) return NO;
    if (![local isKindOfClass:NSDictionary.class])
        return invalidSnippet(error, @"Expected an object in private.json.");
    if (!validDocument(json)) {
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPropertyListReadCorruptError userInfo:@{
            NSLocalizedDescriptionKey: @"Check shortcut names (for example cmd+space), the startup and clipboard booleans, and app aliases and visibility."
        }];
        return NO;
    }
    if (!validateSnippets(json, local, error)) return NO;
    self.localDocument = local;
    self.document = json;
    return YES;
}

- (void)reload {
    NSError *error = nil;
    if (![self readDocument:&error]) NSLog(@"Bloodcast config: %@", error.localizedDescription);
}

// Import once. A synced value always wins over a local preference.
- (BOOL)importPreferences:(NSUserDefaults *)defaults error:(NSError **)error {
    if (![self readDocument:error]) return NO;
    NSMutableDictionary *json = self.document.mutableCopy;
    NSDictionary *old = [defaults dictionaryForKey:@"LauncherShortcut"];
    if (!json[@"launcherShortcut"]) {
        Shortcut *shortcut = [Shortcut key:[old[@"code"] unsignedIntValue] modifiers:[old[@"mods"] unsignedIntValue]];
        json[@"launcherShortcut"] = shortcut.name ?: @"cmd+space";
    }
    for (ShortcutAction action = FirstThird; action < ShortcutCount; action++) {
        NSString *key = [Shortcut configKeyFor:action];
        if (!json[key]) json[key] = [Shortcut defaultFor:action].name;
    }
    if (!json[@"launchAtLogin"]) json[@"launchAtLogin"] = @NO;
    if (!json[@"showLauncherOnStartup"]) json[@"showLauncherOnStartup"] = [defaults boolForKey:@"StartHidden"] ? @NO : @YES;
    if (!json[@"clipboardHistoryEnabled"]) json[@"clipboardHistoryEnabled"] = @NO;
    if (![json isEqual:self.document] && ![self writeDocument:json error:error]) return NO;
    if (old) [defaults removeObjectForKey:@"LauncherShortcut"];
    if ([defaults objectForKey:@"StartHidden"]) [defaults removeObjectForKey:@"StartHidden"];
    return YES;
}

// Merge only the changed field with the latest file, preserving unknown keys and other machines' apps.
- (BOOL)saveValue:(id)value key:(NSString *)key identifier:(NSString *)identifier error:(NSError **)error {
    if (![self readDocument:error]) return NO;
    NSMutableDictionary *json = self.document.mutableCopy;
    NSMutableDictionary *apps = [json[@"apps"] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (identifier) {
        NSMutableDictionary *app = [apps[identifier] mutableCopy] ?: [NSMutableDictionary dictionary];
        app[key] = value;
        apps[identifier] = app.count ? app : nil;
    } else if (key) {
        json[key] = value;
    }
    json[@"apps"] = apps;
    return [self writeDocument:json error:error];
}

- (BOOL)writeDocument:(NSDictionary *)json error:(NSError **)error {
    if (![self writeJSON:json file:self.file error:error]) return NO;
    self.document = json;
    return YES;
}

- (BOOL)writeJSON:(NSDictionary *)json file:(NSURL *)file error:(NSError **)error {
    NSMutableData *data = [[NSJSONSerialization dataWithJSONObject:json
        options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys | NSJSONWritingWithoutEscapingSlashes
        error:error] mutableCopy];
    if (!data) return NO;
    [data appendBytes:"\n" length:1];
    NSFileManager *fs = NSFileManager.defaultManager;
    if (![fs createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES
                       attributes:nil error:error]) return NO;
    // An atomic replacement at a symlink would sever the link to the dotfiles checkout.
    NSURL *target = file.URLByResolvingSymlinksInPath;
    if ([fs destinationOfSymbolicLinkAtPath:target.path error:nil]) {
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:@{
            NSLocalizedDescriptionKey: @"The configuration symlink could not be resolved. Check its destination."
        }];
        return NO;
    }
    if ([file isEqual:self.localFile]) {
        // Set owner-only permissions before making any private data visible.
        NSURL *temp = [target.URLByDeletingLastPathComponent URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        if (![fs createFileAtPath:temp.path contents:nil attributes:@{NSFilePosixPermissions: @0600}]) {
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteNoPermissionError
                                    userInfo:@{NSURLErrorKey: file}];
            return NO;
        }
        if ([data writeToURL:temp options:0 error:error]) {
            if (rename(temp.fileSystemRepresentation, target.fileSystemRepresentation) == 0) return YES;
            *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        }
        [fs removeItemAtURL:temp error:nil];
        return NO;
    }
    return [data writeToURL:target options:NSDataWritingAtomic error:error];
}

- (void)report:(NSError *)error {
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Couldn’t update Bloodcast configuration";
    alert.informativeText = [NSString stringWithFormat:@"%@\n\n%@", error.localizedDescription, self.file.path];
    [NSApp activate];
    [alert runModal];
}

- (void)update:(id)value key:(NSString *)key identifier:(NSString *)identifier message:(NSString *)message {
    NSError *error = nil;
    if (![self saveValue:value key:key identifier:identifier error:&error]) [self report:error];
    else if (self.changed) self.changed(message);
}

+ (NSArray<NSString *> *)parseAliases:(NSString *)input {
    NSMutableArray *aliases = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *part in [input componentsSeparatedByString:@","]) {
        NSString *alias = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!alias.length || [seen containsObject:alias.lowercaseString]) continue;
        [aliases addObject:alias];
        [seen addObject:alias.lowercaseString];
    }
    return aliases;
}

- (void)editAliases:(NSMenuItem *)item {
    NSURL *url = item.representedObject;
    [self editAliasesFor:[AppConfig identifierForURL:url] url:url];
}

- (void)editAliasesFor:(NSString *)identifier url:(NSURL *)url {
    NSError *error = nil;
    if (![self readDocument:&error]) { [self report:error]; return; }
    NSAlert *alert = [NSAlert new];
    if (url) alert.icon = [NSWorkspace.sharedWorkspace iconForFile:url.path];
    alert.messageText = [@"Aliases for " stringByAppendingString:url.lastPathComponent.stringByDeletingPathExtension ?: identifier];
    alert.informativeText = @"Separate aliases with commas. Leave blank to remove them.";
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 330, 26)];
    field.placeholderString = @"mail, email";
    field.stringValue = [[self aliasesFor:identifier] componentsJoinedByString:@", "];
    field.usesSingleLineMode = YES;
    [field setAccessibilityLabel:@"Application aliases"];
    alert.accessoryView = field;
    [alert addButtonWithTitle:@"Save"];
    [alert addButtonWithTitle:@"Cancel"];
    alert.window.initialFirstResponder = field;
    [NSApp activate];
    if ([alert runModal] != NSAlertFirstButtonReturn) return;
    NSArray *aliases = [AppConfig parseAliases:field.stringValue];
    [self update:aliases.count ? aliases : nil key:@"aliases" identifier:identifier
         message:aliases.count ? @"Aliases saved" : @"Aliases removed"];
}

- (void)hide:(NSMenuItem *)item {
    [self setHidden:YES forApp:item.representedObject];
}

- (void)restore:(NSMenuItem *)item {
    [self setHidden:NO forApp:item.representedObject];
}

- (void)setHidden:(BOOL)hidden forApp:(NSString *)identifier {
    [self update:hidden ? @YES : nil key:@"hidden" identifier:identifier
         message:hidden ? @"Hidden from search" : @"Restored to search"];
}

- (void)reveal:(id)sender {
    NSError *error = nil;
    if (![NSFileManager.defaultManager fileExistsAtPath:self.file.path] &&
        ![self saveValue:nil key:nil identifier:nil error:&error]) {
        [self report:error];
        return;
    }
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[self.file]];
}

- (void)addItem:(NSString *)title menu:(NSMenu *)menu action:(SEL)action object:(id)object {
    NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:@""];
    item.target = self;
    item.representedObject = object;
}

- (NSMenu *)menuForURL:(NSURL *)url {
    NSMenu *menu = [NSMenu new];
    if (url) {
        [self addItem:@"Edit Aliases…" menu:menu action:@selector(editAliases:) object:url];
        [self addItem:@"Hide from Search" menu:menu action:@selector(hide:) object:[AppConfig identifierForURL:url]];
        [menu addItem:NSMenuItem.separatorItem];
    }
    NSMenu *hidden = [NSMenu new];
    for (NSString *identifier in [[self.document[@"apps"] allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        if (![self isHidden:identifier]) continue;
        NSURL *app = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:identifier];
        [self addItem:app.lastPathComponent.stringByDeletingPathExtension ?: identifier
                 menu:hidden action:@selector(restore:) object:identifier];
    }
    if (hidden.numberOfItems)
        [menu addItemWithTitle:@"Restore Hidden App" action:nil keyEquivalent:@""].submenu = hidden;
    [self addItem:@"Reveal Configuration in Finder" menu:menu action:@selector(reveal:) object:nil];
    return menu;
}

@end
