#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#include <mach/mach_time.h>
#include <stdio.h>

static double mach_time_to_ms(uint64_t elapsed, mach_timebase_info_data_t *tb) {
    return (double)elapsed * (double)tb->numer / (double)tb->denom / 1000000.0;
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);

        NSRect frame = NSMakeRect(100, 100, 600, 400);
        NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                       styleMask:(NSWindowStyleMaskTitled |
                                                                  NSWindowStyleMaskResizable |
                                                                  NSWindowStyleMaskClosable)
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        [window setTitle:@"Benchmark Target"];
        [window orderFront:nil];

        // Populate content view with complex hierarchy to simulate a real app UI
        NSView *contentView = [window contentView];
        for (int i = 0; i < 50; i++) {
            NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(10, i * 8, 200, 20)];
            [label setStringValue:[NSString stringWithFormat:@"Row %d item content", i]];
            [label setBezeled:NO];
            [label setDrawsBackground:NO];
            [label setEditable:NO];
            [contentView addSubview:label];
        }

        // Run warm-up event loop turns
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];

        printf("=================================================================\n");
        printf("AppKit Window Resize Benchmark: [NSWindow setFrame:display:]\n");
        printf("=================================================================\n");

        // Benchmark 1: Single frame step latency
        const int iterations = 100;
        double total_ms = 0.0;
        double max_ms = 0.0;
        double min_ms = 999999.0;

        for (int i = 0; i < iterations; i++) {
            CGFloat w = 600 + (i % 20) * 10;
            CGFloat h = 400 + (i % 20) * 10;
            NSRect newFrame = NSMakeRect(100, 100, w, h);

            uint64_t t0 = mach_absolute_time();
            [window setFrame:newFrame display:YES animate:NO];
            // Flush window server buffers & CATransaction
            [CATransaction flush];
            uint64_t t1 = mach_absolute_time();

            double elapsed_ms = mach_time_to_ms(t1 - t0, &tb);
            total_ms += elapsed_ms;
            if (elapsed_ms > max_ms) max_ms = elapsed_ms;
            if (elapsed_ms < min_ms) min_ms = elapsed_ms;
        }

        double avg_ms = total_ms / iterations;
        printf("[Benchmark 1] Single setFrame:display:YES + CATransaction flush (%d iterations):\n", iterations);
        printf("  Average Latency: %.3f ms\n", avg_ms);
        printf("  Min Latency:     %.3f ms\n", min_ms);
        printf("  Max Latency:     %.3f ms\n", max_ms);
        printf("  120Hz Budget:    8.333 ms (Consumption: %.1f%%)\n\n", (avg_ms / 8.333) * 100.0);

        // Benchmark 2: Continuous 120Hz Resizing Simulation (60 frames over 500ms)
        printf("[Benchmark 2] Continuous 120Hz Resize Stream (Target: 8.33ms per frame):\n");
        int dropped_frames = 0;
        double frame_times[60];
        uint64_t stream_start = mach_absolute_time();

        for (int i = 0; i < 60; i++) {
            uint64_t frame_start = mach_absolute_time();

            CGFloat w = 500 + sin((double)i * 0.2) * 150.0;
            CGFloat h = 400 + cos((double)i * 0.2) * 100.0;
            NSRect newFrame = NSMakeRect(100, 100, w, h);

            [window setFrame:newFrame display:YES animate:NO];
            [CATransaction flush];

            // Run runloop to let AppKit process layout/draw
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];

            uint64_t frame_end = mach_absolute_time();
            double frame_duration = mach_time_to_ms(frame_end - frame_start, &tb);
            frame_times[i] = frame_duration;
            if (frame_duration > 8.333) {
                dropped_frames++;
            }
        }
        uint64_t stream_end = mach_absolute_time();
        double total_stream_ms = mach_time_to_ms(stream_end - stream_start, &tb);

        printf("  Total 60 frames time: %.2f ms (Ideal @ 120Hz: 500.00 ms)\n", total_stream_ms);
        printf("  Dropped 120Hz deadlines (>8.33ms): %d / 60 (%.1f%%)\n", dropped_frames, (dropped_frames / 60.0) * 100.0);

        // Benchmark 3: Multi-window desynchronization simulation (Grouped resize of 4 windows)
        printf("\n[Benchmark 3] Multi-Window Grouped Resize (4 independent NSWindows):\n");
        NSMutableArray *windows = [NSMutableArray array];
        for (int i = 0; i < 4; i++) {
            NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(50 + i * 150, 200, 140, 300)
                                                      styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskResizable)
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
            [w setTitle:[NSString stringWithFormat:@"Group Window %d", i]];
            [w orderFront:nil];
            [windows addObject:w];
        }
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];

        uint64_t multi_start = mach_absolute_time();
        for (int step = 0; step < 20; step++) {
            for (int i = 0; i < 4; i++) {
                NSWindow *w = windows[i];
                NSRect r = [w frame];
                r.size.width += (step % 2 == 0 ? 5 : -5);
                [w setFrame:r display:YES animate:NO];
            }
            [CATransaction flush];
        }
        uint64_t multi_end = mach_absolute_time();
        double multi_ms = mach_time_to_ms(multi_end - multi_start, &tb) / 20.0;
        printf("  Average time per 4-window grouped step: %.3f ms\n", multi_ms);
        printf("  At 120Hz, budget consumed: %.1f%%\n", (multi_ms / 8.333) * 100.0);

        // Clean up
        for (NSWindow *w in windows) [w close];
        [window close];
    }
    return 0;
}
