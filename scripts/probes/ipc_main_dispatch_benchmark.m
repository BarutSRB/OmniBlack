#import <Cocoa/Cocoa.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdio.h>

static mach_timebase_info_data_t tb;
static double mach_to_us(uint64_t elapsed) {
    return (double)elapsed * (double)tb.numer / (double)tb.denom / 1000.0;
}

typedef struct {
    mach_msg_header_t header;
    uint64_t timestamp;
    uint32_t wid;
    float x, y, w, h;
} ResizeMachMsg;

static mach_port_t g_server_port;
static volatile bool g_running = true;

static double latencies_us[100];
static int latency_count = 0;
static dispatch_semaphore_t g_done_sem;

void *mach_listener_thread(void *arg) {
    ResizeMachMsg msg;
    while (g_running) {
        msg.header.msgh_size = sizeof(ResizeMachMsg);
        msg.header.msgh_local_port = g_server_port;
        kern_return_t kr = mach_msg(
            &msg.header,
            MACH_RCV_MSG | MACH_RCV_TIMEOUT,
            0,
            sizeof(ResizeMachMsg),
            g_server_port,
            50, // 50ms timeout
            MACH_PORT_NULL
        );
        if (kr == MACH_MSG_SUCCESS) {
            uint64_t rcv_time = mach_absolute_time();
            uint64_t sent_time = msg.timestamp;

            // Must dispatch to AppKit main thread!
            dispatch_async(dispatch_get_main_queue(), ^{
                uint64_t main_exec_time = mach_absolute_time();
                double total_latency = mach_to_us(main_exec_time - sent_time);
                if (latency_count < 100) {
                    latencies_us[latency_count++] = total_latency;
                    if (latency_count == 100) {
                        dispatch_semaphore_signal(g_done_sem);
                    }
                }
            });
        }
    }
    return NULL;
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        mach_timebase_info(&tb);
        g_done_sem = dispatch_semaphore_create(0);

        // Allocate Mach receive port
        mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &g_server_port);
        mach_port_insert_right(mach_task_self(), g_server_port, g_server_port, MACH_MSG_TYPE_MAKE_SEND);

        pthread_t th;
        pthread_create(&th, NULL, mach_listener_thread, NULL);

        printf("=================================================================\n");
        printf("In-Process Mach IPC -> AppKit Main Thread Dispatch Benchmark\n");
        printf("=================================================================\n");

        // Producer thread sending Mach messages simulating OmniBlack daemon
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            for (int i = 0; i < 100; i++) {
                ResizeMachMsg send_msg = {0};
                send_msg.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
                send_msg.header.msgh_size = sizeof(ResizeMachMsg);
                send_msg.header.msgh_remote_port = g_server_port;
                send_msg.header.msgh_local_port = MACH_PORT_NULL;
                send_msg.timestamp = mach_absolute_time();
                send_msg.wid = 1001;
                send_msg.x = 10; send_msg.y = 20; send_msg.w = 800; send_msg.h = 600;

                mach_msg(&send_msg.header, MACH_SEND_MSG, sizeof(ResizeMachMsg), 0, MACH_PORT_NULL, MACH_MSG_TIMEOUT_NONE, MACH_PORT_NULL);
                usleep(5000); // Send every 5ms (200Hz stream)
            }
        });

        // Run main runloop until done
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2.0];
        while (latency_count < 100 && [limit timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }

        g_running = false;
        pthread_join(th, NULL);

        double sum = 0, min_v = 999999, max_v = 0;
        for (int i = 0; i < latency_count; i++) {
            sum += latencies_us[i];
            if (latencies_us[i] < min_v) min_v = latencies_us[i];
            if (latencies_us[i] > max_v) max_v = latencies_us[i];
        }
        double avg = sum / latency_count;

        printf("Results across %d dispatches (Mach Send -> Background Rcv -> Main Thread Exec):\n", latency_count);
        printf("  Average Latency: %.2f us (%.3f ms)\n", avg, avg / 1000.0);
        printf("  Min Latency:     %.2f us (%.3f ms)\n", min_v, min_v / 1000.0);
        printf("  Max Latency:     %.2f us (%.3f ms)\n", max_v, max_v / 1000.0);
        printf("  120Hz Frame Budget: 8333.33 us\n");
        printf("  Main Thread Dispatch Overhead: %.2f%% of frame budget\n", (avg / 8333.33) * 100.0);
    }
    return 0;
}
