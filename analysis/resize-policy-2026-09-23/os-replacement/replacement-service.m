#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import <mach/message.h>
#import <bsm/libbsm.h>
#import <fcntl.h>
#import <sys/stat.h>

@interface NSObject (SPI)
+ (id)listenerWithConfigurator:(void (^)(id))block;
+ (id)serviceInterface;
+ (id)currentContext;
+ (id)targetGeometryWithFrame:(CGRect)frame contentsGravity:(long)gravity disableScreenConstraining:(BOOL)disable;
- (id)initWithRequestID:(id)requestID windowID:(id)windowID targetGeometry:(id)geometry springSettings:(id)spring requiresResponse:(BOOL)response;
- (void)setDomain:(id)value;
- (void)setService:(id)value;
- (void)setDelegate:(id)value;
- (void)setInterface:(id)value;
- (void)setInterfaceTarget:(id)value;
- (void)setTargetQueue:(dispatch_queue_t)queue;
- (void)setActivationHandler:(void (^)(id))block;
- (void)setInvalidationHandler:(void (^)(id))block;
- (void)setInterruptionHandler:(void (^)(id))block;
- (void)configureConnection:(void (^)(id))block;
- (void)activate;
- (void)invalidate;
- (id)remoteTarget;
- (id)remoteToken;
- (audit_token_t)realToken;
- (id)endpoint;
- (void)performResizeWindowRequest:(id)request;
- (CGRect)frame;
- (id)windowID;
- (id)targetGeometry;
- (NSArray *)actions;
- (id)properties;
- (id)windowIdentifier;
- (unsigned int)cgWindowID;
- (long)actionType;
- (id)clientResizeWindowResponseActionInfo;
- (id)requestID;
@end

static NSMutableArray *clients;
static id retainedListener;
static id retainedDelegate;
static dispatch_source_t controlSource;
static NSMutableData *controlBuffer;

@interface Client : NSObject
@property(nonatomic) id connection;
@property(nonatomic) pid_t pid;
@property(nonatomic) NSMutableDictionary<NSNumber *,NSString *> *windows;
@property(nonatomic) BOOL active;
@end
@implementation Client
- (void)handleXPCWindowTransaction:(id)transaction completionHandler:(void (^)(NSError *))completion {
    for(id action in [transaction actions]) {
        id snapshot=[action properties];
        unsigned int wid=[snapshot cgWindowID]; NSString *identifier=[snapshot windowIdentifier];
        if(wid && identifier.length) {
            self.windows[@(wid)]=identifier;
            CGRect frame=[snapshot frame];
            printf("snapshot pid=%d wid=%u id=%s frame=%.0f,%.0f,%.0f,%.0f type=%ld\n",self.pid,wid,identifier.UTF8String,frame.origin.x,frame.origin.y,frame.size.width,frame.size.height,[action actionType]);
        }
        id response=[action clientResizeWindowResponseActionInfo];
        if(response) printf("resize_response pid=%d request=%s\n",self.pid,[[response requestID] UTF8String]);
    }
    printf("observed_transaction_ack pid=%d actions=%lu prototype_not_full_windowmanager\n",self.pid,(unsigned long)[[transaction actions] count]);
    completion(nil);
}
- (void)retrieveStagesWithReply:(void (^)(NSDictionary *,NSError *))reply { reply(@{},nil); }
- (void)proposeKeyWindowWithInfo:(id)info reply:(void (^)(NSString *, NSError *))reply { (void)info; reply(nil,[NSError errorWithDomain:@"ResearchTransportUnsupported" code:1 userInfo:nil]); }
- (void)proposeMainWindowWithInfo:(id)info reply:(void (^)(NSString *, NSError *))reply { (void)info; reply(nil,[NSError errorWithDomain:@"ResearchTransportUnsupported" code:1 userInfo:nil]); }
- (void)notifyClickDidEndOnDesktopBackgroundWindow:(id)unused { (void)unused; }
- (void)performAsynchronousBridgedWindowManagementOperation:(id)operation { printf("unsupported_async_bridged=%s\n",[[operation description] UTF8String]); }
- (void)performSynchronousBridgedWindowManagementOperation:(id)operation replyHandler:(void (^)(id, NSError *))reply { printf("unsupported_sync_bridged=%s\n",[[operation description] UTF8String]); reply(nil,[NSError errorWithDomain:@"ResearchTransportUnsupported" code:2 userInfo:nil]); }
@end

@interface Listener : NSObject
@end
@implementation Listener
- (void)listener:(id)listener didReceiveConnection:(id)connection withContext:(id)context {
    (void)listener;(void)context;
    dispatch_async(dispatch_get_main_queue(),^{
        Client *client=[Client new]; client.connection=connection; client.pid=audit_token_to_pid([[connection remoteToken] realToken]); client.windows=[NSMutableDictionary new];
        [clients addObject:client];
        printf("accepted pid=%d\n",client.pid);
        __weak Client *weakClient=client;
        [connection configureConnection:^(id c) {
            [c setInterface:[NSClassFromString(@"WMXPCInterface") serviceInterface]];
            [c setInterfaceTarget:client];
            [c setTargetQueue:dispatch_get_main_queue()];
            [c setActivationHandler:^(id active){(void)active;weakClient.active=YES;printf("activated pid=%d\n",weakClient.pid);}];
            [c setInvalidationHandler:^(id unused){(void)unused;Client *strong=weakClient;printf("invalidated pid=%d\n",strong.pid);strong.active=NO;strong.connection=nil;[clients removeObject:strong];}];
            [c setInterruptionHandler:^(id unused){(void)unused;weakClient.active=NO;printf("interrupted pid=%d\n",weakClient.pid);}];
        }];
        [connection activate];
    });
}
@end

static void command(NSString *line) {
    NSError *error=nil; id value=[NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:&error];
    if(![value isKindOfClass:NSDictionary.class]) { puts("command_invalid_json");return;}
    NSDictionary *object=value; pid_t pid=[object[@"pid"] intValue]; unsigned int wid=[object[@"wid"] unsignedIntValue];
    NSArray *rect=object[@"frame"];
    if(pid<=0 || !wid || ![rect isKindOfClass:NSArray.class] || rect.count!=4) {puts("command_invalid_identity_or_frame");return;}
    CGRect frame=CGRectMake([rect[0] doubleValue],[rect[1] doubleValue],[rect[2] doubleValue],[rect[3] doubleValue]);
    if(!isfinite(frame.origin.x)||!isfinite(frame.origin.y)||!isfinite(frame.size.width)||!isfinite(frame.size.height)||frame.size.width<=0||frame.size.height<=0) {puts("command_invalid_frame");return;}
    Client *matched=nil;NSString *identifier=nil;
    for(Client *client in clients)if(client.pid==pid && client.active && client.windows[@(wid)]) {if(matched){puts("command_ambiguous_identity");return;}matched=client;identifier=client.windows[@(wid)];}
    if(!matched) {printf("command_unmapped pid=%d wid=%u\n",pid,wid);return;}
    NSString *requestID=NSUUID.UUID.UUIDString;
    id geometry=[NSClassFromString(@"_WMResizeTargetGeometry") targetGeometryWithFrame:frame contentsGravity:8 disableScreenConstraining:YES];
    id request=[[NSClassFromString(@"_WMClientResizeWindowRequest") alloc] initWithRequestID:requestID windowID:identifier targetGeometry:geometry springSettings:nil requiresResponse:YES];
    [[matched.connection remoteTarget] performResizeWindowRequest:request];
    printf("sent pid=%d wid=%u id=%s request=%s frame=%.0f,%.0f,%.0f,%.0f\n",pid,wid,identifier.UTF8String,requestID.UTF8String,frame.origin.x,frame.origin.y,frame.size.width,frame.size.height);
}

int main(int argc,char **argv){@autoreleasepool{
    setbuf(stdout,NULL);
    if(argc!=2)return 64;
    if(!dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/WindowManagement",RTLD_NOW))return 65;
    const char *path=argv[1]; struct stat status;if(lstat(path,&status)!=0 || !S_ISFIFO(status.st_mode) || status.st_uid!=getuid())return 66;
    int fd=open(path,O_RDWR|O_NONBLOCK|O_NOFOLLOW);if(fd<0)return 66;
    clients=[NSMutableArray new];controlBuffer=[NSMutableData new];retainedDelegate=[Listener new];
    controlSource=dispatch_source_create(DISPATCH_SOURCE_TYPE_READ,(uintptr_t)fd,0,dispatch_get_main_queue());
    dispatch_source_set_event_handler(controlSource,^{
        char buffer[4096];ssize_t count;while((count=read(fd,buffer,sizeof(buffer)))>0)[controlBuffer appendBytes:buffer length:(NSUInteger)count];
        if(controlBuffer.length>16384){[controlBuffer setLength:0];puts("command_buffer_overflow");return;}
        while(controlBuffer.length){const void *newline=memchr(controlBuffer.bytes,'\n',controlBuffer.length);if(!newline)break;NSUInteger length=(const char*)newline-(const char*)controlBuffer.bytes;NSData *line=[controlBuffer subdataWithRange:NSMakeRange(0,length)];[controlBuffer replaceBytesInRange:NSMakeRange(0,length+1) withBytes:NULL length:0];command([[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding]);}
    });dispatch_resume(controlSource);
    retainedListener=[NSClassFromString(@"BSServiceConnectionListener") listenerWithConfigurator:^(id c){[c setDomain:@"org.omniblack.wmprobe"];[c setService:@"com.apple.windowmanager.app-service"];[c setDelegate:retainedDelegate];}];
    [retainedListener activate];printf("ready endpoint=%s\n",[[[retainedListener endpoint] description] UTF8String]);
    [[NSRunLoop currentRunLoop] run];return 0;
}}
