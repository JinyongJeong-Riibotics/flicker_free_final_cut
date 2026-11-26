#import <Cocoa/Cocoa.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp activateIgnoringOtherApps:YES];
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"Clear Flicker";
        alert.informativeText = @"Independent temporal exposure and rolling-band correction.\n\nAfter installing the effect template, reopen Final Cut Pro and look under Effects → Clear Flicker.\n\nThis app contains the FxPlug service. It does not process a movie by itself.";
        [alert addButtonWithTitle:@"OK"];
        [alert runModal];
    }
    return 0;
}
