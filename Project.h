#import <Foundation/Foundation.h>

@interface Project : NSObject
@property(readonly) NSString *root, *name, *icon;
@property(readonly) NSArray<NSString *> *aliases;
@property(readonly) NSArray<NSDictionary *> *commands;
@property(readonly) NSData *fingerprint;
+ (NSArray<Project *> *)discover:(NSArray<NSString *> *)directories;
+ (instancetype)load:(NSString *)root;
- (void)performCommand:(NSDictionary *)command;
@end
