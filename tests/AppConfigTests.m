#import "../AppConfig.h"
#import <Carbon/Carbon.h>

@interface AppConfig (Tests)
+ (NSArray<NSString *> *)parseAliases:(NSString *)input;
- (instancetype)initWithFile:(NSURL *)file;
- (BOOL)saveValue:(id)value key:(NSString *)key identifier:(NSString *)identifier error:(NSError **)error;
@end

int main(void) {
    @autoreleasepool {
        NSFileManager *fs = NSFileManager.defaultManager;
        NSURL *root = [fs.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSURL *config = [root URLByAppendingPathComponent:@"bloodcast/config.json"];
        NSString *mail = @"com.example.Mimestream";
        NSArray *aliases = @[@"mail", @"email"];
        NSCAssert([[AppConfig parseAliases:@"mail,  email ,Mail,,"] isEqual:aliases], @"alias normalization");
        NSCAssert([AppConfig parseAliases:@"   ,  "].count == 0, @"empty aliases should clear");
        NSError *error = nil;
        AppConfig *store = [[AppConfig alloc] initWithFile:config];
        NSCAssert(![fs fileExistsAtPath:config.path], @"startup should be read-only");
        NSString *suite = NSUUID.UUID.UUIDString;
        NSUserDefaults *legacy = [[NSUserDefaults alloc] initWithSuiteName:suite];
        [legacy setObject:@{@"code": @(kVK_ANSI_A), @"mods": @(optionKey | controlKey)} forKey:@"LauncherShortcut"];
        [legacy setBool:YES forKey:@"StartHidden"];
        NSCAssert([store importPreferences:legacy error:&error], @"%@", error);
        NSCAssert([[store shortcutFor:ShowLauncher].name isEqual:@"ctrl+opt+a"] && !store.showLauncherOnStartup, @"legacy import");
        Shortcut *clipboard = [store shortcutFor:ShowClipboard];
        NSCAssert(clipboard.code == kVK_ANSI_V && clipboard.modifiers == (shiftKey | cmdKey), @"default clipboard binding");
        NSDictionary *initial = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:config] options:0 error:&error];
        NSCAssert([initial[@"clipboardShortcut"] isEqual:@"shift+cmd+v"], @"missing clipboard shortcut in config");
        NSCAssert(![store saveShortcut:clipboard forAction:ShowLauncher error:&error], @"clipboard shortcut collision accepted");
        NSCAssert([store saveShortcut:[Shortcut parse:@"opt+v"] forAction:ShowClipboard error:&error], @"%@", error);
        NSCAssert(!store.clipboardHistoryEnabled, @"assigning a shortcut must not start capture");
        NSCAssert(![legacy objectForKey:@"StartHidden"] && ![legacy objectForKey:@"LauncherShortcut"], @"legacy cleanup");
        NSCAssert(!store.launchAtLogin, @"login must be opt-in");
        NSCAssert([store saveLaunchAtLogin:YES error:&error], @"%@", error);
        NSCAssert(!store.showLauncherOnStartup, @"login must not force opening the panel");
        Shortcut *custom = [Shortcut parse:@"cmd+shift+7"];
        NSCAssert([custom.label isEqual:@"⇧⌘ 7"], @"modifier order");
        NSCAssert([store saveShortcut:custom forAction:ShowLauncher error:&error], @"%@", error);
        NSCAssert([[store shortcutFor:CenterThird].label isEqual:@"⌃⌘ ↓"], @"default center");
        NSCAssert([store saveShortcut:[Shortcut parse:@"opt+up"] forAction:CenterThird error:&error], @"%@", error);
        NSCAssert(![store saveShortcut:[Shortcut parse:@"opt+up"] forAction:FirstThird error:&error], @"duplicate accepted");
        NSCAssert([store saveShowLauncherOnStartup:YES error:&error], @"%@", error);
        [legacy setBool:YES forKey:@"StartHidden"];
        [legacy setObject:@{@"code": @(kVK_Space), @"mods": @(cmdKey)} forKey:@"LauncherShortcut"];
        NSCAssert([store importPreferences:legacy error:&error], @"%@", error);
        [legacy removePersistentDomainForName:suite];
        for (NSString *name in @[@"space", @"shift+a", @"cmd+cmd+a", @"cmd+", @"ctrl+unknown"])
            NSCAssert(![Shortcut parse:name], @"invalid shortcut %@", name);
        NSCAssert([store saveValue:aliases key:@"aliases" identifier:mail error:&error], @"%@", error);
        AppConfig *reopened = [[AppConfig alloc] initWithFile:config];
        NSCAssert(reopened.launchAtLogin, @"login preference lost");
        NSCAssert(reopened.showLauncherOnStartup && [[reopened shortcutFor:ShowLauncher].name isEqual:@"shift+cmd+7"],
                  @"synced values must win and survive unrelated edits");
        NSCAssert([[reopened shortcutFor:CenterThird].name isEqual:@"opt+up"], @"window shortcut lost");
        NSCAssert([[reopened shortcutFor:ShowClipboard].name isEqual:@"opt+v"], @"clipboard shortcut lost");
        NSCAssert([[reopened shortcutFor:FirstThird].name isEqual:@"ctrl+cmd+left"], @"duplicate overwrote existing value");
        NSCAssert([[reopened aliasesFor:mail] isEqual:aliases], @"aliases did not persist");

        NSCAssert(!store.snippetsEnabled && !store.snippets.count, @"snippets default off");
        NSCAssert([store saveSnippet:@":hello" replacement:@"First\nSecond" private:NO replacing:nil error:&error], @"%@", error);
        NSCAssert([store saveSnippet:@":work" replacement:@"Local only" private:YES replacing:nil error:&error], @"%@", error);
        NSCAssert([store saveSnippetsEnabled:YES error:&error], @"%@", error);
        [reopened reload];
        NSCAssert(reopened.snippetsEnabled && [reopened.snippets[@":hello"] isEqual:@"First\nSecond"], @"shared snippet");
        NSCAssert([reopened isPrivateSnippet:@":work"] && [reopened.snippets[@":work"] isEqual:@"Local only"], @"private snippet");
        NSString *shared = [NSString stringWithContentsOfURL:config encoding:NSUTF8StringEncoding error:&error];
        NSCAssert(![shared containsString:@"Local only"] && ![shared containsString:@":work"], @"private snippet leaked");
        NSURL *local = [config.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"private.json"];
        NSCAssert([fs attributesOfItemAtPath:local.path error:&error].filePosixPermissions == 0600, @"private file permissions");
        for (NSString *bad in @[@"", @":", @"bad", @":with space", @":hello", @":hell", @":hello2", @":work"]) {
            NSCAssert(![store saveSnippet:bad replacement:@"test" private:NO replacing:nil error:&error], @"accepted %@", bad);
        }
        NSCAssert([store saveSnippet:@":hi" replacement:@"Updated" private:NO replacing:@":hello" error:&error], @"%@", error);
        NSCAssert([store saveSnippet:@":work" replacement:nil private:YES replacing:@":work" error:&error], @"%@", error);
        [reopened reload];
        NSCAssert(reopened.snippets.count == 1 && [reopened.snippets[@":hi"] isEqual:@"Updated"], @"rename or delete failed");

        NSURL *link = [root URLByAppendingPathComponent:@"symlink.json"];
        NSCAssert([fs createSymbolicLinkAtPath:link.path withDestinationPath:@"bloodcast/config.json" error:&error], @"%@", error);
        store = [[AppConfig alloc] initWithFile:link];
        NSDictionary *edited = @{@"apps": @{mail: @{@"aliases": aliases, @"extra": @YES}}, @"untouched": @1};
        NSData *contents = [NSJSONSerialization dataWithJSONObject:edited options:0 error:&error];
        NSCAssert([contents writeToURL:config options:NSDataWritingAtomic error:&error], @"%@", error);
        NSCAssert([store saveValue:@YES key:@"hidden" identifier:mail error:&error], @"%@", error);
        NSCAssert(!store.clipboardHistoryEnabled, @"missing preference defaults off");
        NSCAssert([store saveClipboardHistoryEnabled:YES error:&error], @"%@", error);
        AppConfig *restart = [[AppConfig alloc] initWithFile:link];
        NSCAssert(restart.clipboardHistoryEnabled && [restart isHidden:mail], @"lost preference on restart");
        NSCAssert([restart saveClipboardHistoryEnabled:NO error:&error], @"%@", error);
        [store reload];
        NSCAssert(!store.clipboardHistoryEnabled, @"disable did not persist");
        NSCAssert([fs destinationOfSymbolicLinkAtPath:link.path error:&error], @"symlink was lost");
        [reopened reload];
        NSCAssert([reopened isHidden:mail], @"target not updated");
        NSCAssert([store saveValue:nil key:@"hidden" identifier:mail error:&error], @"%@", error);
        NSDictionary *actual = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:config] options:0 error:&error];
        NSMutableDictionary *expected = edited.mutableCopy;
        expected[@"clipboardHistoryEnabled"] = @NO;
        NSCAssert([actual isEqual:expected], @"unrelated edits lost");
        for (NSString *invalid in @[@"{", @"{\"launchAtLogin\":1}", @"{\"launcherShortcut\":\"shift+space\"}", @"{\"showLauncherOnStartup\":1}", @"{\"clipboardHistoryEnabled\":1}", @"{\"clipboardHistoryEnabled\":\"true\"}", @"[]", @"{\"apps\":{\"bad\":{\"aliases\":[false]}}}"]) {
            NSCAssert([invalid writeToURL:config atomically:YES encoding:NSUTF8StringEncoding error:&error], @"%@", error);
            NSCAssert(![store saveValue:@YES key:@"hidden" identifier:mail error:&error], @"invalid config was overwritten");
            NSCAssert([[store aliasesFor:mail] isEqual:aliases], @"last good config unavailable");
            NSCAssert([[NSString stringWithContentsOfURL:config encoding:NSUTF8StringEncoding error:nil] isEqual:invalid],
                      @"invalid file not preserved");
        }
        NSCAssert([fs removeItemAtURL:root error:&error], @"%@", error);
    }
    return 0;
}
