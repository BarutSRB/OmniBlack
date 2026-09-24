#import <Foundation/Foundation.h>
#import <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>

static void inspect(AXUIElementRef element, unsigned depth) {
    if (depth > 5) return;
    CFTypeRef role = NULL, position = NULL, size = NULL, children = NULL;
    AXUIElementCopyAttributeValue(element, kAXRoleAttribute, &role);
    AXUIElementCopyAttributeValue(element, kAXPositionAttribute, &position);
    AXUIElementCopyAttributeValue(element, kAXSizeAttribute, &size);
    CGPoint point = {0};
    CGSize dimensions = {0};
    BOOL valid = position && size && CFGetTypeID(position) == AXValueGetTypeID() && CFGetTypeID(size) == AXValueGetTypeID();
    if (valid) {
        valid = AXValueGetValue(position, kAXValueCGPointType, &point) && AXValueGetValue(size, kAXValueCGSizeType, &dimensions);
    }
    if (role && valid) printf("NODE depth=%u role=%s frame=%.3f,%.3f,%.3f,%.3f\n", depth, [(__bridge NSString *)role UTF8String], point.x, point.y, dimensions.width, dimensions.height);
    if (depth < 5 && AXUIElementCopyAttributeValue(element, kAXChildrenAttribute, &children) == kAXErrorSuccess && CFGetTypeID(children) == CFArrayGetTypeID()) {
        CFIndex count = CFArrayGetCount(children);
        for (CFIndex i = 0; i < MIN(count, 80); ++i) inspect((AXUIElementRef)CFArrayGetValueAtIndex(children, i), depth + 1);
    }
    if (role) CFRelease(role);
    if (position) CFRelease(position);
    if (size) CFRelease(size);
    if (children) CFRelease(children);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        pid_t pid = atoi(argv[1]);
        if (pid <= 0) return 2;
        AXError (*getWindow)(AXUIElementRef, uint32_t *) = dlsym(RTLD_DEFAULT, "_AXUIElementGetWindow");
        if (!getWindow) return 3;
        AXUIElementRef app = AXUIElementCreateApplication(pid);
        CFTypeRef windows = NULL;
        AXError result = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &windows);
        printf("APPLICATION pid=%d error=%d\n", pid, result);
        if (result || !windows) { CFRelease(app); return 4; }
        for (CFIndex i = 0; i < CFArrayGetCount(windows); i++) {
            AXUIElementRef window = (AXUIElementRef)CFArrayGetValueAtIndex(windows, i);
            uint32_t identifier = 0;
            result = getWindow(window, &identifier);
            if (result) continue;
            printf("WINDOW id=%u\n", identifier);
            inspect(window, 0);
        }
        CFRelease(windows);
        CFRelease(app);
    }
    return 0;
}
