// Loaded into the copy of Rex that is recorded, which stays in the background so that it doesn't take
// the keyboard. Makes its window look like the one in use, and types the text in $HOME/answer into
// Rex's popup, with no permission to control the computer.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static BOOL always(id self, SEL _cmd) { return YES; }

static void look_active(void) {
    method_setImplementation(class_getInstanceMethod(NSApplication.class, @selector(isActive)), (IMP)always);
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    for (NSWindow *window in NSApp.windows) {
        if (!window.visible || !window.canBecomeMainWindow) continue;
        [window becomeKeyWindow];
        [window becomeMainWindow];
    }
}

static NSTextView *popup(void) {
    for (NSWindow *window in NSApp.windows) {
        NSResponder *responder = window.firstResponder;
        if (window.visible && [responder isKindOfClass:NSTextView.class] && ((NSTextView *)responder).editable) {
            return (NSTextView *)responder;
        }
    }
    return nil;
}

static void later(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

static void type(NSString *text, NSUInteger at) {
    NSTextView *field = popup();
    if (!field) return;
    if (at == text.length) {
        later(0.25, ^{ [field doCommandBySelector:@selector(insertNewline:)]; });
        return;
    }
    NSString *letter = [text substringWithRange:NSMakeRange(at, 1)];
    [field insertText:letter replacementRange:NSMakeRange(NSNotFound, 0)];
    later([letter isEqualToString:@" "] ? 0.07 : 0.03 + arc4random_uniform(30) / 1000.0, ^{ type(text, at + 1); });
}

__attribute__((constructor)) static void start(void) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"answer"];
    later(3, ^{ look_active(); });
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
            if (!popup()) return;
            NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
            if (!text) return;
            [NSFileManager.defaultManager removeItemAtPath:path error:nil];
            later(0.2, ^{ type(text, 0); });
        }];
    });
}
