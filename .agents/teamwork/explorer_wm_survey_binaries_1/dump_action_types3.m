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
        
        NSArray *methods = @[
            @"actionForOrderingWindowWithInfo:fences:",
            @"actionForReplacingWindowSetWindowWithInfo:fences:",
            @"actionForRemoveWindowFromUserSetActionInfo:fences:",
            @"actionForAssignToSpacesActionInfo:fences:",
            @"actionForRequestTilingPositionActionInfo:fences:",
            @"actionForRestoreTilingStateActionInfo:fences:",
            @"actionForClientResizeWindowResponseActionInfo:fences:",
            @"actionForWindowProcessedDisplayReconfigActionInfo:fences:",
            @"actionForMiniaturizingWindows:fences:",
            @"actionForDeminiaturizingWindows:fences:",
            @"actionForProposingKeyWindowWithInfo:fences:",
            @"actionForProposingMainWindowWithInfo:fences:"
        ];
        
        for (NSString *selStr in methods) {
            SEL sel = NSSelectorFromString(selStr);
            NSMethodSignature *sig = [cls methodSignatureForSelector:sel];
            if (!sig) continue;
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            [inv setTarget:cls];
            [inv setSelector:sel];
            
            id dummy = [[DummyCopy alloc] init];
            NSSet *fences = [NSSet set];
            [inv setArgument:&dummy atIndex:2];
            [inv setArgument:&fences atIndex:3];
            
            @try {
                [inv invoke];
                id action = nil;
                [inv getReturnValue:&action];
                if (action) {
                    SEL selType = sel_registerName("actionType");
                    typedef NSInteger (*TypeFunc)(id, SEL);
                    NSInteger t = ((TypeFunc)objc_msgSend)(action, selType);
                    printf("%-50s -> %ld\n", [selStr UTF8String], (long)t);
                }
            } @catch (NSException *e) {
                printf("%-50s -> exception %s\n", [selStr UTF8String], [[e reason] UTF8String]);
            }
        }
    }
    return 0;
}
