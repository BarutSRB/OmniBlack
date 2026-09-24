#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <stdatomic.h>
#import <stdint.h>

@protocol TileRemote
- (void)xpcTileWindow:(id)request completion:(void (^)(NSError *))completion;
@end

@interface TileCoder : NSCoder
@property(nonatomic) uint32_t windowID;
@property(nonatomic, copy) NSString *position;
@end
@implementation TileCoder
- (BOOL)allowsKeyedCoding { return YES; }
- (BOOL)requiresSecureCoding { return YES; }
- (BOOL)containsValueForKey:(NSString *)key { return [key isEqualToString:@"WMXPCTILPOS"] || [key isEqualToString:@"WMXPCTILTAR"]; }
- (id)decodeObjectOfClass:(Class)c forKey:(NSString *)key {
    if (c != NSData.class) return nil;
    NSDictionary *value;
    if ([key isEqualToString:@"WMXPCTILPOS"]) value = @{self.position: @{}};
    else if ([key isEqualToString:@"WMXPCTILTAR"]) value = @{@"window": @{@"_0": @(self.windowID)}};
    else return nil;
    return [NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
}
@end

static void printEntitlements(void) {
    void *security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW);
    CFTypeRef (*create)(CFAllocatorRef) = dlsym(security, "SecTaskCreateFromSelf");
    CFTypeRef (*copy)(CFTypeRef,CFStringRef,CFErrorRef *) = dlsym(security, "SecTaskCopyValueForEntitlement");
    if (!create || !copy) { puts("entitlements=unavailable"); return; }
    CFTypeRef task = create(NULL);
    for (NSString *key in @[@"com.apple.private.windowmanager", @"com.apple.private.windowmanager.spacemanagement"]) {
        id value = CFBridgingRelease(copy(task, (__bridge CFStringRef)key, NULL));
        printf("entitlement %s=%s\n", key.UTF8String, value ? [value description].UTF8String : "absent");
    }
    if (task) CFRelease(task);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 4 || (strcmp(argv[1], "--prepare") && strcmp(argv[1], "--send"))) {
            fprintf(stderr, "usage: admin-tile --prepare|--send fixtureWindowID left|right|topLeft|topRight|bottomLeft|bottomRight|fill|untile\n"); return 64;
        }
        char *end = NULL; unsigned long long number = strtoull(argv[2], &end, 10);
        if (!number || number > UINT32_MAX || !end || *end) return 64;
        NSString *position = @(argv[3]);
        if (![@[@"left", @"right", @"topLeft", @"topRight", @"bottomLeft", @"bottomRight", @"fill", @"untile"] containsObject:position]) return 64;
        if (!dlopen("/System/Library/PrivateFrameworks/WindowManager.framework/WindowManager", RTLD_NOW)) { fprintf(stderr, "%s\n",dlerror()); return 65; }
        Class requestClass = NSClassFromString(@"WindowManager.WindowManagerXPCTilingPositionRequest");
        Protocol *serverProtocol = objc_getProtocol("WindowManager.AgentXPCProxyServerInterface");
        if (!requestClass || !serverProtocol) return 65;
        TileCoder *coder = [TileCoder new]; coder.windowID = (uint32_t)number; coder.position = position;
        id request = [(id)[requestClass alloc] initWithCoder:coder];
        if (!request) { puts("request_decode_failed"); return 65; }
        NSError *error = nil;
        NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:request requiringSecureCoding:YES error:&error];
        id checked = [NSKeyedUnarchiver unarchivedObjectOfClass:requestClass fromData:archive error:&error];
        if (!checked || error) { fprintf(stderr, "codec_error=%s\n",error.description.UTF8String); return 65; }
        printEntitlements();
        printf("request window=%u position=%s class=%s secureArchiveBytes=%lu\n", coder.windowID, position.UTF8String, class_getName(requestClass), (unsigned long)archive.length);
        if (!strcmp(argv[1], "--prepare")) { puts("prepared_no_connection_no_request"); return 0; }
        NSXPCInterface *serverInterface = [NSXPCInterface interfaceWithProtocol:serverProtocol];
        [serverInterface setClasses:[NSSet setWithObjects:requestClass, NSDictionary.class, NSMutableDictionary.class, NSString.class, NSNumber.class, NSData.class, NSNull.class, nil] forSelector:@selector(xpcTileWindow:completion:) argumentIndex:0 ofReply:NO];
        NSXPCConnection *connection = [[NSXPCConnection alloc] initWithMachServiceName:@"com.apple.windowmanager.external" options:0];
        connection.remoteObjectInterface = serverInterface;
        dispatch_semaphore_t finished = dispatch_semaphore_create(0);
        __block atomic_int outcome; atomic_init(&outcome, -1);
        void (^finish)(int, NSString *) = ^(int code, NSString *message) {
            int expected = -1;
            if (atomic_compare_exchange_strong(&outcome, &expected, code)) { printf("%s\n",message.UTF8String); fflush(stdout); dispatch_semaphore_signal(finished); }
        };
        connection.invalidationHandler = ^{ finish(3, @"connection_invalidated_before_reply"); };
        connection.interruptionHandler = ^{ finish(4, @"connection_interrupted_before_reply"); };
        [connection resume];
        id<TileRemote> proxy = [connection remoteObjectProxyWithErrorHandler:^(NSError *e){ finish(2, [@"remote_error=" stringByAppendingString:e.description]); }];
        [proxy xpcTileWindow:checked completion:^(NSError *e){ finish(e ? 1 : 0, e ? [@"reply_error=" stringByAppendingString:e.description] : @"reply_success_native_geometry_not_yet_verified"); }];
        if (dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 8*NSEC_PER_SEC))) finish(5, @"external_reply_deadline_exceeded_no_success_claim");
        [connection invalidate];
        return atomic_load(&outcome);
    }
}
