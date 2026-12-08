#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

int main() {
    @autoreleasepool {
        void *h = dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        Class cls = objc_getClass("WMStage");
        SEL selInit = sel_registerName("initWithFrame:style:");
        typedef id (*InitFunc)(id, SEL, CGRect, NSUInteger);
        InitFunc initFn = (InitFunc)objc_msgSend;
        
        id stage0 = initFn([cls alloc], selInit, CGRectMake(0,0,100,100), 0);
        id stage1 = initFn([cls alloc], selInit, CGRectMake(0,0,100,100), 1);
        id stage2 = initFn([cls alloc], selInit, CGRectMake(0,0,100,100), 2);
        
        SEL selStyle = sel_registerName("style");
        typedef NSUInteger (*StyleFunc)(id, SEL);
        StyleFunc styleFn = (StyleFunc)objc_msgSend;
        
        NSLog(@"stage0: %@, style=%lu", stage0, styleFn(stage0, selStyle));
        NSLog(@"stage1: %@, style=%lu", stage1, styleFn(stage1, selStyle));
        NSLog(@"stage2: %@, style=%lu", stage2, styleFn(stage2, selStyle));
    }
    return 0;
}
