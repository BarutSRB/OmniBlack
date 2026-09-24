#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#include <unistd.h>
#include "policy_experiment.h"

@interface NSWindow (ResizeControl)
- (void)accessibilitySetSizeAttribute:(id)value;
- (void)_resizeFromWindowManagerWithTargetGeometry:(id)geometry springSettings:(id)spring completion:(void (^)(BOOL))completion;
@end

@interface ProbeView : NSView
@property NSUInteger draws;
@end
@implementation ProbeView
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    [NSColor.darkGrayColor setFill];
    NSRectFill(self.bounds);
    NSString *text = [NSString stringWithFormat:@"Content %.0f × %.0f", self.bounds.size.width, self.bounds.size.height];
    [text drawAtPoint:NSMakePoint(12, 20) withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:16], NSForegroundColorAttributeName: NSColor.whiteColor}];
    self.draws++;
    printf("DRAW %ld %.0f %.0f %lu\n", self.window.windowNumber, self.bounds.size.width, self.bounds.size.height, (unsigned long)self.draws);
}
@end

static NSArray<NSWindow *> *windows;
static void report(void) {
    for (NSWindow *w in windows) {
        ProbeView *view = (ProbeView *)w.contentView;
        NSRect f = w.frame;
        printf("STATE %ld %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f %lu\n", w.windowNumber, f.origin.x, f.origin.y, f.size.width, f.size.height, view.bounds.size.width, view.bounds.size.height, w.minSize.width, w.minSize.height, (unsigned long)view.draws);
    }
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        BOOL experiment = NO;
        BOOL largeMinimum = NO;
        for (int i = 1; i < argc; i++) {
            if (!strcmp(argv[i], "--policy-experiment")) experiment = YES;
            else if (!strcmp(argv[i], "--large-minimum")) largeMinimum = YES;
            else return 2;
        }
        setbuf(stdout, NULL);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        NSMutableArray *list = [NSMutableArray array];
        for (int i = 0; i < 2; i++) {
            NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100 + i * 80, 180 + i * 80, 720, 520) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
            w.releasedWhenClosed = NO;
            w.minSize = i == 0 && largeMinimum ? NSMakeSize(2000, 1400) : NSMakeSize(640, 480);
            w.title = [NSString stringWithFormat:@"OmniBlack constraints control %d", i];
            w.contentView = [[ProbeView alloc] initWithFrame:NSMakeRect(0, 0, 720, 520)];
            [w orderFront:nil];
            [list addObject:w];
            [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidMoveNotification object:w queue:nil usingBlock:^(NSNotification *n) {
                printf("MOVE_EVENT %ld\n", ((NSWindow *)n.object).windowNumber);
            }];
            [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidResizeNotification object:w queue:nil usingBlock:^(NSNotification *n) {
                printf("RESIZE_EVENT %ld\n", ((NSWindow *)n.object).windowNumber);
            }];
        }
        windows = list;
        if (experiment && !setPolicyExperiment(YES)) return 3;
        report();
        puts("READY");
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            char *line = NULL;
            size_t capacity = 0;
            while (getline(&line, &capacity, stdin) > 0) {
                NSString *command = [[NSString alloc] initWithUTF8String:line];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if ([command hasPrefix:@"quit"]) { if (!setPolicyExperiment(NO)) exit(4); [NSApp terminate:nil]; return; }
                    if ([command hasPrefix:@"ax"]) [windows[0] accessibilitySetSizeAttribute:[NSValue valueWithSize:NSMakeSize(300, 200)]];
                    if ([command hasPrefix:@"native"]) [windows[0] setFrame:NSMakeRect(100, 180, 300, 200) display:YES];
                    if ([command hasPrefix:@"wm"]) {
                        Class geometryClass = NSClassFromString(@"_WMResizeTargetGeometry");
                        id geometry;
                        if ([command hasPrefix:@"wmsize"]) {
                            geometry = ((id (*)(id, SEL, NSSize))objc_msgSend)(geometryClass, NSSelectorFromString(@"targetGeometryWithSize:"), NSMakeSize(300, 200));
                        } else {
                            geometry = ((id (*)(id, SEL, NSRect, NSInteger, BOOL))objc_msgSend)(geometryClass, NSSelectorFromString(@"targetGeometryWithFrame:contentsGravity:disableScreenConstraining:"), NSMakeRect(100, 180, 300, 200), 1, [command hasPrefix:@"wmframefree"]);
                        }
                        if (!geometry) { puts("UNSUPPORTED_GEOMETRY"); exit(3); }
                        [windows[0] _resizeFromWindowManagerWithTargetGeometry:geometry springSettings:nil completion:^(BOOL finished) { printf("WM_COMPLETION %d\n", finished); }];
                    }
                    if ([command hasPrefix:@"reset"]) [windows[0] setFrame:NSMakeRect(100, 180, 720, 552) display:YES];
                    if (![command hasPrefix:@"state"]) {
                        [windows[0] displayIfNeeded];
                        [CATransaction flush];
                    }
                    report();
                    puts("DONE");
                });
            }
            free(line);
            dispatch_async(dispatch_get_main_queue(), ^{ if (!setPolicyExperiment(NO)) exit(4); [NSApp terminate:nil]; });
        });
        [NSApp run];
    }
    return 0;
}
