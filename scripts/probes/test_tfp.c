#include <stdio.h>
#include <stdlib.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 2) {
        printf("Usage: %s <pid>\n", argv[0]);
        return 1;
    }
    pid_t target_pid = atoi(argv[1]);
    mach_port_t task = 0;
    
    printf("[Probe] Calling task_for_pid(mach_task_self(), %d, &task)...\n", target_pid);
    kern_return_t kr = task_for_pid(mach_task_self(), target_pid, &task);
    if (kr != KERN_SUCCESS) {
        printf("[Probe] task_for_pid failed: %d (%s)\n", kr, mach_error_string(kr));
        return 1;
    }
    printf("[Probe] SUCCESS: task_for_pid port = 0x%x\n", task);

    // Test task_threads
    thread_act_array_t threads;
    mach_msg_type_number_t thread_count = 0;
    kr = task_threads(task, &threads, &thread_count);
    if (kr != KERN_SUCCESS) {
        printf("[Probe] task_threads failed: %d (%s)\n", kr, mach_error_string(kr));
    } else {
        printf("[Probe] SUCCESS: task_threads count = %u\n", thread_count);
        vm_deallocate(mach_task_self(), (vm_address_t)threads, thread_count * sizeof(thread_act_t));
    }

    // Test mach_vm_allocate in remote task
    mach_vm_address_t remote_mem = 0;
    kr = mach_vm_allocate(task, &remote_mem, 4096, VM_FLAGS_ANYWHERE);
    if (kr != KERN_SUCCESS) {
        printf("[Probe] mach_vm_allocate failed: %d (%s)\n", kr, mach_error_string(kr));
    } else {
        printf("[Probe] SUCCESS: mach_vm_allocate allocated at 0x%llx\n", remote_mem);
        mach_vm_deallocate(task, remote_mem, 4096);
    }

    // Test remote thread_create
    thread_act_t remote_thread = 0;
    kr = thread_create(task, &remote_thread);
    if (kr != KERN_SUCCESS) {
        printf("[Probe] thread_create failed: %d (%s)\n", kr, mach_error_string(kr));
    } else {
        printf("[Probe] SUCCESS: thread_create port = 0x%x\n", remote_thread);
        thread_terminate(remote_thread);
        mach_port_deallocate(mach_task_self(), remote_thread);
    }

    mach_port_deallocate(mach_task_self(), task);
    return 0;
}
