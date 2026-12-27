#import "../Project.h"

@interface Project (Tests)
- (NSString *)runScript:(NSString *)path result:(NSString **)result;
@end

static void writeText(NSString *path, NSString *text) {
    NSError *error = nil;
    NSCAssert([text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error], @"%@", error);
}

int main(void) {
    @autoreleasepool {
        NSFileManager *fs = NSFileManager.defaultManager;
        NSString *parent = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *root = [parent stringByAppendingPathComponent:@"Sample Project"];
        NSCAssert([fs createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil], @"mkdir");
        NSString *config = [root stringByAppendingPathComponent:@"bloodcast.json"];
        NSString *local = [root stringByAppendingPathComponent:@"bloodcast.local.json"];
        NSString *script = [root stringByAppendingPathComponent:@"start"];
        writeText(config, @"{\"name\":\"Sample\",\"aliases\":[\"demo\"],\"commands\":[{\"name\":\"Start\",\"run\":\"start\"}]}");
        NSCAssert(![Project load:root], @"missing script");
        writeText(script, @"#!/bin/sh\ntest -f bloodcast.json || exit 2\necho 'bloodcast-result: Custom completion message'\n");
        NSDictionary *mode = @{NSFilePosixPermissions: @0700};
        [fs setAttributes:mode ofItemAtPath:script error:nil];
        NSArray *projects = [Project discover:@[parent, parent]];
        Project *project = projects.firstObject;
        NSCAssert(projects.count == 1 && [project.aliases.firstObject isEqual:@"demo"], @"discovery");
        NSString *result = nil;
        NSCAssert(![project runScript:script result:&result] && [result isEqual:@"Custom completion message"], @"working directory and result");
        writeText(script, @"#!/bin/sh\necho 'service failed' >&2\nexit 7\n");
        [fs setAttributes:mode ofItemAtPath:script error:nil];
        NSCAssert(![project.fingerprint isEqual:[Project load:root].fingerprint], @"script change must invalidate approval");
        NSCAssert([[project runScript:script result:&result] containsString:@"service failed"], @"stderr missing");
        writeText(script, @"#!/bin/sh\nexit 1\n");
        [fs setAttributes:mode ofItemAtPath:script error:nil];
        NSCAssert([[project runScript:script result:&result] containsString:@"start · Exit status 1"], @"silent exit");
        writeText(script, @"#!/bin/sh\necho 'bloodcast: Connecting'\nprintf '\\377failed' >&2\nexit 1\n");
        [fs setAttributes:mode ofItemAtPath:script error:nil];
        NSString *failure = [project runScript:script result:&result];
        NSCAssert([failure containsString:@"Connecting"] && [failure containsString:@"failed"], @"lost diagnostics");
        writeText(local, @"{\"commands\":[{\"name\":\"Start\",\"url\":\"http://localhost\"},{\"name\":\"New\",\"run\":\"start\"}]}");
        Project *merged = [Project load:root];
        NSCAssert(merged.commands.count == 2 && merged.commands.firstObject[@"url"], @"replace and append");
        NSCAssert([merged.fingerprint isEqual:[Project load:root].fingerprint], @"stable fingerprint");
        [fs removeItemAtPath:local error:nil];
        NSCAssert(![merged.fingerprint isEqual:[Project load:root].fingerprint], @"override must affect trust");
        [fs createSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"escape"] withDestinationPath:@"/bin/sh" error:nil];
        for (NSString *invalid in @[@"[]", @"[{\"name\":\"A\",\"run\":\"escape\"}]", @"null", @"[{}]", @"[{\"name\":\"A\",\"url\":\"file:///tmp\"}]",
                                    @"[{\"name\":\"A\",\"run\":\"/bin/sh\"}]", @"[{\"name\":\"A\",\"run\":\"../outside\"}]"]) {
            writeText(config, [NSString stringWithFormat:@"{\"name\":\"Demo\",\"commands\":%@}", invalid]);
            NSCAssert(![Project load:root], @"accepted %@", invalid);
        }
        [fs removeItemAtPath:parent error:nil];
    }
}
