#import <Foundation/Foundation.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>


// PROOF OF INJECTION: write one line when this dylib is loaded into a process. On this device
// /proc/<pid>/maps cannot be read, so a live heartbeat is the only dependable evidence that the
// tweak is actually inside the target.
__attribute__((constructor)) static void ShadowIPCLoaded(void) {
    @autoreleasepool {
        NSString *line = [NSString stringWithFormat:@"LOAD %@ pid=%d time=%ld\n",
                          [[NSProcessInfo processInfo] processName],
                          [[NSProcessInfo processInfo] processIdentifier],
                          (long)[[NSDate date] timeIntervalSince1970]];
        const char *path = "/var/mobile/Media/1ferver/shadow_ipc_capture.log";
        int fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0666);
        if (fd >= 0) {
            write(fd, line.UTF8String, strlen(line.UTF8String));
            close(fd);
            chmod(path, 0666);
        }
    }
}

static void Capture(id center, NSString *name, NSDictionary *info) {
    @autoreleasepool {
        NSString *centerDesc = @"unknown";
        @try {
            centerDesc = [center valueForKey:@"_centerName"] ?: [center description];
        } @catch (__unused NSException *e) {
            centerDesc = [center description];
        }
        NSDictionary *entry = @{
            @"time": @([[NSDate date] timeIntervalSince1970]),
            @"proc": [[NSProcessInfo processInfo] processName] ?: @"",
            @"pid": @([[NSProcessInfo processInfo] processIdentifier]),
            @"center": centerDesc ?: @"",
            @"message": name ?: @"",
            @"userInfo": info ?: @{}
        };
        NSData *data = [NSJSONSerialization dataWithJSONObject:entry options:0 error:nil];
        if (!data) data = [[entry description] dataUsingEncoding:NSUTF8StringEncoding];
        const char *path = "/var/mobile/Media/1ferver/shadow_ipc_capture.log";
        int fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0666);
        if (fd >= 0) {
            write(fd, data.bytes, data.length);
            write(fd, "\n", 1);
            close(fd);
            chmod(path, 0666);
        }
    }
}

%hook CPDistributedMessagingCenter
- (id)sendMessageAndReceiveReplyName:(NSString *)name userInfo:(NSDictionary *)info {
    Capture(self, name, info);
    return %orig;
}
- (BOOL)sendMessageName:(NSString *)name userInfo:(NSDictionary *)info {
    Capture(self, name, info);
    return %orig;
}
%end
