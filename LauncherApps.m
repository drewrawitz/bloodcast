#import "Launcher.h"

NSArray<Entry *> *applications(void) {
    NSFileManager *fs = NSFileManager.defaultManager;
    NSMutableDictionary *apps = [NSMutableDictionary dictionary];
    for (NSString *root in AppIndex.roots) {
        NSURL *dir = [NSURL fileURLWithPath:root.stringByExpandingTildeInPath];
        NSDirectoryEnumerator *files = [fs enumeratorAtURL:dir includingPropertiesForKeys:nil
            options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants
            errorHandler:nil];
        for (NSURL *url in files) {
            if (files.level > 2) { [files skipDescendants]; continue; }
            if (![url.pathExtension.lowercaseString isEqual:@"app"]) continue;
            if ([root hasSuffix:@"CoreServices"] && ![url.lastPathComponent isEqual:@"Finder.app"]) continue;
            NSString *name = [fs displayNameAtPath:url.path];
            if ([name hasSuffix:@".app"]) name = name.stringByDeletingPathExtension;
            if (apps[name] || [name isEqual:@"Bloodcast"]) continue;
            Entry *e = entry(name, @"Application", nil, nil);
            e.url = url;
            e.appID = [AppConfig identifierForURL:url];
            apps[name] = e;
        }
    }
    return [apps.allValues sortedArrayUsingComparator:^NSComparisonResult(Entry *a, Entry *b) {
        return [a.title localizedStandardCompare:b.title];
    }];
}

@implementation Launcher (Apps)
- (void)observeApplications {
    NSNotificationCenter *center = NSWorkspace.sharedWorkspace.notificationCenter;
    for (NSString *name in @[NSWorkspaceDidLaunchApplicationNotification, NSWorkspaceDidTerminateApplicationNotification,
                              NSWorkspaceDidHideApplicationNotification, NSWorkspaceDidUnhideApplicationNotification])
        [center addObserver:self selector:@selector(runningChanged:) name:name object:nil];
}

- (void)runningChanged:(NSNotification *)note {
    [self syncRunningApps];
    if (!self.panel.visible) return;
    if (self.page == LauncherRunning) [self refreshKeepingSelection];
    else if (self.page == LauncherHome && self.emoji.hidden && !self.portRequest && !self.audioRequest && !self.fileTerm)
        [self.table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, self.rows.count)]
                             columnIndexes:[NSIndexSet indexSetWithIndex:0]];
}

- (void)syncRunningApps {
    NSMutableDictionary *byPath = [NSMutableDictionary dictionary];
    NSMutableArray *running = [NSMutableArray array];
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        if (app.activationPolicy != NSApplicationActivationPolicyRegular || !app.bundleURL ||
            app.terminated || app.processIdentifier == getpid()) continue;
        byPath[app.bundleURL.path] = app;
        Entry *item = entry(app.localizedName ?: app.bundleURL.lastPathComponent,
                            app.hidden ? @"Hidden" : @"Running", nil, nil);
        item.running = app;
        item.appID = [AppConfig identifierForURL:app.bundleURL];
        item.url = app.bundleURL;
        [running addObject:item];
    }
    for (Entry *app in self.apps) app.running = byPath[app.url.path];
    self.runningApps = [running sortedArrayUsingComparator:^NSComparisonResult(Entry *a, Entry *b) {
        return [a.title localizedStandardCompare:b.title];
    }];
}

- (void)toggleHidden:(NSMenuItem *)sender {
    NSRunningApplication *app = sender.representedObject;
    [self.panel orderOut:nil];
    if (app.terminated || !(app.hidden ? [app unhide] : [app hide])) showToast(@"Couldn’t change app visibility");
}

// Observe the selected instance only. A cancelled save dialog must never
// launch a second copy, and a relaunch by another process needs no action.
- (void)quitApp:(NSMenuItem *)sender {
    NSRunningApplication *app = sender.representedObject;
    BOOL force = sender.action == @selector(forceQuit:);
    BOOL restart = sender.action == @selector(restartApp:);
    [self.panel orderOut:nil];
    if (force) {
        NSAlert *dialog = [NSAlert new];
        dialog.messageText = [NSString stringWithFormat:@"Force quit %@?", app.localizedName];
        dialog.informativeText = @"Unsaved changes may be lost.";
        [dialog addButtonWithTitle:@"Cancel"].keyEquivalent = @"\r";
        [dialog addButtonWithTitle:@"Force Quit"].hasDestructiveAction = YES;
        [NSApp activate];
        if ([dialog runModal] != NSAlertSecondButtonReturn) return;
    }
    NSURL *url = app.bundleURL;
    if (app.terminated || !url || !(force ? [app forceTerminate] : [app terminate])) {
        showToast(@"Couldn’t quit the selected app");
        return;
    }
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:15];
    [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:YES block:^(NSTimer *timer) {
        if (!app.terminated && deadline.timeIntervalSinceNow > 0) return;
        [timer invalidate];
        if (!app.terminated) { showToast(@"App still running"); return; }
        if (!restart) return;
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        for (NSRunningApplication *current in workspace.runningApplications)
            if (!current.terminated && [current.bundleURL isEqual:url]) return;
        [workspace openApplicationAtURL:url configuration:[NSWorkspaceOpenConfiguration configuration]
            completionHandler:^(__unused NSRunningApplication *opened, NSError *error) {
                if (error) dispatch_async(dispatch_get_main_queue(), ^{ showToast(@"Couldn’t restart app"); });
            }];
    }];
}

- (void)forceQuit:(NSMenuItem *)item { [self quitApp:item]; }
- (void)restartApp:(NSMenuItem *)item { [self quitApp:item]; }

- (void)explainRank:(NSMenuItem *)sender {
    Entry *item = sender.representedObject;
    NSString *reason;
    if (item.score == UINT64_MAX) reason = @"Exact alias";
    else if (item.score == UINT64_MAX - 1) reason = @"Exact application name";
    else if (item.score == 900) reason = @"Preferred application for this abbreviation";
    else reason = [NSString stringWithFormat:@"Match score %llu  +  launch history %llu  =  %llu",
                   item.baseScore, item.score - item.baseScore, item.score];
    [self.panel orderOut:nil];
    alert([@"Why " stringByAppendingString:item.title],
          [NSString stringWithFormat:@"Matched %@\n%@", item.matchSource, reason]);
}

- (void)copyPath:(NSMenuItem *)sender {
    [self.panel orderOut:nil];
    [self copyText:[sender.representedObject path] concealed:NO paste:NO];
}

- (void)revealFromMenu:(NSMenuItem *)sender { [self revealLocation:sender.representedObject]; }

- (void)revealLocation:(Entry *)app {
    [self.panel orderOut:nil];
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[app.locationURL]];
}

- (void)openFromMenu:(NSMenuItem *)sender {
    [self openLocation:sender.representedObject];
}

- (void)openLocation:(Entry *)item {
    if (item.file) [self openFile:item];
    else [self openApplication:item];
}

- (void)forgetPreference:(NSMenuItem *)sender {
    [self.index forgetQuery:sender.representedObject];
    [self refresh];
}

- (void)openApplication:(Entry *)app {
    NSString *query = fold([self.search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
    if (app.score >= UINT64_MAX - 1 || self.page != LauncherHome) query = nil;
    if (app.running && !app.running.terminated) {
        [self.panel orderOut:nil];
        if ([app.running activateWithOptions:0]) {
            [self.index recordLaunch:app.appID query:query];
            return;
        }
    }
    [self.panel orderOut:nil];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:app.url configuration:[NSWorkspaceOpenConfiguration configuration]
        completionHandler:^(NSRunningApplication *running, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error) alert(@"Couldn’t open app", error.localizedDescription);
                else if (running) [self.index recordLaunch:app.appID query:query];
            });
        }];
}

- (NSMenu *)locationMenu:(Entry *)result {
    if (!result.locationURL) return nil;
    NSMenu *menu = [NSMenu new];
    void (^add)(NSString *, SEL, id) = ^(NSString *title, SEL action, id target) {
        NSString *key = action == @selector(revealFromMenu:) ? @"\r" : @"";
        NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:key];
        item.target = self;
        item.representedObject = target;
    };
    add(@"Open", @selector(openFromMenu:), result);
    add(@"Show in Finder", @selector(revealFromMenu:), result);
    add(@"Copy Path", @selector(copyPath:), result.locationURL);
    if (result.file) return menu;
    NSRunningApplication *app = result.running;
    if (app && !app.terminated) {
        [menu addItem:NSMenuItem.separatorItem];
        add(app.hidden ? @"Unhide" : @"Hide", @selector(toggleHidden:), app);
        if (![app.bundleIdentifier isEqual:@"com.apple.finder"]) {
            add(@"Quit", @selector(quitApp:), app);
            add(@"Restart", @selector(restartApp:), app);
            add(@"Force Quit…", @selector(forceQuit:), app);
        }
    }
    NSMenu *settings = [self.config menuForURL:result.url];
    if (settings.numberOfItems) [menu addItem:NSMenuItem.separatorItem];
    for (NSMenuItem *item in settings.itemArray.copy) {
        [settings removeItem:item];
        [menu addItem:item];
    }
    if (self.search.stringValue.length && result.matchSource) {
        [menu addItem:NSMenuItem.separatorItem];
        add(@"Explain Ranking", @selector(explainRank:), result);
        NSString *query = fold([self.search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
        if ([[self.index preferredAppForQuery:query] isEqual:result.appID])
            add(@"Forget Preference for This Search", @selector(forgetPreference:), query);
    }
    return menu;
}

- (void)rankApps:(NSArray<Entry *> *)apps query:(NSString *)query results:(NSMutableArray<Entry *> *)results {
    const char *q = query.UTF8String;
    size_t length = strlen(q);
    NSString *preferred = [self.index preferredAppForQuery:query];
    for (Entry *e in apps) {
        if (e.appID && [self.config isHidden:e.appID]) continue;
        const char *key = e.key.UTF8String;
        e.score = bc_rank(key, strlen(key), q, length);
        if (e.appID && length && e.score != UINT64_MAX) {
            e.matchSource = e.title;
            for (NSString *alias in [self.config aliasesFor:e.appID]) {
                NSString *normalized = fold(alias);
                const char *bytes = normalized.UTF8String;
                uint64_t rank = [normalized isEqual:query] ? UINT64_MAX : bc_rank(bytes, strlen(bytes), q, length);
                if (rank > e.score) {
                    e.matchSource = [@"alias " stringByAppendingString:alias];
                    e.score = rank;
                }
            }
            e.baseScore = e.score;
            e.score = [self.index adjustedScore:e.score appID:e.appID exactName:[e.key isEqual:query]];
            // Never introduce a non-match or outrank exact commands, app names or aliases.
            if (e.score && e.score < 900 && [preferred isEqual:e.appID]) e.score = 900;
        }
        if (e.score) [results addObject:e];
    }
}
@end
