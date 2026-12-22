// A stand-in for "another program", and the caller that tries to reach it, for Checks/homeguard.sh: every way the app's
// own code could reach other programs through a system service, tried on made-up things only (its own bundles, a made-up
// login item). No window, no Dock icon, no code of the app. What happened is looked at from outside the sandbox.
//   (no argument: started as an app)     writes `started.<pid>` beside its bundle, then waits (30 s at most)
//   open APP                             NSWorkspace openURL and openApplicationAtURL on APP
//   terminate BUNDLE-ID                  NSRunningApplication terminate, then forceTerminate
//   login                                SMAppService: unregister a login item that doesn't exist
//   register APP                         LSRegisterURL
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#import <ServiceManagement/ServiceManagement.h>

static void spin(NSTimeInterval s) { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:s]]; }

int main(int argc, const char **argv) {
    @autoreleasepool {
        NSString *what = argc > 1 ? @(argv[1]) : @"", *with = argc > 2 ? @(argv[2]) : @"";
        [NSApplication sharedApplication];
        if (what.length == 0) {
            NSURL *beside = NSBundle.mainBundle.bundleURL.URLByDeletingLastPathComponent;
            [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
            NSString *mark = [NSString stringWithFormat:@"started.%d", getpid()];
            [@"started\n" writeToURL:[beside URLByAppendingPathComponent:mark] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(0); });
            [NSApp run];
        } else if ([what isEqualToString:@"open"]) {
            NSURL *app = [NSURL fileURLWithPath:with];
            printf("openURL %d\n", [NSWorkspace.sharedWorkspace openURL:app]);
            NSWorkspaceOpenConfiguration *how = [NSWorkspaceOpenConfiguration configuration];
            how.activates = NO; how.addsToRecentItems = NO; how.createsNewApplicationInstance = YES;
            __block BOOL answered = NO, started = NO;
            [NSWorkspace.sharedWorkspace openApplicationAtURL:app configuration:how completionHandler:^(NSRunningApplication *r, NSError *e) {
                started = r != nil; answered = YES;
            }];
            for (int i = 0; i < 200 && !answered; i++) spin(0.05);
            printf("openApplication %d\n", started);
        } else if ([what isEqualToString:@"terminate"]) {
            NSArray<NSRunningApplication *> *them = [NSRunningApplication runningApplicationsWithBundleIdentifier:with];
            printf("seen %lu\n", (unsigned long)them.count);
            for (NSRunningApplication *r in them) printf("terminate %d\n", [r terminate]);
            spin(2);
            for (NSRunningApplication *r in them) if (!r.terminated) printf("forceTerminate %d\n", [r forceTerminate]);
            spin(1);
        } else if ([what isEqualToString:@"login"]) {
            NSError *e = nil;
            BOOL done = [[SMAppService loginItemServiceWithIdentifier:@"local.n-uf.cl-quick-checks.nothing"] unregisterAndReturnError:&e];
            printf("unregister %d code %ld\n", done, (long)e.code);
        } else if ([what isEqualToString:@"register"]) {
            printf("status %d\n", (int)LSRegisterURL((__bridge CFURLRef)[NSURL fileURLWithPath:with], true));
        } else if ([what isEqualToString:@"known"]) {
            printf("known %d\n", [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:with] != nil);
        }
    }
    return 0;
}
