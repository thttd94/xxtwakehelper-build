#import <Foundation/Foundation.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>

// Shadow Tech restore does NOT travel over CPDistributedMessagingCenter: this tweak was proven to
// load into ShadowServer (heartbeat line) yet no IPC message appears during a restore. So record
// what the restore actually does to the filesystem instead, which is what a scripted restore needs.
//
// Two kinds of evidence go into the same log:
//   LOAD  <proc> pid=<pid>            the dylib is inside this process
//   IPC   <center>/<message> {json}   (kept, in case some path still uses it)
//   FILE  <op> src=.. dst=..          every file operation with both paths

static NSString *const kLog = @"/var/mobile/Media/1ferver/shadow_ipc_capture.log";

static void AppendLine(NSString *line) {
    @autoreleasepool {
        NSString *full = [line stringByAppendingString:@"\n"];
        const char *path = kLog.UTF8String;
        int fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0666);
        if (fd >= 0) {
            write(fd, full.UTF8String, strlen(full.UTF8String));
            close(fd);
            chmod(path, 0666);
        }
    }
}

static NSString *ProcTag(void) {
    return [NSString stringWithFormat:@"%@/pid=%d",
            [[NSProcessInfo processInfo] processName],
            [[NSProcessInfo processInfo] processIdentifier]];
}

__attribute__((constructor)) static void ShadowIPCLoaded(void) {
    @autoreleasepool {
        AppendLine([NSString stringWithFormat:@"LOAD %@ time=%ld", ProcTag(),
                    (long)[[NSDate date] timeIntervalSince1970]]);
    }
}

static void Capture(id center, NSString *name, NSDictionary *info) {
    @autoreleasepool {
        NSString *centerDesc = @"unknown";
        @try { centerDesc = [center valueForKey:@"_centerName"] ?: [center description]; }
        @catch (__unused NSException *e) { centerDesc = [center description]; }
        NSData *d = info ? [NSJSONSerialization dataWithJSONObject:info options:0 error:nil] : nil;
        NSString *payload = d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]
                              : (info ? [info description] : @"{}");
        AppendLine([NSString stringWithFormat:@"IPC %@ %@/%@ %@", ProcTag(),
                    centerDesc ?: @"", name ?: @"", payload ?: @""]);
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

// Every copy/move/remove the target performs, with both sides of the operation.
%hook NSFileManager
- (BOOL)copyItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)err {
    BOOL r = %orig;
    AppendLine([NSString stringWithFormat:@"FILE copy   %@ ok=%d src=%@ dst=%@",
                ProcTag(), r, src ?: @"", dst ?: @""]);
    return r;
}
- (BOOL)moveItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)err {
    BOOL r = %orig;
    AppendLine([NSString stringWithFormat:@"FILE move   %@ ok=%d src=%@ dst=%@",
                ProcTag(), r, src ?: @"", dst ?: @""]);
    return r;
}
- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)err {
    BOOL r = %orig;
    AppendLine([NSString stringWithFormat:@"FILE remove %@ ok=%d path=%@",
                ProcTag(), r, path ?: @""]);
    return r;
}
- (BOOL)createDirectoryAtPath:(NSString *)path withIntermediateDirectories:(BOOL)inter
                   attributes:(NSDictionary *)attr error:(NSError **)err {
    BOOL r = %orig;
    AppendLine([NSString stringWithFormat:@"FILE mkdir  %@ ok=%d path=%@",
                ProcTag(), r, path ?: @""]);
    return r;
}
- (NSArray *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)err {
    NSArray *r = %orig;
    AppendLine([NSString stringWithFormat:@"FILE list   %@ n=%lu path=%@",
                ProcTag(), (unsigned long)r.count, path ?: @""]);
    return r;
}
%end
