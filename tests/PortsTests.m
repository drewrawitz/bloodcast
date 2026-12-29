#import "../Ports.h"
#import <arpa/inet.h>
#import <signal.h>
#import <unistd.h>

static int listenOn(int port) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in address = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK), .sin_port = htons(port)};
    int yes = 1;
    NSCAssert(!setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, sizeof(yes)), @"reuse");
    NSCAssert(!bind(fd, (void *)&address, sizeof(address)) && !listen(fd, 1), @"listen");
    return fd;
}

static int portOf(int fd) {
    struct sockaddr_in address;
    socklen_t size = sizeof(address);
    NSCAssert(!getsockname(fd, (void *)&address, &size), @"port");
    return ntohs(address.sin_port);
}

static NSTask *server(NSString *cwd, int port, BOOL ignore) {
    NSTask *task = [NSTask new];
    task.executableURL = NSBundle.mainBundle.executableURL;
    task.currentDirectoryURL = [NSURL fileURLWithPath:cwd];
    task.arguments = @[@(port).stringValue, @(ignore).stringValue];
    task.standardInput = [NSPipe pipe];
    NSPipe *ready = [NSPipe pipe];
    task.standardOutput = ready;
    NSCAssert([task launchAndReturnError:nil], @"launch");
    NSCAssert(ready.fileHandleForReading.availableData.length, @"ready");
    return task;
}

static NSArray<TCPListener *> *owned(NSArray *snapshot, NSTask *task) {
    NSMutableArray *rows = [NSMutableArray array];
    for (TCPListener *row in snapshot) if (row.pid == task.processIdentifier) [rows addObject:row];
    return rows;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3) {
            if (atoi(argv[2])) signal(SIGTERM, SIG_IGN);
            int fd = listenOn(atoi(argv[1]));
            int duplicate = dup(fd);
            NSCAssert(duplicate >= 0, @"duplicate");
            int ipv6 = socket(AF_INET6, SOCK_STREAM, 0);
            struct sockaddr_in6 loopback = {.sin6_family = AF_INET6, .sin6_addr = IN6ADDR_LOOPBACK_INIT,
                                            .sin6_port = htons(portOf(fd))};
            NSCAssert(!bind(ipv6, (void *)&loopback, sizeof(loopback)) && !listen(ipv6, 1), @"IPv6");
            listenOn(0);
            puts("ready");
            fflush(stdout);
            // EOF also cleans up after a failed assertion in the parent.
            if (getchar() == 'r') {
                int port = portOf(fd);
                close(duplicate);
                close(fd);
                listenOn(port);
                puts("rebound");
                fflush(stdout);
                getchar();
            }
            return 0;
        }
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *nested = [root stringByAppendingPathComponent:@"site"];
        NSString *sibling = [root stringByAppendingPathComponent:@"site-copy"];
        NSFileManager *fs = NSFileManager.defaultManager;
        for (NSString *path in @[root, nested, sibling]) {
            NSCAssert([fs createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil], @"directory");
            NSString *config = @"{\"name\":\"Sample\",\"aliases\":[\"demo\"],\"commands\":[{\"name\":\"Open\",\"url\":\"http://localhost\"}]}";
            NSCAssert([config writeToFile:[path stringByAppendingPathComponent:@"bloodcast.json"]
                atomically:YES encoding:NSUTF8StringEncoding error:nil], @"project");
        }
        NSArray *projects = @[[Project load:nested], [Project load:root]];
        int shared = listenOn(0);
        int port = portOf(shared);
        NSTask *child = server(nested, port, YES);
        NSArray *snapshot = [TCPListener scan:projects];
        NSArray<TCPListener *> *rows = owned(snapshot, child);
        NSCAssert(rows.count == 2, @"both ports, duplicate descriptors grouped");
        TCPListener *row = rows.firstObject.port == port ? rows.firstObject : rows.lastObject;
        NSCAssert(row.port == port && row.ports.count == 2 && row.canStop, @"owned listener");
        NSCAssert(row.project == projects.firstObject && [row matches:@"demo"] && [row matches:@"portstests"] &&
            [row matches:@(child.processIdentifier).stringValue], @"nested project and filters");
        NSCAssert(([row.address isEqual:[NSString stringWithFormat:@"127.0.0.1:%d", port]]), @"address");
        BOOL foundSelf = NO;
        for (TCPListener *other in snapshot) if (other.pid == getpid() && other.port == port) {
            foundSelf = YES;
            NSCAssert(!other.canStop, @"self protected");
        }
        NSCAssert(foundSelf, @"distinct owners");
        NSCAssert(![row stopWithForce:NO], @"send TERM");
        NSCAssert([[row outcome:[TCPListener scan:projects]] containsString:@"still listening"], @"ignored TERM");
        NSCAssert(row.hosts.count == 2 && [row.hosts containsObject:@"::1"], @"IPv4 and IPv6 grouped");
        [[child.standardInput fileHandleForWriting] writeData:[@"r" dataUsingEncoding:NSUTF8StringEncoding]];
        NSCAssert([child.standardOutput fileHandleForReading].availableData.length, @"rebound");
        NSCAssert([row stopWithForce:YES] && child.running, @"same PID and address, new socket");
        rows = owned([TCPListener scan:projects], child);
        row = rows.firstObject.port == port ? rows.firstObject : rows.lastObject;
        NSCAssert(row && ![row stopWithForce:YES], @"send KILL");
        [child waitUntilExit];
        NSCAssert(child.terminationStatus == SIGKILL, @"force stop");
        close(shared);
        NSTask *replacement = server(sibling, port, NO);
        snapshot = [TCPListener scan:projects];
        NSCAssert([[row outcome:snapshot] containsString:@(replacement.processIdentifier).stringValue], @"replacement");
        NSCAssert([row stopWithForce:YES] && replacement.running, @"stale target refused");
        TCPListener *fresh = owned(snapshot, replacement).firstObject;
        NSCAssert(fresh.project == projects.lastObject, @"component boundary");
        NSCAssert(![fresh stopWithForce:NO], @"stop replacement fixture");
        [replacement waitUntilExit];
        NSCAssert(replacement.terminationStatus == SIGTERM, @"normal stop");
        NSCAssert([fs removeItemAtPath:root error:nil], @"cleanup");
    }
}
