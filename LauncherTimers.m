#import "Launcher.h"

@implementation Launcher (Timers)
- (void)releaseAssertion {
    [self.caffeineTimer invalidate];
    self.caffeineTimer = nil;
    if (self.assertion) IOPMAssertionRelease(self.assertion);
    self.assertion = 0;
    [self updateTooltip];
    if (self.panel.visible && self.page == LauncherHome) [self refresh];
}

- (void)stopAwake {
    [self releaseAssertion];
    showToast(@"Decaffeinated");
}

- (void)awake:(uint64_t)seconds {
    [self releaseAssertion];
    IOPMAssertionID token;
    if (IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep,
        kIOPMAssertionLevelOn, CFSTR("Bloodcast Caffeinate"), &token) != kIOReturnSuccess) {
        alert(@"Couldn’t start Caffeinate", @"macOS rejected the power assertion.");
        return;
    }
    self.assertion = token;
    if (seconds) {
        self.caffeineTimer = [NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(__unused NSTimer *timer) {
            [self releaseAssertion];
            showToast(@"Caffeinate timer finished");
        }];
    }
    [self updateTooltip];
    showToast(self.status.button.toolTip);
}

- (void)updateCountdown {
    if (self.portRequest || self.audioRequest || self.fileTerm || !self.emoji.hidden || self.editingTimer) return;
    NSInteger left = MAX(0, (NSInteger)ceil(self.caffeineTimer.fireDate.timeIntervalSinceNow));
    NSString *remaining = left >= 3600
        ? [NSString stringWithFormat:@"%ldh %02ldm %02lds", left / 3600, left / 60 % 60, left % 60]
        : [NSString stringWithFormat:@"%ldm %02lds", left / 60, left % 60];
    self.footer.stringValue = [NSString stringWithFormat:@"Caffeinated   ·   %@ left", remaining];
}

- (void)addCaffeinateCommands:(NSMutableArray<Entry *> *)items {
    __weak Launcher *owner = self;
    if (self.assertion)
        [items addObject:entry(@"Decaffeinate", @"Stop keeping awake", @"moon", ^{ [owner stopAwake]; })];
    if (self.caffeineTimer) {
        [items addObject:entry(@"Extend Caffeinate", @"+15 minutes", @"plus.circle", ^{
            if (!owner.caffeineTimer.valid) return;
            owner.caffeineTimer.fireDate = [owner.caffeineTimer.fireDate dateByAddingTimeInterval:15 * 60];
            [owner updateTooltip];
            showToast(owner.status.button.toolTip);
        })];
    }
    if (!self.assertion || self.caffeineTimer)
        [items addObject:entry(@"Caffeinate", @"Until stopped", @"cup.and.saucer", ^{ [owner awake:0]; })];
}

- (void)resetInterval {
    for (NSTextField *field in self.units) if (field.stringValue.length) field.stringValue = @"";
}

- (void)addTimerResults:(NSMutableArray<Entry *> *)results {
    __weak Launcher *owner = self;
    NSString *hours = self.units[0].stringValue;
    NSString *minutes = self.units[1].stringValue;
    NSString *seconds = self.units[2].stringValue;
    const char *h = hours.UTF8String, *m = minutes.UTF8String, *s = seconds.UTF8String;
    uint64_t total = bc_interval(h, strlen(h), m, strlen(m), s, strlen(s));
    BOOL empty = !hours.length && !minutes.length && !seconds.length;
    self.invalidInterval = !empty && !total;
    BOOL alarm = self.editingTimer;
    NSString *title = alarm ? @"Set Timer…" : @"Caffeinate for…";
    if (total) title = [self durationTitle:total alarm:alarm];
    else if (!empty) {
        title = @"Enter a duration from 1 second to 365 days";
        [self.countdown invalidate];
        self.footer.stringValue = @"Whole numbers only   ·   Minutes and seconds 0–59";
    }
    if (alarm && !self.invalidInterval) [self updateTimerFooter];
    Entry *timer = entry(title, total ? (alarm ? @"Start countdown" : @"Keep awake") : @"Set duration", @"timer", ^{
        if (!total) [owner.panel makeFirstResponder:owner.units.firstObject];
        else if (alarm) [owner startTimer:total];
        else [owner awake:total];
    });
    timer.keepOpen = !total;
    [results addObject:timer];
    if (!alarm) [self addCaffeinateCommands:results];
    else if (self.hasTimer) [self addAlarmControls:results];
    else if (empty) {
        for (NSNumber *minutes in @[@5, @15, @25]) {
            uint64_t duration = minutes.unsignedLongLongValue * 60;
            [results addObject:entry([self durationTitle:duration alarm:YES], @"Start countdown", @"timer", ^{
                [owner startTimer:duration];
            })];
        }
    }
}

- (NSString *)durationTitle:(uint64_t)total alarm:(BOOL)alarm {
    NSMutableArray *parts = [NSMutableArray array];
    if (total / 3600) [parts addObject:[NSString stringWithFormat:@"%lluh", total / 3600]];
    if (total / 60 % 60) [parts addObject:[NSString stringWithFormat:@"%llum", total / 60 % 60]];
    if (total % 60) [parts addObject:[NSString stringWithFormat:@"%llus", total % 60]];
    NSString *verb = alarm ? (self.hasTimer ? @"Replace Timer with " : @"Start Timer for ") : @"Caffeinate for ";
    return [verb stringByAppendingString:[parts componentsJoinedByString:@" "]];
}

- (void)addDurationShortcut:(NSString *)query results:(NSMutableArray<Entry *> *)results {
    for (NSString *prefix in @[@"timer for ", @"timer ", @"caffeinate for ", @"caffeinate ", @"caf "]) {
        if (![query hasPrefix:prefix]) continue;
        if ([self claimedQuery:query]) return;
        BOOL alarm = [prefix hasPrefix:@"timer"];
        const char *arg = [query substringFromIndex:prefix.length].UTF8String;
        uint64_t seconds = bc_duration(arg, strlen(arg));
        if (seconds) {
            __weak Launcher *owner = self;
            [results insertObject:entry([self durationTitle:seconds alarm:alarm], alarm ? @"Start countdown" : @"Keep awake",
                                        @"timer", ^{
                if (alarm) [owner startTimer:seconds];
                else [owner awake:seconds];
            }) atIndex:0];
        } else {
            [results removeAllObjects];
            self.empty.stringValue = alarm ? @"Try timer 25m, timer 1h or timer 30s" : @"Try caf 45m, caf 2h or caf 30s";
        }
        return;
    }
}

- (BOOL)hasTimer { return self.deadline != nil || self.pausedSeconds > 0; }

- (void)cancelTimer {
    [self.alarm invalidate];
    self.alarm = nil;
    self.deadline = nil;
    self.pausedSeconds = 0;
    self.status.button.title = @"";
    self.status.button.imagePosition = NSImageOnly;
    if (self.panel.visible && self.page == LauncherHome && !self.cup.hidden) [self refresh];
}

- (void)updateTimerDisplay {
    NSInteger left = (NSInteger)ceil(self.deadline ? self.deadline.timeIntervalSinceNow : self.pausedSeconds);
    if (left <= 0) {
        [self cancelTimer];
        if (self.panel.visible && self.page == LauncherHome && self.cup.hidden && self.emoji.hidden)
            [self refreshKeepingSelection];
        [[NSSound soundNamed:@"Glass"] play];
        showToast(@"Time’s up!");
        return;
    }
    self.status.button.title = [(self.pausedSeconds ? @"  Ⅱ " : @"  ") stringByAppendingString:[self timerClock:left]];
    if (self.editingTimer && self.panel.visible && !self.invalidInterval)
        [self updateTimerFooter];
}

- (NSString *)timerClock:(NSInteger)left {
    return left >= 3600 ?
        [NSString stringWithFormat:@"%ld:%02ld:%02ld", left / 3600, left / 60 % 60, left % 60] :
        [NSString stringWithFormat:@"%ld:%02ld", left / 60, left % 60];
}

- (void)updateTimerFooter {
    NSInteger left = MAX(0, (NSInteger)ceil(self.deadline ? self.deadline.timeIntervalSinceNow : self.pausedSeconds));
    self.footer.stringValue = self.hasTimer ? [NSString stringWithFormat:@"%@   ·   %@ left",
        self.pausedSeconds ? @"Paused" : @"Timer", [self timerClock:left]] : @"Timer";
}

- (void)startTimer:(uint64_t)seconds {
    if (!seconds) return;
    [self.alarm invalidate];
    self.pausedSeconds = 0;
    self.deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    self.status.button.imagePosition = NSImageLeft;
    self.status.button.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
    __weak Launcher *owner = self;
    self.alarm = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *timer) {
        [owner updateTimerDisplay];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.alarm forMode:NSRunLoopCommonModes];
    [self updateTimerDisplay];
    showToast(@"Timer started");
}

- (void)addAlarmControls:(NSMutableArray<Entry *> *)items {
    if (!self.hasTimer) return;
    __weak Launcher *owner = self;
    if (self.pausedSeconds > 0) {
        [items addObject:entry(@"Resume Timer", @"Continue countdown", @"play.fill", ^{
            [owner startTimer:(uint64_t)ceil(owner.pausedSeconds)];
        })];
    } else {
        [items addObject:entry(@"Pause Timer", @"Keep remaining time", @"pause.fill", ^{
            if (!owner.deadline) return;
            owner.pausedSeconds = owner.deadline.timeIntervalSinceNow;
            [owner.alarm invalidate];
            owner.alarm = nil;
            owner.deadline = nil;
            [owner updateTimerDisplay];
        })];
    }
    [items addObject:entry(@"Extend Timer", @"+1 minute", @"plus.circle", ^{
        if (!owner.hasTimer) return;
        if (owner.deadline) owner.deadline = [owner.deadline dateByAddingTimeInterval:60];
        else owner.pausedSeconds += 60;
        [owner updateTimerDisplay];
    })];
    [items addObject:entry(@"Cancel Timer", @"Stop countdown", @"xmark.circle", ^{
        [owner cancelTimer];
        showToast(@"Timer cancelled");
    })];
}
@end
