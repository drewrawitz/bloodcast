#import <Foundation/Foundation.h>

@interface AudioDevice : NSObject
@property(copy) NSString *name, *uid;
@property BOOL input, current;
- (BOOL)matches:(NSString *)query;
@end

// Core Audio may wait for drivers. Call these on a worker queue.
@interface AudioDevices : NSObject
+ (NSArray<AudioDevice *> *)available;
+ (BOOL)selectDevice:(AudioDevice *)device;
@end
