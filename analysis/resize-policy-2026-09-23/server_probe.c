#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    unsigned target = (unsigned)strtoul(argv[1], NULL, 10);
    if (!target) return 2;
    setbuf(stdout, NULL);
    void *library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW | RTLD_LOCAL);
    if (!library) return 3;
    int (*connection)(void) = dlsym(library, "SLSMainConnectionID");
    void *(*create)(CFDictionaryRef) = dlsym(library, "SLSWindowQueryCreate");
    void *(*run)(int, void *, uint64_t) = dlsym(library, "SLSWindowQueryRun");
    void *(*copy)(void *) = dlsym(library, "SLSWindowQueryResultCopyWindows");
    int (*count)(void *) = dlsym(library, "SLSWindowIteratorGetCount");
    unsigned (*windowID)(void *, long) = dlsym(library, "SLSWindowIteratorGetWindowID");
    CGRect (*bounds)(void *, long) = dlsym(library, "SLSWindowIteratorGetBounds");
    if (!connection || !create || !run || !copy || !count || !windowID || !bounds) return 3;
    int cid = connection();
    if (cid <= 0) return 3;
    puts("READY");
    char *line = NULL;
    size_t capacity = 0;
    while (getline(&line, &capacity, stdin) > 0) {
        if (!strncmp(line, "quit", 4)) break;
        void *query = create(NULL);
        void *result = query ? run(cid, query, 0) : NULL;
        void *iterator = result ? copy(result) : NULL;
        if (iterator) for (int i = 0; i < count(iterator); i++) {
            if (windowID(iterator, i) != target) continue;
            CGRect frame = bounds(iterator, i);
            printf("QUERY wid=%u frame=%.0f,%.0f,%.0f,%.0f\n", target, frame.origin.x, frame.origin.y, frame.size.width, frame.size.height);
        }
        if (iterator) CFRelease(iterator);
        if (result) CFRelease(result);
        if (query) CFRelease(query);
        puts("DONE");
    }
    free(line);
    dlclose(library);
    return 0;
}
