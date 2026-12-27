#import "Project.h"
#import "Toast.h"
#import <CommonCrypto/CommonDigest.h>

static BOOL nonempty(id value) {
    return [value isKindOfClass:NSString.class] &&
        [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0 &&
        ![value containsString:@"\0"];
}

static NSData *digest(NSData *bytes) {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, hash);
    return [NSData dataWithBytes:hash length:sizeof(hash)];
}

// Only read regular files inside the checkout, including after resolving symlinks.
static NSData *readFile(NSString *root, NSString *relative, BOOL executable) {
    if (!nonempty(relative) || relative.isAbsolutePath) return nil;
    NSString *path = [root stringByAppendingPathComponent:relative].stringByResolvingSymlinksInPath;
    if (![path hasPrefix:[root stringByAppendingString:@"/"]]) return nil;
    NSFileManager *fs = NSFileManager.defaultManager;
    NSDictionary *info = [fs attributesOfItemAtPath:path error:nil];
    if (![info.fileType isEqual:NSFileTypeRegular] || info.fileSize > 1024 * 1024 ||
        (executable && ![fs isExecutableFileAtPath:path])) return nil;
    return [NSData dataWithContentsOfFile:path];
}

@implementation Project
+ (instancetype)load:(NSString *)root {
    root = root.stringByResolvingSymlinksInPath;
    NSMutableArray *commands = [NSMutableArray array];
    NSMutableData *hashes = [NSMutableData data];
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    for (NSString *file in @[@"bloodcast.json", @"bloodcast.local.json"]) {
        if (settings.count && ![NSFileManager.defaultManager fileExistsAtPath:[root stringByAppendingPathComponent:file]]) continue;
        NSData *data = readFile(root, file, NO);
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (![json isKindOfClass:NSDictionary.class] || ![json[@"commands"] isKindOfClass:NSArray.class]) return nil;
        [hashes appendData:digest(data)];
        [settings addEntriesFromDictionary:json];
        NSMutableSet *names = [NSMutableSet set];
        for (NSDictionary *cmd in json[@"commands"]) {
            if (![cmd isKindOfClass:NSDictionary.class] || !nonempty(cmd[@"name"]) ||
                (cmd[@"icon"] && !nonempty(cmd[@"icon"])) || !!cmd[@"run"] == !!cmd[@"url"]) return nil;
            NSString *name = cmd[@"name"];
            if ([names containsObject:name]) return nil;
            [names addObject:name];
            NSUInteger index = [[commands valueForKey:@"name"] indexOfObject:name];
            if (index == NSNotFound) [commands addObject:cmd];
            else commands[index] = cmd;
        }
    }
    NSArray *aliases = settings[@"aliases"] ?: @[];
    if (!commands.count || !nonempty(settings[@"name"]) || ![aliases isKindOfClass:NSArray.class] ||
        (settings[@"icon"] && !nonempty(settings[@"icon"]))) return nil;
    for (id alias in aliases) if (!nonempty(alias)) return nil;
    for (NSDictionary *cmd in commands) {
        if (cmd[@"run"]) {
            NSData *script = readFile(root, cmd[@"run"], YES);
            if (!script) return nil;
            [hashes appendData:digest(script)];
        } else {
            if (!nonempty(cmd[@"url"])) return nil;
            NSURL *url = [NSURL URLWithString:cmd[@"url"]];
            if (!url.host.length || ![@[@"http", @"https"] containsObject:url.scheme.lowercaseString]) return nil;
        }
    }
    Project *project = [Project new];
    project->_root = root;
    project->_name = settings[@"name"];
    project->_icon = settings[@"icon"] ?: @"folder.fill";
    project->_aliases = aliases;
    project->_commands = commands;
    project->_fingerprint = digest(hashes);
    return project;
}

+ (NSArray<Project *> *)discover:(NSArray<NSString *> *)directories {
    NSMutableArray *projects = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSFileManager *fs = NSFileManager.defaultManager;
    for (NSString *directory in directories) {
        NSString *parent = directory.stringByExpandingTildeInPath;
        for (NSString *child in [[fs contentsOfDirectoryAtPath:parent error:nil] sortedArrayUsingSelector:@selector(compare:)]) {
            if ([child hasPrefix:@"."]) continue;
            NSString *root = [parent stringByAppendingPathComponent:child];
            if (![fs fileExistsAtPath:[root stringByAppendingPathComponent:@"bloodcast.json"]]) continue;
            Project *project = [self load:root];
            if (!project) { NSLog(@"Invalid Bloodcast project in %@", root); continue; }
            if ([seen containsObject:project.root]) continue;
            [seen addObject:project.root];
            [projects addObject:project];
        }
    }
    return projects;
}

- (BOOL)confirmTrust {
    NSString *key = [@"TrustedProject:" stringByAppendingString:self.root];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([[defaults dataForKey:key] isEqual:self.fingerprint]) return YES;
    NSAlert *prompt = [NSAlert new];
    prompt.messageText = [NSString stringWithFormat:@"Trust %@?", self.name];
    NSMutableArray *targets = [NSMutableArray array];
    for (NSDictionary *cmd in self.commands) [targets addObject:cmd[@"run"] ?: cmd[@"url"]];
    prompt.informativeText = [NSString stringWithFormat:
        @"%@\n\nThis project can run code as you. Only trust a checkout you control. Review its scripts and dependencies first.\n\n%@",
        self.root, [targets componentsJoinedByString:@"\n"]];
    [prompt addButtonWithTitle:@"Cancel"];
    [prompt addButtonWithTitle:@"Trust and Continue"];
    [NSApp activate];
    if ([prompt runModal] != NSAlertSecondButtonReturn) return NO;
    [defaults setObject:self.fingerprint forKey:key];
    return YES;
}

- (void)performCommand:(NSDictionary *)command {
    if (![self.commands containsObject:command] || ![self confirmTrust]) return;
    if (![[Project load:self.root].fingerprint isEqual:self.fingerprint]) {
        showToast(@"Project changed · Reopen Bloodcast to reload");
        return;
    }
    if (command[@"url"]) {
        if (![NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:command[@"url"]]]) showToast(@"Couldn’t open link");
        return;
    }
    static NSMutableSet *running;
    if (!running) running = [NSMutableSet set];
    NSString *path = [self.root stringByAppendingPathComponent:command[@"run"]];
    if ([running containsObject:path]) { showToast(@"Already running"); return; }
    [running addObject:path];
    NSString *title = [NSString stringWithFormat:@"%@ · %@", self.name, command[@"name"]];
    showToast([title stringByAppendingString:@"…"]);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *result = nil;
        NSString *failure = [self runScript:path result:&result];
        dispatch_async(dispatch_get_main_queue(), ^{
            [running removeObject:path];
            if (!failure) { showToast(result ?: [title stringByAppendingString:@" · Done"]); return; }
            NSAlert *alert = [NSAlert new];
            alert.messageText = [title stringByAppendingString:@" failed"];
            alert.informativeText = failure;
            [NSApp activate];
            [alert runModal];
        });
    });
}

// Drain both streams while the process runs. Keep only the tail for diagnostics.
- (NSString *)runScript:(NSString *)path result:(NSString **)result {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:path];
    task.currentDirectoryURL = [NSURL fileURLWithPath:self.root];
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    NSPipe *pipe = [NSPipe pipe];
    task.standardOutput = task.standardError = pipe;
    NSError *error = nil;
    if (![task launchAndReturnError:&error]) return error.localizedDescription;
    NSMutableData *tail = [NSMutableData data];
    // The out parameter is autoreleasing. Write it only after draining the per-read pools.
    NSString *completion = nil;
    NSString *step = nil;
    NSUInteger offset = 0;
    for (;;) @autoreleasepool {
        NSData *chunk = pipe.fileHandleForReading.availableData;
        if (!chunk.length) break;
        [tail appendData:chunk];
        const char *bytes = tail.bytes;
        for (NSUInteger i = offset; i < tail.length; i++) {
            if (bytes[i] != '\n') continue;
            if (i - offset < 512 && i > offset && bytes[offset] == 'b') {
                NSString *line = [[NSString alloc] initWithBytes:bytes + offset length:i - offset encoding:NSUTF8StringEncoding];
                if ([line hasPrefix:@"bloodcast-result: "]) completion = [line substringFromIndex:@"bloodcast-result: ".length];
                if ([line hasPrefix:@"bloodcast: "]) {
                    step = [line substringFromIndex:@"bloodcast: ".length];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        showToast([NSString stringWithFormat:@"%@ · %@", self.name, step]);
                    });
                }
            }
            offset = i + 1;
        }
        if (tail.length > 4096) {
            NSUInteger drop = tail.length - 4096;
            [tail replaceBytesInRange:NSMakeRange(0, drop) withBytes:NULL length:0];
            offset = offset > drop ? offset - drop : 0;
        }
    }
    [task waitUntilExit];
    if (!task.terminationStatus) {
        *result = completion;
        return nil;
    }
    // A bounded tail may start in the middle of a UTF-8 character.
    NSString *output = [[NSString alloc] initWithData:tail encoding:NSUTF8StringEncoding];
    if (!output) output = [[NSString alloc] initWithData:tail encoding:NSISOLatin1StringEncoding];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *line in [output componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if (line.length && ![line hasPrefix:@"bloodcast: "] && ![line hasPrefix:@"bloodcast-result: "])
            [lines addObject:line];
    }
    NSString *detail = lines.count ? [lines componentsJoinedByString:@"\n"] : @"The script exited without an error message.";
    return [NSString stringWithFormat:@"%@ · Exit status %d\n\n%@", step ?: path.lastPathComponent, task.terminationStatus, detail];
}
@end
