#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

int main() {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        Class cls = objc_getClass("WMXPCInterface");
        NSLog(@"machServiceName: %@", [cls performSelector:@selector(machServiceName)]);
        NSLog(@"bsServiceDomain: %@", [cls performSelector:@selector(bsServiceDomain)]);
        NSLog(@"bsAppServiceIdentifier: %@", [cls performSelector:@selector(bsAppServiceIdentifier)]);
        NSLog(@"machServiceLaunchNotificationName: %@", [cls performSelector:@selector(machServiceLaunchNotificationName)]);
    }
    return 0;
}
