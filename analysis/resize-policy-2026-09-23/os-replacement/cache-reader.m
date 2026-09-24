#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <dlfcn.h>
#include <ptrauth.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        Method method = class_getInstanceMethod(NSWindow.class, NSSelectorFromString(@"_resizeFromWindowManagerWithTargetGeometry:springSettings:completion:"));
        if (!method) return 2;
        const unsigned char *code = (const unsigned char *)ptrauth_strip(method_getImplementation(method), ptrauth_key_function_pointer);
        Dl_info info = {0};
        if (!dladdr(code, &info)) return 3;
        const char *(*cachePath)(void) = dlsym(RTLD_DEFAULT, "_dyld_shared_cache_file_path");
        printf("cache=%s image=%s frame=%08x size=%08x\n", cachePath ? cachePath() : "unavailable", info.dli_fname, *(const unsigned *)(code + 0x90), *(const unsigned *)(code + 0x188));
        id endpoint = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"WMXPCInterface"), NSSelectorFromString(@"machServiceName"));
        printf("endpoint=%s\n", [endpoint UTF8String]);
        printf("layout_writeback=%08x\n", *(const unsigned *)((const unsigned char *)info.dli_fbase + 0xc9649c));
    }
    return 0;
}
