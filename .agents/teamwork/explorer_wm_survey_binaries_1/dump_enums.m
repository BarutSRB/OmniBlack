#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef NSString *(*NSStringFromWMWindowTilingPositionFunc)(NSInteger pos);
typedef NSString *(*NSStringFromWMContentsGravityFunc)(NSInteger grav);

int main() {
    @autoreleasepool {
        void *h = dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement", RTLD_NOW);
        NSStringFromWMWindowTilingPositionFunc fTiling = (NSStringFromWMWindowTilingPositionFunc)dlsym(h, "NSStringFromWMWindowTilingPosition");
        NSStringFromWMContentsGravityFunc fGravity = (NSStringFromWMContentsGravityFunc)dlsym(h, "NSStringFromWMContentsGravity");
        
        printf("--- WMWindowTilingPosition ---\n");
        if (fTiling) {
            for (NSInteger i = 0; i <= 20; i++) {
                NSString *s = fTiling(i);
                if (s) {
                    printf("  %ld -> %s\n", (long)i, [s UTF8String]);
                }
            }
        }
        
        printf("--- WMContentsGravity ---\n");
        if (fGravity) {
            for (NSInteger i = 0; i <= 20; i++) {
                NSString *s = fGravity(i);
                if (s) {
                    printf("  %ld -> %s\n", (long)i, [s UTF8String]);
                }
            }
        }
    }
    return 0;
}
