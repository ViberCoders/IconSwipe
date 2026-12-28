#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <sys/socket.h>
#import <sys/un.h>
#import "Shared.h"

@interface SBIconView : UIView
@end

// Re-read only when RemoteCompanion's file changes.
static NSDictionary *ISConfig(void) {
    static NSDictionary *cached;
    static struct timespec stamp;
    struct stat info;
    if (stat(ISRCConfigPath.fileSystemRepresentation, &info) != 0) return nil;
    if (!cached || info.st_mtimespec.tv_sec != stamp.tv_sec || info.st_mtimespec.tv_nsec != stamp.tv_nsec) {
        cached = [NSDictionary dictionaryWithContentsOfFile:ISRCConfigPath];
        stamp = info.st_mtimespec;
    }
    return cached;
}

// "trigger <key>" over RemoteCompanion's local socket, the same road rc-client uses.
static void ISFire(NSString *key) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int fd = socket(AF_UNIX, SOCK_STREAM, 0);
        if (fd < 0) return;
        int one = 1;
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
        struct timeval timeout = { 5, 0 };
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
        struct sockaddr_un address = { 0 };
        address.sun_family = AF_UNIX;
        strlcpy(address.sun_path, ISRCSocketPath, sizeof(address.sun_path));
        if (connect(fd, (struct sockaddr *)&address, sizeof(address)) == 0) {
            NSData *command = [[@"trigger " stringByAppendingString:key] dataUsingEncoding:NSUTF8StringEncoding];
            if (write(fd, command.bytes, command.length) > 0) {
                char reply[256];
                while (read(fd, reply, sizeof(reply)) > 0) {}
            }
        } else {
            NSLog(@"[IconSwipe] RemoteCompanion is not answering on %s", ISRCSocketPath);
        }
        close(fd);
    });
}

static NSString *ISBundleID(UIView *iconView) {
    if (![iconView respondsToSelector:@selector(icon)]) return nil;
    id icon = ((id (*)(id, SEL))objc_msgSend)(iconView, @selector(icon));
    for (NSString *name in @[ @"applicationBundleID", @"applicationBundleIdentifier" ]) {
        SEL selector = NSSelectorFromString(name);
        if (![icon respondsToSelector:selector]) continue;
        id value = ((id (*)(id, SEL))objc_msgSend)(icon, selector);
        if ([value isKindOfClass:[NSString class]] && [value length]) return value;
    }
    return nil; // folders, widgets, web clips
}

// Home Screen, Dock and folders only: not the App Library, Spotlight or the app switcher.
static BOOL ISOnHomeScreen(UIView *iconView) {
    if ([iconView respondsToSelector:@selector(isEditing)] &&
        ((BOOL (*)(id, SEL))objc_msgSend)(iconView, @selector(isEditing))) return NO;
    if (![iconView respondsToSelector:@selector(location)]) return NO;
    id location = ((id (*)(id, SEL))objc_msgSend)(iconView, @selector(location));
    if (![location isKindOfClass:[NSString class]]) return NO;
    return [location hasPrefix:@"SBIconLocationRoot"] || [location hasPrefix:@"SBIconLocationDock"] ||
           [location hasPrefix:@"SBIconLocationFloatingDock"] || [location hasPrefix:@"SBIconLocationFolder"];
}

@interface ISSwipe : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIView *iconView;
@property (nonatomic, copy) NSString *key;
@property (nonatomic) NSInteger direction;
@property (nonatomic) NSTimeInterval touchStart;
@end

@implementation ISSwipe

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    self.touchStart = touch.timestamp;
    return YES;
}

// Says no (and so gets out of the way) unless this direction has something assigned.
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    UIView *iconView = self.iconView;
    self.key = nil;
    // A finger that rested first is picking the icon up, not swiping.
    if (NSProcessInfo.processInfo.systemUptime - self.touchStart > 0.35) return NO;
    if (!iconView.window || !ISEnabled() || !ISOnHomeScreen(iconView)) return NO;
    NSString *bundleID = ISBundleID(iconView);
    if (!bundleID) return NO;
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gesture;
    CGPoint move = [pan translationInView:iconView.window];
    if (CGPointEqualToPoint(move, CGPointZero)) move = [pan velocityInView:iconView.window];
    if (fabs(move.x) > fabs(move.y)) self.direction = move.x < 0 ? 2 : 3;
    else self.direction = move.y < 0 ? 0 : 1;
    self.key = ISResolve(ISConfig(), ISDirections[self.direction], bundleID);
    return self.key != nil;
}

// Page scrolling and the Spotlight pull wait until we have said yes or no.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [other isKindOfClass:[UIPanGestureRecognizer class]] &&
           ![other isKindOfClass:[UIScreenEdgePanGestureRecognizer class]] &&
           ![other.delegate isKindOfClass:[ISSwipe class]] &&
           other.view && [self.iconView isDescendantOfView:other.view];
}

- (void)swiped:(UIPanGestureRecognizer *)pan {
    if (pan.state != UIGestureRecognizerStateEnded || !self.key) return;
    CGPoint move = [pan translationInView:self.iconView.window];
    CGFloat travel = self.direction == 0 ? -move.y : self.direction == 1 ? move.y :
                     self.direction == 2 ? -move.x : move.x;
    if (travel >= ISDistance()) ISFire(self.key); // swiping back before lifting cancels
    self.key = nil;
}

@end

static char kISSwipeKey;

%hook SBIconView
- (void)didMoveToWindow {
    %orig;
    if (!self.window || objc_getAssociatedObject(self, &kISSwipeKey)) return;
    ISSwipe *swipe = [ISSwipe new];
    swipe.iconView = self;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:swipe action:@selector(swiped:)];
    pan.maximumNumberOfTouches = 1;
    pan.delegate = swipe;
    objc_setAssociatedObject(self, &kISSwipeKey, swipe, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self addGestureRecognizer:pan];
}
%end

#pragma mark - Carry over from IconSwipe15

static NSString *const ISOldPrefix = @"addon_iconswipe15_";

// Renames every old trigger key, including where rules, chains and favorites point at one.
static id ISRenamed(id value, BOOL *changed) {
    if ([value isKindOfClass:[NSString class]]) {
        if (![value hasPrefix:ISOldPrefix]) return value;
        *changed = YES;
        return [@"addon_iconswipe_" stringByAppendingString:[value substringFromIndex:ISOldPrefix.length]];
    }
    if ([value isKindOfClass:[NSArray class]]) {
        NSMutableArray *result = [NSMutableArray array];
        for (id item in value) [result addObject:ISRenamed(item, changed)];
        return result;
    }
    if ([value isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        for (NSString *key in value) {
            NSString *newKey = ISRenamed(key, changed);
            // Something already set up under the new name wins over the old one.
            if (![newKey isEqualToString:key] && ISHasActions(value[newKey])) continue;
            if ([newKey isEqualToString:key] && result[newKey] && !ISHasActions(value[key])) continue;
            result[newKey] = ISRenamed(value[key], changed);
        }
        return result;
    }
    return value;
}

static void ISCarryOver(void) {
    for (NSString *name in @[ @"enabled", @"distance" ]) {
        id old = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)name, CFSTR("com.0utlier.iconswipe15")));
        id current = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)name, ISPrefsDomain));
        if (old && !current) CFPreferencesSetAppValue((__bridge CFStringRef)name, (__bridge CFPropertyListRef)old, ISPrefsDomain);
    }
    CFPreferencesAppSynchronize(ISPrefsDomain);

    NSDictionary *config = [NSDictionary dictionaryWithContentsOfFile:ISRCConfigPath];
    if (!config) return;
    BOOL changed = NO;
    NSDictionary *renamed = ISRenamed(config, &changed);
    if (!changed) return;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:renamed format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    if (!data || ![data writeToFile:ISRCConfigPath atomically:YES]) return;
    chmod(ISRCConfigPath.fileSystemRepresentation, 0600);
    notify_post(ISRCConfigChanged);
}

%ctor {
    %init;
    // Give RemoteCompanion time to start listening for the change.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ ISCarryOver(); });
}
