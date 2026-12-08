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
        SEL sel = sel_registerName("actionForUpdatingWindow:updatedProperties:fences:");
        
        typedef id (*UpdFunc)(id, SEL, id, uint64_t, NSSet*);
        UpdFunc f = (UpdFunc)objc_msgSend;
        id a = f(cls, sel, [[DummyCopy alloc] init], 0x1, [NSSet set]);
        
        SEL selType = sel_registerName("actionType");
        typedef NSInteger (*TypeFunc)(id, SEL);
        NSLog(@"UpdatingWindow: %ld", ((TypeFunc)objc_msgSend)(a, selType));
    }
    return 0;
}
