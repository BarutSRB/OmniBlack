#import <Foundation/Foundation.h>
#import <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>
static void report(AXUIElementRef w, uint32_t wid) {
    CFTypeRef p=NULL,s=NULL;
    AXError ep=AXUIElementCopyAttributeValue(w,kAXPositionAttribute,&p);
    AXError es=AXUIElementCopyAttributeValue(w,kAXSizeAttribute,&s);
    CGPoint point={0};CGSize size={0};
    if(p)AXValueGetValue(p,kAXValueCGPointType,&point);
    if(s)AXValueGetValue(s,kAXValueCGSizeType,&size);
    printf("WINDOW id=%u position_error=%d size_error=%d frame=%.3f,%.3f,%.3f,%.3f\n",wid,ep,es,point.x,point.y,size.width,size.height);
    if(p)CFRelease(p);if(s)CFRelease(s);
}
int main(int argc,char **argv){@autoreleasepool{
    if(argc!=2&&argc!=5&&argc!=7)return 2;
    pid_t pid=atoi(argv[1]);if(pid<=0)return 2;
    uint32_t selected=argc>=5?(uint32_t)strtoul(argv[2],NULL,10):0;
    AXUIElementRef app=AXUIElementCreateApplication(pid);CFTypeRef array=NULL;
    AXError e=AXUIElementCopyAttributeValue(app,kAXWindowsAttribute,&array);
    printf("WINDOWS result=%d trusted=%d\n",e,AXIsProcessTrusted());
    if(e||!array){CFRelease(app);return 3;}
    AXError(*getID)(AXUIElementRef,uint32_t*)=dlsym(RTLD_DEFAULT,"_AXUIElementGetWindow");
    if(!getID)return 4;
    for(CFIndex i=0;i<CFArrayGetCount(array);i++){
        AXUIElementRef w=(AXUIElementRef)CFArrayGetValueAtIndex(array,i);uint32_t wid=0;
        if(getID(w,&wid))continue;
        report(w,wid);
        if(selected==wid){
            CGSize size=CGSizeMake(strtod(argv[3],NULL),strtod(argv[4],NULL));
            if(size.width>0&&size.height>0){AXValueRef v=AXValueCreate(kAXValueCGSizeType,&size);
            printf("RESIZE requested=%.3f,%.3f result=%d\n",size.width,size.height,AXUIElementSetAttributeValue(w,kAXSizeAttribute,v));CFRelease(v);report(w,wid);}
            if(argc==7){CGPoint p=CGPointMake(strtod(argv[5],NULL),strtod(argv[6],NULL));AXValueRef pv=AXValueCreate(kAXValueCGPointType,&p);printf("POSITION result=%d\n",AXUIElementSetAttributeValue(w,kAXPositionAttribute,pv));CFRelease(pv);report(w,wid);}
        }
    }
    CFRelease(array);CFRelease(app);return 0;
}}
