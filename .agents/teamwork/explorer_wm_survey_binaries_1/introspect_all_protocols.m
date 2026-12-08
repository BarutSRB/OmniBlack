#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

void dumpProtocol(Protocol *proto) {
    if (!proto) return;
    printf("\n@protocol %s\n", protocol_getName(proto));
    
    unsigned int count = 0;
    // Required instance methods
    struct objc_method_description *methods = protocol_copyMethodDescriptionList(proto, YES, YES, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  - %s (types: %s)\n", sel_getName(methods[i].name), methods[i].types);
    }
    if (methods) free(methods);
    
    // Optional instance methods
    methods = protocol_copyMethodDescriptionList(proto, NO, YES, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  @optional - %s (types: %s)\n", sel_getName(methods[i].name), methods[i].types);
    }
    if (methods) free(methods);

    // Required class methods
    methods = protocol_copyMethodDescriptionList(proto, YES, NO, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  + %s (types: %s)\n", sel_getName(methods[i].name), methods[i].types);
    }
    if (methods) free(methods);

    // Optional class methods
    methods = protocol_copyMethodDescriptionList(proto, NO, NO, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  @optional + %s (types: %s)\n", sel_getName(methods[i].name), methods[i].types);
    }
    if (methods) free(methods);

    printf("@end\n");
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        dlopen("/System/Library/PrivateFrameworks/WindowManager.framework/WindowManager", RTLD_NOW);
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW);

        unsigned int count = 0;
        Protocol * __unsafe_unretained *protocols = objc_copyProtocolList(&count);
        printf("Total loaded protocols: %u\n", count);

        NSArray *keywords = @[@"WM", @"Space", @"Stage", @"Layout", @"Transition", @"Gesture", @"Dock", @"Window", @"Tiling", @"Strip", @"Expose"];
        for (unsigned int i = 0; i < count; i++) {
            NSString *pname = [NSString stringWithUTF8String:protocol_getName(protocols[i])];
            for (NSString *kw in keywords) {
                if ([pname rangeOfString:kw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                    dumpProtocol(protocols[i]);
                    break;
                }
            }
        }
        if (protocols) free(protocols);
    }
    return 0;
}
