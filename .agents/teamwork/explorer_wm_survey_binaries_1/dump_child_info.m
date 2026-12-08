#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

int main() {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        for (NSString *name in @[@"_WMWindowChildInfo", @"_WMWindowDesktopIconRectInfo"]) {
            Class cls = objc_getClass([name UTF8String]);
            printf("%s:\n", [name UTF8String]);
            unsigned int count = 0;
            Method *methods = class_copyMethodList(cls, &count);
            for (unsigned int i = 0; i < count; i++) {
                printf("  - %s (%s)\n", sel_getName(method_getName(methods[i])), method_getTypeEncoding(methods[i]));
            }
            if (methods) free(methods);
            Ivar *ivars = class_copyIvarList(cls, &count);
            for (unsigned int i = 0; i < count; i++) {
                printf("  ivar: %s %s\n", ivar_getTypeEncoding(ivars[i]), ivar_getName(ivars[i]));
            }
            if (ivars) free(ivars);
        }
    }
    return 0;
}
