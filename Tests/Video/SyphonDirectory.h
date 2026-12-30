#pragma once
#import <Foundation/Foundation.h>

@interface SyphonServerDirectory : NSObject
+ (instancetype)sharedDirectory;
- (NSArray *)serversMatchingName:(NSString *)name appName:(NSString *)appName;
@end
