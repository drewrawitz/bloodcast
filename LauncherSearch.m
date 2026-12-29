#import "Launcher.h"

@implementation Launcher (Search)
Entry *quicklinkEntry(NSURL *url, NSString *alias) {
    NSString *title = [url.absoluteString substringFromIndex:url.scheme.length + 3];
    NSString *detail = alias ? [@"Quicklink · " stringByAppendingString:alias] : @"Quicklink";
    return entry(title.stringByRemovingPercentEncoding ?: title, detail, @"link", ^{
        if (![NSWorkspace.sharedWorkspace openURL:url]) showToast(@"Couldn’t open quicklink");
    });
}

// Only complete a single alias. Once arguments follow, require the exact alias.
- (void)addQuicklinkMatches:(NSMutableArray<Entry *> *)results query:(NSString *)query excluding:(NSURL *)exact {
    if (!query.length || [query rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return;
    const char *q = query.UTF8String;
    for (NSString *group in [self.config.quicklinks.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *best = nil;
        uint64_t score = 0;
        for (NSString *alias in [AppConfig parseAliases:group]) {
            NSString *name = fold(alias);
            const char *bytes = name.UTF8String;
            uint64_t rank = bc_rank(bytes, strlen(bytes), q, strlen(q));
            // Prefer user-defined prefixes over app prefixes, including the 40-point usage boost.
            if ([name hasPrefix:query]) rank += 41;
            if (rank > score) { best = alias; score = rank; }
        }
        if (!best) continue;
        NSURL *url = [self.config quicklinkForInput:best];
        if (!url || [url isEqual:exact]) continue;
        Entry *match = quicklinkEntry(url, best);
        match.score = score;
        [results addObject:match];
    }
}

- (void)addSystemPanes:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    if (query.length < 3) return;
    for (SystemPane *pane in SystemPane.all) {
        NSUInteger score = [pane scoreForQuery:query];
        if (!score) continue;
        Entry *item = entry(pane.title, @"System Settings", pane.symbol, ^{
            if (![NSWorkspace.sharedWorkspace openURL:pane.url]) showToast(@"Couldn’t open System Settings");
        });
        item.score = score;
        [results addObject:item];
    }
}

- (void)addCommands:(Project *)project results:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    BOOL offerPorts = [@"ports" containsString:query] || !query.length;
    for (NSDictionary *cmd in project.commands) {
        if ([fold(cmd[@"name"]) isEqual:@"ports"]) offerPorts = NO;
        NSString *name = cmd[@"name"];
        if (query.length && ![fold(name) containsString:query]) continue;
        NSString *detail = self.page == LauncherHome ? project.name : (cmd[@"url"] ? @"Open" : @"Run");
        NSString *symbol = cmd[@"icon"] ?: (cmd[@"url"] ? @"link" : @"terminal");
        Entry *item = entry(name, detail, symbol, ^{ [project performCommand:cmd]; });
        item.score = [item.key hasPrefix:query] ? 1100 : 1050;
        [results addObject:item];
    }
    if (offerPorts) {
        Entry *ports = [self portsEntry:project];
        ports.score = 1049;
        [results addObject:ports];
    }
}

- (void)addProjects:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    __weak Launcher *owner = self;
    for (Project *project in self.projects) {
        Entry *item = entry(project.name, @"Project  ›", project.icon, ^{
            owner.project = project;
            [owner showPage:LauncherProject];
        });
        item.keepOpen = YES;
        NSString *prefix = nil;
        for (NSString *alias in [project.aliases arrayByAddingObject:project.name]) {
            NSString *key = fold(alias);
            uint64_t rank = bc_rank(key.UTF8String, strlen(key.UTF8String), query.UTF8String, strlen(query.UTF8String));
            item.score = MAX(item.score, [key isEqual:query] ? UINT64_MAX : rank);
            if (key.length > prefix.length && [query hasPrefix:[key stringByAppendingString:@" "]]) prefix = key;
        }
        if (item.score) [results addObject:item];
        if (prefix && item.score != UINT64_MAX) {
            NSString *filter = [[query substringFromIndex:prefix.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            [self addCommands:project results:results query:filter];
        }
    }
}

- (BOOL)claimedQuery:(NSString *)query {
    for (NSString *app in self.config.configuredApps) {
        if ([self.config isHidden:app]) continue;
        for (NSString *alias in [self.config aliasesFor:app])
            if ([fold(alias) isEqual:query]) return YES;
    }
    for (Project *project in self.projects) {
        for (NSString *name in [project.aliases arrayByAddingObject:project.name]) {
            NSString *key = fold(name);
            if ([query isEqual:key] || [query hasPrefix:[key stringByAppendingString:@" "]]) return YES;
        }
    }
    return NO;
}

// Explicit shortcuts belong to the user. Only route unclaimed Home queries
// to the inline picker. Global snippet expansion runs outside Bloodcast.
- (NSString *)inlineEmojiQuery:(NSString *)query {
    const char *bytes = query.UTF8String;
    NSUInteger length = bc_emoji_shortcode(bytes, strlen(bytes));
    if (!length && ![query hasPrefix:@"emoji "]) return nil;
    if ([self claimedQuery:query]) return nil;
    if (length) return [query substringWithRange:NSMakeRange(1, length)];
    return [[query substringFromIndex:6] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}
@end
