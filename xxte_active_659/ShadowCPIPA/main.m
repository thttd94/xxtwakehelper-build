#import <UIKit/UIKit.h>
#import <dlfcn.h>

// ShadowCP - move the Shadow Tech "RSS" folder between the two locations that actually exist on
// the device:
//   1) /var/mobile/Shadow/RSS      (the folder Shadow Tech itself reads and writes)
//   2) /var/mobile/Media/RSS       (the folder the operator can reach with Filza / iTunes)
//
// Two buttons, exactly the two directions asked for:
//   * OUT  : Shadow/RSS  ->  Media/RSS     (an existing Media/RSS is removed first)
//   * IN   : Media/RSS   ->  Shadow/RSS    (the target is emptied first)
//
// It runs with the same jailbreak entitlements as LidCopy (no-sandbox, storage.files,
// platform-application) so it can write into the root-owned Shadow folder without a helper.

static NSString *const kShadowRSS = @"/var/mobile/Shadow/RSS";
static NSString *const kShadowRSSAlt = @"/private/var/mobile/Shadow/RSS";
static NSString *const kMediaRSS = @"/var/mobile/Media/RSS";
static NSString *const kMediaRSSAlt = @"/private/var/mobile/Media/RSS";
static NSString *const kLogPath = @"/var/mobile/Media/1ferver/shadowcp_last_result.txt";

static NSString *Existing(NSString *a, NSString *b) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:a]) return a;
    if ([fm fileExistsAtPath:b]) return b;
    return nil;
}

static NSString *HumanBytes(unsigned long long n) {
    if (n > 1024ULL * 1024ULL * 1024ULL)
        return [NSString stringWithFormat:@"%.2f GB", (double)n / (1024.0 * 1024.0 * 1024.0)];
    if (n > 1024ULL * 1024ULL)
        return [NSString stringWithFormat:@"%.2f MB", (double)n / (1024.0 * 1024.0)];
    if (n > 1024ULL)
        return [NSString stringWithFormat:@"%.1f KB", (double)n / 1024.0];
    return [NSString stringWithFormat:@"%llu B", n];
}

static unsigned long long DirSize(NSString *path) {
    NSFileManager *fm = [NSFileManager defaultManager];
    unsigned long long total = 0;
    NSArray *items = [fm contentsOfDirectoryAtPath:path error:nil];
    for (NSString *name in items) {
        NSString *full = [path stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:full isDirectory:&isDir]) {
            if (isDir) total += DirSize(full);
            else {
                NSDictionary *attr = [fm attributesOfItemAtPath:full error:nil];
                total += [attr fileSize];
            }
        }
    }
    return total;
}

static NSInteger CountItems(NSString *path) {
    NSFileManager *fm = [NSFileManager defaultManager];
    return (NSInteger)[[fm contentsOfDirectoryAtPath:path error:nil] count];
}

// Copy a whole directory tree, without following symlinks into loops.
static BOOL CopyTree(NSString *src, NSString *dst, NSError **err) {
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:src isDirectory:&isDir]) {
        if (err) *err = [NSError errorWithDomain:@"ShadowCP" code:1
                                           userInfo:@{NSLocalizedDescriptionKey: @"nguon khong ton tai"}];
        return NO;
    }
    if (!isDir) {
        return [fm copyItemAtPath:src toPath:dst error:err];
    }
    if (![fm createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:err]) {
        return NO;
    }
    NSArray *items = [fm contentsOfDirectoryAtPath:src error:err];
    if (!items) return NO;
    for (NSString *name in items) {
        NSString *s = [src stringByAppendingPathComponent:name];
        NSString *d = [dst stringByAppendingPathComponent:name];
        if (!CopyTree(s, d, err)) return NO;
    }
    return YES;
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@property (strong, nonatomic) UILabel *status;
@property (strong, nonatomic) UIButton *outButton;
@property (strong, nonatomic) UIButton *inButton;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];

    UIViewController *vc = [UIViewController new];
    vc.view.backgroundColor = [UIColor colorWithRed:0.07 green:0.08 blue:0.11 alpha:1.0];

    CGFloat w = vc.view.bounds.size.width;
    CGFloat y = 70;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, y, w - 40, 34)];
    title.text = @"ShadowCP";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:28];
    title.textAlignment = NSTextAlignmentCenter;
    [vc.view addSubview:title];
    y += 40;

    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(20, y, w - 40, 22)];
    sub.text = @"Copy thu muc RSS giua Shadow va Media";
    sub.textColor = [UIColor colorWithWhite:0.6 alpha:1.0];
    sub.font = [UIFont systemFontOfSize:13];
    sub.textAlignment = NSTextAlignmentCenter;
    [vc.view addSubview:sub];
    y += 44;

    self.status = [[UILabel alloc] initWithFrame:CGRectMake(20, y, w - 40, 150)];
    self.status.numberOfLines = 0;
    self.status.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    self.status.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    self.status.text = [self describeState];
    [vc.view addSubview:self.status];
    y += 165;

    self.outButton = [self makeButton:@"1. Shadow  ->  Media" y:y action:@selector(doOut)];
    [vc.view addSubview:self.outButton];
    y += 74;

    self.inButton = [self makeButton:@"2. Media  ->  Shadow" y:y action:@selector(doIn)];
    [vc.view addSubview:self.inButton];

    self.window.rootViewController = vc;
    [self.window makeKeyAndVisible];
    return YES;
}

- (UIButton *)makeButton:(NSString *)title y:(CGFloat)y action:(SEL)action {
    CGFloat w = [UIScreen mainScreen].bounds.size.width;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(20, y, w - 40, 60);
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    b.backgroundColor = [UIColor colorWithRed:0.06 green:0.52 blue:1.0 alpha:1.0];
    b.layer.cornerRadius = 12;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (NSString *)describeState {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *shadow = Existing(kShadowRSS, kShadowRSSAlt);
    NSString *media = Existing(kMediaRSS, kMediaRSSAlt);
    NSMutableString *s = [NSMutableString string];

    if (shadow) {
        [s appendFormat:@"Shadow/RSS\n  %ld file, %@\n\n",
             (long)CountItems(shadow), HumanBytes(DirSize(shadow))];
    } else {
        [s appendString:@"Shadow/RSS\n  (khong ton tai)\n\n"];
    }
    if (media) {
        [s appendFormat:@"Media/RSS\n  %ld file, %@",
             (long)CountItems(media), HumanBytes(DirSize(media))];
    } else {
        [s appendString:@"Media/RSS\n  (khong ton tai)"];
    }
    return s;
}

- (void)setStatus:(NSString *)text color:(UIColor *)color {
    self.status.text = text;
    self.status.textColor = color ?: [UIColor colorWithWhite:0.85 alpha:1.0];
}

- (void)writeLog:(NSString *)text {
    [text writeToFile:kLogPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

// ---------------------------------------------------------------- 1) Shadow -> Media
- (void)doOut {
    [self runMoveFrom:Existing(kShadowRSS, kShadowRSSAlt)
                   to:Existing(kMediaRSS, kMediaRSSAlt) ?: kMediaRSS
                 from:@"Shadow/RSS" toLabel:@"Media/RSS" isOut:YES];
}

// ---------------------------------------------------------------- 2) Media -> Shadow
- (void)doIn {
    [self runMoveFrom:Existing(kMediaRSS, kMediaRSSAlt)
                   to:Existing(kShadowRSS, kShadowRSSAlt) ?: kShadowRSS
                 from:@"Media/RSS" toLabel:@"Shadow/RSS" isOut:NO];
}

- (void)runMoveFrom:(NSString *)src to:(NSString *)dst from:(NSString *)fromLabel
            toLabel:(NSString *)toLabel isOut:(BOOL)isOut {
    self.outButton.enabled = NO;
    self.inButton.enabled = NO;
    [self setStatus:[NSString stringWithFormat:@"dang copy %@ -> %@ ...", fromLabel, toLabel] color:nil];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSMutableString *log = [NSMutableString string];
        [log appendFormat:@"ShadowCP\nNguon: %@\nDich: %@\n", src ?: @"(khong co)", dst];

        if (!src.length || ![fm fileExistsAtPath:src]) {
            [log appendFormat:@"FAIL: khong tim thay nguon %@", src ?: @"(rong)"];
            [self finish:log ok:NO];
            return;
        }
        if ([src isEqualToString:dst]) {
            [log appendString:@"FAIL: nguon va dich trung nhau"];
            [self finish:log ok:NO];
            return;
        }

        NSError *err = nil;

        // The target is emptied first - both directions are destructive by design.
        if ([fm fileExistsAtPath:dst]) {
            unsigned long long oldSize = DirSize(dst);
            if (![fm removeItemAtPath:dst error:&err]) {
                [log appendFormat:@"FAIL xoa dich cu:\n%@", err.localizedDescription ?: @"?"];
                [self finish:log ok:NO];
                return;
            }
            [log appendFormat:@"da xoa dich cu (%@)\n", HumanBytes(oldSize)];
        }

        // create the parent, then copy the tree
        NSString *parent = [dst stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:parent withIntermediateDirectories:YES attributes:nil error:nil];

        err = nil;
        if (!CopyTree(src, dst, &err)) {
            [log appendFormat:@"FAIL copy:\n%@", err.localizedDescription ?: @"?"];
            [self finish:log ok:NO];
            return;
        }

        NSInteger n = CountItems(dst);
        unsigned long long sz = DirSize(dst);
        [log appendFormat:@"OK\nDa copy %ld muc (%@)", (long)n, HumanBytes(sz)];
        if (n == 0) {
            [log appendString:@"\nCANH BAO: dich rong"];
        }
        [self finish:log ok:(n > 0)];
    });
}

- (void)finish:(NSString *)log ok:(BOOL)ok {
    [self writeLog:log];
    dispatch_async(dispatch_get_main_queue(), ^{
        self.outButton.enabled = YES;
        self.inButton.enabled = YES;
        NSMutableString *s = [NSMutableString stringWithString:log];
        [s appendFormat:@"\n\n\n%@", [self describeState]];
        [self setStatus:s color:(ok ? [UIColor colorWithRed:0.3 green:0.9 blue:0.5 alpha:1.0]
                                    : [UIColor colorWithRed:1.0 green:0.42 blue:0.42 alpha:1.0])];
    });
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
