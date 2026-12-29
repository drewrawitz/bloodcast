#import "Launcher.h"

@implementation Launcher (Ports)
- (Entry *)portsEntry:(Project *)scope {
    __weak Launcher *owner = self;
    Entry *item = entry(@"Ports", scope.name ?: @"Listening TCP ports", @"network", ^{
        owner.portScope = scope;
        [owner showPage:LauncherPorts];
    });
    item.keepOpen = YES;
    return item;
}

- (void)leavePorts {
    self.portRequest = nil;
    self.listeners = nil;
    self.portScope = nil;
    self.scanning = NO;
}

- (void)scanPortsAfterStopping:(TCPListener *)target force:(BOOL)force {
    NSObject *request = [NSObject new];
    self.portRequest = request;
    self.scanning = YES;
    NSArray *projects = self.projects;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = [target stopWithForce:force];
        if (target && !error) [NSThread sleepForTimeInterval:1];
        NSArray *snapshot = [TCPListener scan:projects];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (request != self.portRequest) return;
            self.scanning = NO;
            self.listeners = snapshot;
            [self refresh];
            if (target) showToast(error ?: [target outcome:snapshot]);
        });
    });
}

- (void)addListeners:(NSMutableArray<Entry *> *)results query:(NSString *)query exact:(int)port {
    if (!self.portRequest) [self scanPortsAfterStopping:nil force:NO];
    self.search.placeholderString = self.portScope ?
        [NSString stringWithFormat:@"%@ · Search ports", self.portScope.name] : @"Search ports, processes, PIDs or projects";
    self.empty.stringValue = self.scanning ? @"Looking for TCP listeners…" :
        !self.listeners ? @"Couldn’t scan TCP listeners. Press ⌘R to retry." :
        port ? [NSString stringWithFormat:@"No visible TCP listener on :%d", port] :
        query.length ? @"No matching TCP listeners" : @"No visible TCP listeners";
    for (TCPListener *listener in self.listeners) {
        if (self.portScope && listener.project != self.portScope) continue;
        if (port ? listener.port != port : ![listener matches:query]) continue;
        Entry *item = entry([NSString stringWithFormat:@":%d", listener.port],
                            [listener.hosts componentsJoinedByString:@", "], nil, nil);
        item.listener = listener;
        [results addObject:item];
    }
}

- (void)inspectListener:(TCPListener *)listener {
    if (self.preview) { [self closePreview]; return; }
    NSScrollView *scroll = self.table.enclosingScrollView;
    NSScrollView *preview = [[NSScrollView alloc] initWithFrame:scroll.frame];
    preview.drawsBackground = NO;
    preview.hasVerticalScroller = YES;
    preview.scrollerStyle = NSScrollerStyleOverlay;
    NSView *body = [NSView new];
    NSArray *names = @[@"Process", @"Executable", @"Project", @"Directory", [NSString stringWithFormat:@"TCP :%d", listener.port], @"All TCP ports"];
    NSArray *values = @[[NSString stringWithFormat:@"%@   ·   PID %d", listener.process, listener.pid],
        listener.executable ?: @"Unavailable", listener.project.name ?: @"No matching project",
        listener.directory ?: @"Unavailable", [listener.hosts componentsJoinedByString:@", "],
        [listener.ports componentsJoinedByString:@", "]];
    CGFloat y = 12;
    for (NSInteger i = names.count - 1; i >= 0; i--) {
        NSTextField *value = [NSTextField wrappingLabelWithString:values[i]];
        value.font = [NSFont systemFontOfSize:15 weight:NSFontWeightMedium];
        value.lineBreakMode = NSLineBreakByCharWrapping;
        CGFloat height = ceil([value.cell cellSizeForBounds:NSMakeRect(0, 0, 460, CGFLOAT_MAX)].height);
        value.frame = NSMakeRect(150, y, 460, height);
        [body addSubview:value];
        NSTextField *key = label(NSMakeRect(14, y + height - 19, 128, 19), 14, NSFontWeightRegular, NSColor.secondaryLabelColor);
        key.stringValue = names[i];
        key.alignment = NSTextAlignmentRight;
        [body addSubview:key];
        y += height + 30;
    }
    body.frame = NSMakeRect(0, 0, 620, y);
    preview.documentView = body;
    preview.menu = [self listenerMenu:listener];
    [body scrollPoint:NSMakePoint(0, y)];
    scroll.hidden = YES;
    self.preview = preview;
    [self.panel.contentView addSubview:preview];
    [self updateHint];
}

- (NSMenu *)listenerMenu:(TCPListener *)listener {
    NSMenu *menu = [NSMenu new];
    NSArray *titles = @[@"Copy Address", @"Copy PID", @"Copy curl", @"Open as HTTP", @"Stop…", @"Force Stop…"];
    SEL actions[] = {@selector(copyAddress:), @selector(copyPID:), @selector(copyCurl:),
                     @selector(openHTTP:), @selector(confirmStop:), @selector(confirmForceStop:)};
    for (NSUInteger i = 0; i < titles.count; i++) {
        if (i == 4) {
            if (!listener.canStop || self.scanning) break;
            [menu addItem:NSMenuItem.separatorItem];
        }
        NSMenuItem *item = [menu addItemWithTitle:titles[i] action:actions[i] keyEquivalent:@""];
        item.target = self;
        item.representedObject = listener;
    }
    return menu;
}

- (void)copyAddress:(NSMenuItem *)item { [self copyText:[(TCPListener *)item.representedObject address] concealed:NO paste:NO]; }
- (void)copyPID:(NSMenuItem *)item {
    TCPListener *row = item.representedObject;
    [self copyText:@(row.pid).stringValue concealed:NO paste:NO];
}
- (void)copyCurl:(NSMenuItem *)item {
    NSString *command = [NSString stringWithFormat:@"curl 'http://%@/'", [(TCPListener *)item.representedObject address]];
    [self copyText:command concealed:NO paste:NO];
}
- (void)openHTTP:(NSMenuItem *)item {
    NSString *url = [@"http://" stringByAppendingString:[(TCPListener *)item.representedObject address]];
    [self.panel orderOut:nil];
    if (![NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:url]]) showToast(@"Couldn’t open address");
}

- (void)confirmStop:(NSMenuItem *)item { [self confirmListener:item.representedObject force:NO]; }
- (void)confirmForceStop:(NSMenuItem *)item { [self confirmListener:item.representedObject force:YES]; }

- (void)confirmListener:(TCPListener *)row force:(BOOL)force {
    if (self.scanning || ![self.listeners containsObject:row] || !row.canStop) return;
    NSString *verb = force ? @"Force Stop" : @"Stop";
    NSAlert *alert = [NSAlert new];
    alert.messageText = [NSString stringWithFormat:@"%@ %@ (PID %d)?", verb, row.process, row.pid];
    alert.informativeText = [NSString stringWithFormat:@"%@\n\n%@ affects the entire process, including TCP ports %@.%@",
        row.executable, force ? @"SIGKILL" : @"SIGTERM", [row.ports componentsJoinedByString:@", "],
        force ? @" Unsaved work may be lost." : @""];
    [alert addButtonWithTitle:@"Cancel"].keyEquivalent = @"\r";
    [alert addButtonWithTitle:verb].hasDestructiveAction = YES;
    self.confirmingStop = YES;
    alert.window.level = self.panel.level + 1;
    [NSApp activate];
    NSModalResponse response = [alert runModal];
    self.confirmingStop = NO;
    if (![self.listeners containsObject:row]) return;
    [self.panel makeKeyAndOrderFront:nil];
    if (response != NSAlertSecondButtonReturn) return;
    [self scanPortsAfterStopping:row force:force];
    [self refresh];
}
@end
