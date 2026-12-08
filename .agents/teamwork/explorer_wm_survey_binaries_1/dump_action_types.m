#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

int main() {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        Class cls = objc_getClass("WMWindowTransactionAction");
        
        NSArray *methods = @[
            @"actionForCreatingWindow:fences:",
            @"actionForDestroyingWindow:fences:",
            @"actionForOrderingAllWindowsFrontWithFences:",
            @"actionForHidingApplicationWithFences:",
            @"actionForUnhidingApplicationWithFences:",
            @"actionForCyclingWindowsForwardWithFences:",
            @"actionForCyclingWindowsBackwardWithFences:",
            @"actionForStartingLoginTransitionWithFences:",
            @"actionForFinishingLoginTransitionWithFences:",
            @"actionForFinishingRestorationWithFences:",
            @"actionForBeginningTerminationWithFences:",
            @"actionForCancellingTerminationWithFences:",
            @"actionForWillEnterFullscreen:fences:",
            @"actionForDidEnterFullscreen:fences:",
            @"actionForClearDisplayAffinityForWindows:fences:",
            @"actionForResetSpacesForWindows:fences:"
        ];
        
        for (NSString *selStr in methods) {
            SEL sel = NSSelectorFromString(selStr);
            NSMethodSignature *sig = [cls methodSignatureForSelector:sel];
            if (!sig) continue;
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            [inv setTarget:cls];
            [inv setSelector:sel];
            
            NSSet *fences = [NSSet set];
            if ([sig numberOfArguments] == 3) {
                [inv setArgument:&fences atIndex:2];
            } else if ([sig numberOfArguments] == 4) {
                id dummy = nil;
                [inv setArgument:&dummy atIndex:2];
                [inv setArgument:&fences atIndex:3];
            }
            [inv invoke];
            id action = nil;
            [inv getReturnValue:&action];
            
            if (action) {
                SEL selType = sel_registerName("actionType");
                typedef NSInteger (*TypeFunc)(id, SEL);
                NSInteger t = ((TypeFunc)objc_msgSend)(action, selType);
                printf("%-45s -> %ld\n", [selStr UTF8String], (long)t);
            }
        }
    }
    return 0;
}
