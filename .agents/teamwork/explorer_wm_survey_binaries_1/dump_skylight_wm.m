#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

void dumpProto(Protocol *p) {
    if (!p) return;
    printf("\n@protocol %s\n", protocol_getName(p));
    unsigned int count = 0;
    struct objc_method_description *m = protocol_copyMethodDescriptionList(p, YES, YES, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  - %s (%s)\n", sel_getName(m[i].name), m[i].types);
    }
    if (m) free(m);
    m = protocol_copyMethodDescriptionList(p, NO, YES, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  @optional - %s (%s)\n", sel_getName(m[i].name), m[i].types);
    }
    if (m) free(m);
    printf("@end\n");
}

void dumpCls(Class c) {
    if (!c) return;
    printf("\n@interface %s : %s\n", class_getName(c), class_getName(class_getSuperclass(c)));
    unsigned int count = 0;
    Ivar *iv = class_copyIvarList(c, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  %s %s (offset: %td)\n", ivar_getTypeEncoding(iv[i]), ivar_getName(iv[i]), ivar_getOffset(iv[i]));
    }
    if (iv) free(iv);
    Method *m = class_copyMethodList(c, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  - %s (%s)\n", sel_getName(method_getName(m[i])), method_getTypeEncoding(m[i]));
    }
    if (m) free(m);
    Class meta = object_getClass((id)c);
    m = class_copyMethodList(meta, &count);
    for (unsigned int i = 0; i < count; i++) {
        printf("  + %s (%s)\n", sel_getName(method_getName(m[i])), method_getTypeEncoding(m[i]));
    }
    if (m) free(m);
    printf("@end\n");
}

int main() {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW);
        NSArray *protos = @[@"SLSSpaceWindowManagerDelegate", @"WMSpaceWindowManagerDelegate"];
        for (NSString *s in protos) {
            dumpProto(objc_getProtocol([s UTF8String]));
        }
        NSArray *classes = @[@"SLSSpaceWindowManager", @"SLSWindowManagerDragContext", @"SLSWindowManagerSpace", @"SLSWindowManagerFullscreenTileSpace"];
        for (NSString *s in classes) {
            dumpCls(objc_getClass([s UTF8String]));
        }
    }
    return 0;
}
