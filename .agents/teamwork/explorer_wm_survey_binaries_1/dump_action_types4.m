#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

@interface DummyCopy : NSObject <NSCopying>
@end
@implementation DummyCopy
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

int main() {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        Class cls = objc_getClass("WMWindowTransactionAction");
        SEL sel1 = sel_registerName("actionForWillExitFullscreen:toSpace:fences:");
        SEL sel2 = sel_registerName("actionForDidExitFullscreen:toSpace:fences:");
        
        typedef id (*ExitFunc)(id, SEL, NSArray*, uint64_t, NSSet*);
        ExitFunc f1 = (ExitFunc)objc_msgSend;
        id a1 = f1(cls, sel1, @[@1], 1, [NSSet set]);
        id a2 = f1(cls, sel2, @[@1], 1, [NSSet set]);
        
        SEL selType = sel_registerName("actionType");
        typedef NSInteger (*TypeFunc)(id, SEL);
        NSLog(@"WillExit: %ld, DidExit: %ld", ((TypeFunc)objc_msgSend)(a1, selType), ((TypeFunc)objc_msgSend)(a2, selType));
    }
    return 0;
}
