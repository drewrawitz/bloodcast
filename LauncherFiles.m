#import "Launcher.h"

static Entry *location(NSString *name, NSURL *url, BOOL folder, NSString *detail) {
    Entry *item = entry(name, detail, folder ? @"folder.fill" : @"doc", nil);
    item.file = url;
    return item;
}

@implementation Launcher (Files)
- (void)addFolders:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    if (!query.length && self.page == LauncherHome) return;
    NSMutableDictionary *paths = [@{@"Downloads":@"~/Downloads", @"Desktop":@"~/Desktop",
        @"Documents":@"~/Documents", @"Home":NSHomeDirectory(), @"Applications":@"/Applications",
        @"Pictures":@"~/Pictures", @"Music":@"~/Music", @"Movies":@"~/Movies",
        @"Utilities":@"/System/Applications/Utilities"} mutableCopy];
    NSDictionary *custom = self.config.folders;
    for (NSString *name in custom) {
        for (NSString *other in paths.allKeys)
            if ([fold(name) isEqual:fold(other)]) [paths removeObjectForKey:other];
        paths[name] = custom[name];
    }
    for (NSString *name in [paths.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
        NSString *key = fold(name);
        if (query.length && ![key hasPrefix:query]) continue;
        NSURL *url = [NSURL fileURLWithPath:[paths[name] stringByExpandingTildeInPath] isDirectory:YES];
        Entry *item = location(name, url, YES, @"Folder");
        item.score = [key isEqual:query] ? 1000 : 750;
        [results addObject:item];
    }
}

- (void)openFile:(Entry *)item {
    [self.panel orderOut:nil];
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    if (item.file.hasDirectoryPath) {
        NSURL *finder = [workspace URLForApplicationWithBundleIdentifier:@"com.apple.finder"];
        BOOL directory = NO;
        if (!finder || ![NSFileManager.defaultManager fileExistsAtPath:item.file.path isDirectory:&directory] || !directory) {
            showToast(@"Folder unavailable");
            return;
        }
        [workspace openURLs:@[item.file] withApplicationAtURL:finder configuration:[NSWorkspaceOpenConfiguration configuration]
            completionHandler:^(__unused NSRunningApplication *app, NSError *error) {
                if (error) dispatch_async(dispatch_get_main_queue(), ^{ showToast(@"Couldn’t open folder in Finder"); });
            }];
    } else if (![workspace openURL:item.file]) showToast(@"Couldn’t open file");
}

- (void)leaveFiles {
    if (self.fileQuery) {
        [NSNotificationCenter.defaultCenter removeObserver:self name:NSMetadataQueryDidFinishGatheringNotification
                                                   object:self.fileQuery];
        [self.fileQuery stopQuery];
        self.fileQuery = nil;
    }
    self.fileTerm = nil;
    self.fileHits = nil;
    self.fileFailed = NO;
}

- (void)finishedFiles:(NSNotification *)notification {
    NSMetadataQuery *search = notification.object;
    if (search != self.fileQuery) return;
    [search disableUpdates];
    NSMutableArray *urls = [NSMutableArray array];
    for (NSUInteger i = 0; i < MIN(search.resultCount, 100UL); i++) {
        NSMetadataItem *item = [search resultAtIndex:i];
        NSString *path = [item valueForAttribute:NSMetadataItemPathKey];
        if (!path.isAbsolutePath) continue;
        NSArray *types = [item valueForAttribute:NSMetadataItemContentTypeTreeKey];
        BOOL folder = [types containsObject:@"public.folder"] && ![types containsObject:@"com.apple.package"];
        [urls addObject:[NSURL fileURLWithPath:path isDirectory:folder]];
    }
    [NSNotificationCenter.defaultCenter removeObserver:self name:notification.name object:search];
    [search stopQuery];
    self.fileQuery = nil;
    self.fileHits = urls;
    [self refresh];
}

- (void)addFiles:(NSMutableArray<Entry *> *)results query:(NSString *)query {
    self.search.placeholderString = @"Search files and folders";
    self.footer.stringValue = @"Files    ·    esc to go back";
    if (![self.fileTerm isEqual:query]) {
        [self leaveFiles];
        self.fileTerm = query;
        if (query.length >= 2 && self.config.fileSearchDirectories.count) {
            NSMutableArray *roots = [NSMutableArray array];
            for (NSString *path in self.config.fileSearchDirectories)
                [roots addObject:[NSURL fileURLWithPath:path.stringByExpandingTildeInPath isDirectory:YES]];
            NSMetadataQuery *search = [NSMetadataQuery new];
            search.searchScopes = roots;
            search.predicate = [NSPredicate predicateWithFormat:@"%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, query];
            search.sortDescriptors = @[[NSSortDescriptor sortDescriptorWithKey:NSMetadataItemFSContentChangeDateKey ascending:NO]];
            self.fileQuery = search;
            [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(finishedFiles:)
                name:NSMetadataQueryDidFinishGatheringNotification object:search];
            if (![search startQuery]) self.fileFailed = YES;
        }
    }
    [self addFolders:results query:query];
    NSSet *shortcuts = [NSSet setWithArray:[results valueForKeyPath:@"file.path"]];
    for (NSURL *url in self.fileHits) {
        if ([shortcuts containsObject:url.path]) continue;
        NSString *parent = url.URLByDeletingLastPathComponent.path.stringByAbbreviatingWithTildeInPath;
        [results addObject:location(url.lastPathComponent, url, url.hasDirectoryPath, parent)];
    }
    self.empty.stringValue = query.length < 2 ? @"Type at least two characters" :
        !self.config.fileSearchDirectories.count ? @"No search folders configured" :
        self.fileFailed ? @"Spotlight search unavailable" : self.fileQuery ? @"Searching…" : @"No indexed files found";
}
@end
