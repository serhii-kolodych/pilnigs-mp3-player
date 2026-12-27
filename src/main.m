// Pilnigs Mp3 Player - a big-button MP3 player for a USB folder.
// Plain Objective-C + AppKit + AVFoundation so it runs on old Intel Macs (macOS 10.13+).
// How the parts connect: docs/ARCHITECTURE.md
#import "AppDelegate.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        app.activationPolicy = NSApplicationActivationPolicyRegular;
        AppDelegate *d = [AppDelegate new];
        app.delegate = d;
        [app run];
    }
    return 0;
}
