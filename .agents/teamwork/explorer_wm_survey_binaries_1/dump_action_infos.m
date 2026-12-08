#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

int main() {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        for (NSString *name in @[@"_WMWindowOrderingInfo", @"_WMOrderAllWindowsFrontActionInfo", @"_WMProposeKeyWindowActionInfo", @"_WMRemoveWindowFromUserSetActionInfo", @"_WMAssignToSpacesActionInfo", @"_WMRequestTilingPositionActionInfo", @"_WMRestoreTilingStateActionInfo", @"_WMClientResizeWindowResponseActionInfo", @"_WMWindowProcessedDisplayReconfigActionInfo"]) {
            Class cls = objc_getClass([name UTF8String]);
            printf("%s:\n", [name UTF8String]);
            unsigned int count = 0;
            Ivar *ivars = class_copyIvarList(cls, &count);
            for (unsigned int i = 0; i < count; i++) {
                printf("  ivar: %s %s\n", ivar_getTypeEncoding(ivars[i]), ivar_getName(ivars[i]));
            }
            if (ivars) free(ivars);
            Method *methods = class_copyMethodList(cls, &count);
            for (unsigned int i = 0; i < count; i++) {
                printf("  - %s\n", sel_getName(method_getName(methods[i])));
            }
            if (methods) free(methods);
        }
    }
    return 0;
}
