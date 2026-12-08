#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

int main() {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        Class cls = objc_getClass("WMStage");
        SEL selInit = sel_registerName("initWithFrame:safeArea:style:");
        typedef id (*InitFunc)(id, SEL, CGRect, CGRect, NSUInteger);
        InitFunc initFn = (InitFunc)objc_msgSend;
        
        id s0 = initFn([cls alloc], selInit, CGRectMake(0,0,1920,1080), CGRectMake(0,0,1920,1055), 0);
        id s1 = initFn([cls alloc], selInit, CGRectMake(0,0,200,1080), CGRectMake(0,0,200,1055), 1);
        NSLog(@"s0 description: %@", [s0 description]);
        NSLog(@"s1 description: %@", [s1 description]);
    }
    return 0;
}
