#import <Foundation/Foundation.h>
#include <string.h>

int pith_macos_trash_file(
    const char *src_path,
    char *out_trashed_path,
    size_t out_cap,
    char *out_err,
    size_t err_cap
) {
    if (!src_path) {
        if (out_err && err_cap > 0) {
            snprintf(out_err, err_cap, "src_path is NULL");
        }
        return -1;
    }

    @autoreleasepool {
        NSString *nsPath = [NSString stringWithUTF8String:src_path];
        if (!nsPath) {
            if (out_err && err_cap > 0) {
                snprintf(out_err, err_cap, "Invalid UTF-8 file path");
            }
            return -1;
        }

        NSURL *srcURL = [NSURL fileURLWithPath:nsPath isDirectory:NO];
        NSURL *resultingURL = nil;
        NSError *error = nil;

        BOOL ok = [[NSFileManager defaultManager] trashItemAtURL:srcURL
                                                resultingItemURL:&resultingURL
                                                           error:&error];
        if (!ok) {
            if (out_err && err_cap > 0) {
                const char *desc = error ? [[error localizedDescription] UTF8String] : "Unknown error";
                snprintf(out_err, err_cap, "%s", desc ? desc : "Unknown error");
            }
            return -1;
        }

        if (out_trashed_path && out_cap > 0) {
            out_trashed_path[0] = '\0';
            if (resultingURL) {
                const char *resPath = [[resultingURL path] UTF8String];
                if (resPath) {
                    snprintf(out_trashed_path, out_cap, "%s", resPath);
                }
            }
        }
        return 0;
    }
}
