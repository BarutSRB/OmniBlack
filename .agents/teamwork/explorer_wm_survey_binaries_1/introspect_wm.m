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

    printf("@end\n");
}

void dumpClass(Class cls) {
    if (!cls) return;
    printf("\n@interface %s : %s\n", class_getName(cls), class_getName(class_getSuperclass(cls)));
    
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList(cls, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  %s %s (offset: %td)\n", ivar_getTypeEncoding(ivars[i]), ivar_getName(ivars[i]), ivar_getOffset(ivars[i]));
    }
    if (ivars) free(ivars);
    
    Method *methods = class_copyMethodList(cls, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  - %s (types: %s)\n", sel_getName(method_getName(methods[i])), method_getTypeEncoding(methods[i]));
    }
    if (methods) free(methods);

    Class meta = object_getClass((id)cls);
    methods = class_copyMethodList(meta, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  + %s (types: %s)\n", sel_getName(method_getName(methods[i])), method_getTypeEncoding(methods[i]));
    }
    if (methods) free(methods);

    printf("@end\n");
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        void *h1 = dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        void *h2 = dlopen("/System/Library/PrivateFrameworks/WindowManager.framework/WindowManager", RTLD_NOW);
        printf("Loaded WindowManagement: %p, WindowManager: %p\n", h1, h2);

        NSArray *protoNames = @[
            @"WMXPCServerInterface", @"WMXPCClientInterface",
            @"SLSSpaceWindowManagerDelegate", @"WMSpaceWindowManagerDelegate"
        ];
        for (NSString *name in protoNames) {
            Protocol *p = objc_getProtocol([name UTF8String]);
            dumpProtocol(p);
        }

        NSArray *classNames = @[
            @"WMClientWindowManager", @"WMStage", @"WMWindowTransaction",
            @"WMWindowTransactionAction", @"WMXPCInterface", @"WMXPCWindowTransaction",
            @"WMXPCWindowTransactionAction", @"WMWindowPropertySnapshot",
            @"_WMMutableSpringAnimationSettings", @"_WMSpringAnimationSettings",
            @"_WMWindowTilingState", @"_WMWindowShadowProperties"
        ];
        for (NSString *name in classNames) {
            Class cls = objc_getClass([name UTF8String]);
            dumpClass(cls);
        }
    }
    return 0;
}
