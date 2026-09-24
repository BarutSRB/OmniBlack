#import <objc/runtime.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <mach-o/loader.h>
#include <libkern/OSCacheControl.h>
#include <ptrauth.h>
#include <string.h>

static uint32_t *policySites[2];
static const uint32_t policyOriginal[2] = {0x9435fd3e, 0x9435fd00};
static BOOL policyInstalled;

static BOOL setPolicyExperiment(BOOL enabled) {
    if (enabled) {
        Method method = class_getInstanceMethod(NSWindow.class, NSSelectorFromString(@"_resizeFromWindowManagerWithTargetGeometry:springSettings:completion:"));
        if (!method) return NO;
        uintptr_t code = (uintptr_t)ptrauth_strip(method_getImplementation(method), ptrauth_key_function_pointer);
        Dl_info image = {0};
        if (!dladdr((void *)code, &image) || !strstr(image.dli_fname, "/AppKit.framework/")) return NO;
        const struct mach_header_64 *header = image.dli_fbase;
        if (header->magic != MH_MAGIC_64) return NO;
        const uint8_t expectedUUID[16] = {0x96,0xb0,0x85,0x68,0x04,0x12,0x37,0x7c,0x8d,0xa9,0x42,0x92,0x12,0x76,0xcc,0x5d};
        BOOL matches = NO;
        const uint8_t *cursor = (const uint8_t *)(header + 1);
        const uint8_t *end = cursor + header->sizeofcmds;
        for (uint32_t i = 0; i < header->ncmds; i++) {
            if (cursor + sizeof(struct load_command) > end) return NO;
            const struct load_command *command = (const void *)cursor;
            if (command->cmdsize < sizeof(*command) || cursor + command->cmdsize > end) return NO;
            if (command->cmd == LC_UUID && command->cmdsize >= sizeof(struct uuid_command))
                matches = memcmp(((const struct uuid_command *)command)->uuid, expectedUUID, 16) == 0;
            cursor += command->cmdsize;
        }
        if (!matches || code - (uintptr_t)header != 0x9b1658) return NO;
        policySites[0] = (uint32_t *)(code + 0x90);
        policySites[1] = (uint32_t *)(code + 0x188);
    } else if (!policyInstalled) {
        return YES;
    }
    for (int i = 0; i < 2; i++) {
        if (*policySites[i] != (enabled ? policyOriginal[i] : 0xd503201f)) return NO;
    }
    mach_vm_address_t page = (uintptr_t)policySites[0] & ~((uintptr_t)vm_page_size - 1);
    if (((uintptr_t)policySites[1] & ~((uintptr_t)vm_page_size - 1)) != page) return NO;
    kern_return_t result = mach_vm_protect(mach_task_self(), page, vm_page_size, FALSE, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    printf("POLICY_OWN_PROCESS_WRITE %d\n", result);
    if (result != KERN_SUCCESS) return NO;
    for (int i = 0; i < 2; i++) *policySites[i] = enabled ? 0xd503201f : policyOriginal[i];
    sys_icache_invalidate((void *)page, vm_page_size);
    result = mach_vm_protect(mach_task_self(), page, vm_page_size, FALSE, VM_PROT_READ | VM_PROT_EXECUTE);
    printf("POLICY_OWN_PROCESS_EXEC %d\n", result);
    if (result != KERN_SUCCESS) exit(4);
    policyInstalled = enabled;
    printf("POLICY_EXPERIMENT %s\n", enabled ? "enabled" : "restored");
    return YES;
}
