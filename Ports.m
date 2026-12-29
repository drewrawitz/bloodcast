#import "Ports.h"
#import <arpa/inet.h>
#import <libproc.h>
#import <signal.h>
#import <unistd.h>

static BOOL identity(pid_t pid, struct proc_bsdinfo *info) {
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, info, sizeof(*info)) == sizeof(*info) &&
        info->pbi_pid == (uint32_t)pid && info->pbi_start_tvsec;
}

static BOOL protectedProcess(struct proc_bsdinfo info) {
    return info.pbi_flags & (PROC_FLAG_SYSTEM | PROC_FLAG_PSUGID | PROC_FLAG_INEXIT);
}

static BOOL sameProcess(struct proc_bsdinfo a, struct proc_bsdinfo b) {
    return a.pbi_pid == b.pbi_pid && a.pbi_start_tvsec == b.pbi_start_tvsec &&
        a.pbi_start_tvusec == b.pbi_start_tvusec && a.pbi_uid == b.pbi_uid &&
        a.pbi_ruid == b.pbi_ruid && a.pbi_svuid == b.pbi_svuid;
}

static NSString *executable(pid_t pid) {
    char path[PROC_PIDPATHINFO_MAXSIZE];
    return proc_pidpath(pid, path, sizeof(path)) > 0 ? @(path) : nil;
}

static NSString *directory(pid_t pid) {
    struct proc_vnodepathinfo paths;
    if (proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &paths, sizeof(paths)) != sizeof(paths)) return nil;
    NSString *path = @(paths.pvi_cdir.vip_path);
    return path.isAbsolutePath ? path.stringByResolvingSymlinksInPath : nil;
}

static Project *enclosingProject(NSString *path, NSArray<Project *> *projects) {
    Project *best = nil;
    for (Project *project in projects) {
        if (project.root.length <= best.root.length) continue;
        if ([path isEqual:project.root] || [path hasPrefix:[project.root stringByAppendingString:@"/"]])
            best = project;
    }
    return best;
}

// Include socket generations so closing and rebinding the same address invalidates confirmation.
typedef NSDictionary<NSNumber *, NSDictionary<NSNumber *, NSString *> *> Bindings;
static Bindings *bindings(pid_t pid, BOOL *complete) {
    int size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, NULL, 0);
    if (size <= 0) return nil;
    NSMutableData *data = [NSMutableData data];
    int bytes;
    do {
        if (size > INT_MAX / 2) return nil;
        size *= 2;
        data.length = size;
        bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, data.mutableBytes, size);
        if (bytes <= 0) return nil;
    } while (bytes >= size - (int)sizeof(struct proc_fdinfo));
    struct proc_fdinfo *fds = data.mutableBytes;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    *complete = YES;
    for (NSUInteger i = 0; i < bytes / sizeof(*fds); i++) {
        if (fds[i].proc_fdtype != PROX_FDTYPE_SOCKET) continue;
        struct socket_fdinfo socket;
        if (proc_pidfdinfo(pid, fds[i].proc_fd, PROC_PIDFDSOCKETINFO, &socket, sizeof(socket)) != sizeof(socket)) {
            *complete = NO;
            continue;
        }
        struct socket_info *info = &socket.psi;
        if (info->soi_kind != SOCKINFO_TCP || info->soi_proto.pri_tcp.tcpsi_state != TSI_S_LISTEN) continue;
        struct in_sockinfo *ip = &info->soi_proto.pri_tcp.tcpsi_ini;
        int port = ntohs(ip->insi_lport);
        char host[INET6_ADDRSTRLEN];
        const void *addr = info->soi_family == AF_INET ? (void *)&ip->insi_laddr.ina_46.i46a_addr4 :
                                                        (void *)&ip->insi_laddr.ina_6;
        if (!port || !inet_ntop(info->soi_family, addr, host, sizeof(host))) {
            *complete = NO;
            continue;
        }
        if (!result[@(port)]) result[@(port)] = [NSMutableDictionary dictionary];
        result[@(port)][@(ip->insi_gencnt)] = @(host);
    }
    return result;
}

@implementation TCPListener {
    struct proc_bsdinfo _identity;
    Bindings *_bindings;
}

+ (NSArray<TCPListener *> *)scan:(NSArray<Project *> *)projects {
    int capacity = proc_listallpids(NULL, 0);
    if (capacity <= 0) return nil;
    NSMutableData *data = [NSMutableData data];
    int count;
    do {
        capacity += 128;
        data.length = capacity * sizeof(pid_t);
        count = proc_listallpids(data.mutableBytes, (int)data.length);
        if (count <= 0) return nil;
    } while (count >= capacity);
    pid_t *pids = data.mutableBytes;
    NSMutableArray *rows = [NSMutableArray array];
    BOOL readable = NO;
    for (int i = 0; i < count; i++) @autoreleasepool {
        pid_t pid = pids[i];
        struct proc_bsdinfo before, after;
        if (pid <= 0 || !identity(pid, &before)) continue;
        BOOL complete = NO;
        Bindings *listeners = bindings(pid, &complete);
        if (complete && pid != getpid()) readable = YES;
        if (!listeners.count) continue;
        NSString *path = executable(pid);
        NSString *cwd = directory(pid);
        if (!identity(pid, &after) || !sameProcess(before, after)) continue;
        Project *project = enclosingProject(cwd, projects);
        NSArray *ports = [listeners.allKeys sortedArrayUsingSelector:@selector(compare:)];
        uid_t uid = getuid();
        BOOL owned = complete && !protectedProcess(after) && pid > 1 && pid != getpid() && uid && uid == geteuid() &&
            before.pbi_uid == uid && before.pbi_ruid == uid && before.pbi_svuid == uid &&
            path.isAbsolutePath && ![path hasPrefix:@"/System/"] && ![path hasPrefix:@"/bin/"] &&
            ![path hasPrefix:@"/sbin/"] && (![path hasPrefix:@"/usr/"] || [path hasPrefix:@"/usr/local/"]);
        for (NSNumber *port in ports) {
            TCPListener *row = [TCPListener new];
            row->_identity = before;
            row->_pid = pid;
            row->_bindings = listeners;
            row->_port = port.intValue;
            row->_ports = ports;
            row->_executable = path;
            row->_process = path.lastPathComponent ?: @(before.pbi_comm) ?: @"Unknown";
            row->_directory = cwd;
            row->_project = project;
            row->_canStop = owned;
            NSSet *hosts = [NSSet setWithArray:listeners[port].allValues];
            row->_hosts = [hosts.allObjects sortedArrayUsingSelector:@selector(compare:)];
            [rows addObject:row];
        }
    }
    if (!readable && !rows.count) return nil;
    return [rows sortedArrayUsingComparator:^NSComparisonResult(TCPListener *a, TCPListener *b) {
        return a.port == b.port ? [@(a.pid) compare:@(b.pid)] : [@(a.port) compare:@(b.port)];
    }];
}

- (NSString *)address {
    NSString *host = self.hosts.firstObject;
    if ([self.hosts containsObject:@"127.0.0.1"] || [self.hosts containsObject:@"0.0.0.0"]) host = @"127.0.0.1";
    else if ([self.hosts containsObject:@"::1"] || [self.hosts containsObject:@"::"]) host = @"::1";
    return [NSString stringWithFormat:[host containsString:@":"] ? @"[%@]:%d" : @"%@:%d", host, self.port];
}

- (BOOL)sameListener:(TCPListener *)other {
    return other && self.port == other.port && sameProcess(_identity, other->_identity);
}

- (BOOL)matches:(NSString *)query {
    if (!query.length) return YES;
    if ([query hasPrefix:@":"]) return [@(self.port).stringValue hasPrefix:[query substringFromIndex:1]];
    NSString *text = [NSString stringWithFormat:@"%d %@ PID %d %@ %@ %@", self.port, self.process, self.pid,
        self.project.name ?: @"", [self.project.aliases componentsJoinedByString:@" "] ?: @"", self.directory ?: @""];
    return [text localizedStandardContainsString:query];
}

- (NSString *)stopWithForce:(BOOL)force {
    struct proc_bsdinfo now;
    BOOL complete = NO;
    if (!self.canStop || self.pid <= 1 || self.pid == getpid() || _identity.pbi_uid != getuid() ||
        ![self.executable isEqual:executable(self.pid)] ||
        ![_bindings isEqual:bindings(self.pid, &complete)] || !complete ||
        !identity(self.pid, &now) || !sameProcess(_identity, now) || protectedProcess(now))
        return @"Listener changed or protected";
    if (kill(self.pid, force ? SIGKILL : SIGTERM)) return @"Couldn’t signal process";
    return nil;
}

- (NSString *)outcome:(NSArray<TCPListener *> *)snapshot {
    if (!snapshot) return @"Couldn’t verify listener";
    TCPListener *remaining = nil;
    for (TCPListener *row in snapshot) {
        if ([self sameListener:row]) return [NSString stringWithFormat:@"PID %d still listening on :%d", self.pid, self.port];
        if (row.port == self.port) remaining = row;
    }
    if (remaining) return [NSString stringWithFormat:@":%d · %@ (PID %d)", self.port, remaining.process, remaining.pid];
    return [NSString stringWithFormat:@"No visible listener on :%d", self.port];
}
@end
