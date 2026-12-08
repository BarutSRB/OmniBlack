#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

int main() {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        Class cls = objc_getClass("_WMResizeTargetGeometry");
        Class meta = object_getClass((id)cls);
        unsigned int count = 0;
        Method *methods = class_copyMethodList(meta, &count);
        for (unsigned int i = 0; i < count; i++) {
            printf("  + %s\n", sel_getName(method_getName(methods[i])));
        }
        if (methods) free(methods);
    }
    return 0;
}
