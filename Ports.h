#import "Project.h"

// One row per process instance and port. Scan and stop on a worker queue.
@interface TCPListener : NSObject
@property(readonly) pid_t pid;
@property(readonly) int port;
@property(readonly) NSString *process, *directory, *executable, *address;
@property(readonly) Project *project;
@property(readonly) NSArray<NSString *> *hosts;
@property(readonly) NSArray<NSNumber *> *ports;
@property(readonly) BOOL canStop;
+ (NSArray<TCPListener *> *)scan:(NSArray<Project *> *)projects;
- (BOOL)sameListener:(TCPListener *)other;
- (BOOL)matches:(NSString *)query;
- (NSString *)stopWithForce:(BOOL)force;
- (NSString *)outcome:(NSArray<TCPListener *> *)snapshot;
@end
