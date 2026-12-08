#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

int main() {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        Class cls = objc_getClass("WMWindowPropertySnapshot");
        
        NSArray *props = @[
            @"setFrame:", @"setWindowLevel:", @"setCGWindowID:", @"setTitle:",
            @"setType:", @"setTypeIdentifier:", @"setPresentationMode:",
            @"setPersistentIdentifier:", @"setCornerRadius:", @"setBottomMargin:",
            @"setStyleMask:", @"setExplicitCollectionBehavior:",
            @"setImplicitCollectionBehavior:", @"setTags:", @"setChildWindowInfos:",
            @"setUnmanagedFrame:", @"setDesktopIconRects:", @"setDisplayChangeSeed:",
            @"setFrameEventTime:", @"setShadowProperties:"
        ];
        
        for (NSString *selStr in props) {
            id obj = [[cls alloc] initWithWindowIdentifier:@"test"];
            SEL sel = NSSelectorFromString(selStr);
            NSMethodSignature *sig = [obj methodSignatureForSelector:sel];
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            [inv setTarget:obj];
            [inv setSelector:sel];
            
            const char *argType = [sig getArgumentTypeAtIndex:2];
            if (strcmp(argType, @encode(CGRect)) == 0) {
                CGRect r = CGRectMake(0,0,10,10);
                [inv setArgument:&r atIndex:2];
            } else if (strcmp(argType, @encode(int)) == 0) {
                int val = 1;
                [inv setArgument:&val atIndex:2];
            } else if (strcmp(argType, @encode(unsigned int)) == 0) {
                unsigned int val = 1;
                [inv setArgument:&val atIndex:2];
            } else if (strcmp(argType, @encode(uint64_t)) == 0 || strcmp(argType, @encode(unsigned long)) == 0) {
                uint64_t val = 1;
                [inv setArgument:&val atIndex:2];
            } else if (strcmp(argType, @encode(double)) == 0) {
                double val = 1.0;
                [inv setArgument:&val atIndex:2];
            } else if (strcmp(argType, @encode(id)) == 0) {
                id val = @"test";
                [inv setArgument:&val atIndex:2];
            }
            [inv invoke];
            
            SEL selValid = sel_registerName("validProperties");
            typedef uint64_t (*ValidFunc)(id, SEL);
            uint64_t valid = ((ValidFunc)objc_msgSend)(obj, selValid);
            printf("%-35s -> 0x%llx (bit %d)\n", [selStr UTF8String], valid, __builtin_ctzll(valid));
        }
    }
    return 0;
}
