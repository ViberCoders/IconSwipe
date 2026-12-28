// Shared by the SpringBoard tweak and the settings page.
#import <Foundation/Foundation.h>
#import <notify.h>
#import <sys/stat.h>

#define ISPrefsDomain CFSTR("com.0utlier.iconswipe")
#define ISRCConfigPath @"/var/mobile/Documents/rc_triggers.plist"
#define ISRCSocketPath "/var/mobile/Documents/rc.sock"
#define ISRCConfigChanged "com.pizzaman.rc.configchanged"

static NSString *const ISDirections[4] = { @"up", @"down", @"left", @"right" };
static NSString *const ISDirectionTitles[4] = { @"Swipe Up", @"Swipe Down", @"Swipe Left", @"Swipe Right" };

// RemoteCompanion trigger keys. The addon_ prefix lists them under "Add-on Triggers" in its app.
// bundleID nil = any app.
static inline NSString *ISKey(NSString *direction, NSString *bundleID) {
    NSString *key = [@"addon_iconswipe_" stringByAppendingString:direction];
    return bundleID ? [NSString stringWithFormat:@"%@.%@", key, bundleID] : key;
}

static inline BOOL ISHasActions(id entry) {
    if (![entry isKindOfClass:[NSDictionary class]]) return NO;
    id actions = entry[@"actions"];
    return [entry[@"enabled"] boolValue] && [actions isKindOfClass:[NSArray class]] && [actions count] > 0;
}

// Would running this key do anything? Own actions, a RemoteCompanion rule, or a chain step.
static inline BOOL ISAssigned(NSDictionary *config, NSString *key) {
    NSDictionary *triggers = config[@"triggers"];
    if (![triggers isKindOfClass:[NSDictionary class]]) return NO;
    if (ISHasActions(triggers[key])) return YES;
    for (NSString *other in triggers) {
        BOOL rule = [other hasPrefix:@"rule_"], chain = [other hasPrefix:@"chain_"];
        if ((!rule && !chain) || !ISHasActions(triggers[other])) continue;
        if (rule && [triggers[other][@"ruleWhen"] isEqual:key]) return YES;
        id steps = chain ? triggers[other][@"chain"][@"steps"] : nil;
        if ([steps isKindOfClass:[NSArray class]] && [steps containsObject:key]) return YES;
    }
    return NO;
}

// The app's own assignment wins; otherwise the any-app one; otherwise nil (leave iOS alone).
static inline NSString *ISResolve(NSDictionary *config, NSString *direction, NSString *bundleID) {
    if (![config[@"masterEnabled"] boolValue]) return nil;
    NSString *own = ISKey(direction, bundleID);
    if (ISAssigned(config, own)) return own;
    NSString *global = ISKey(direction, nil);
    return ISAssigned(config, global) ? global : nil;
}

static inline BOOL ISEnabled(void) {
    CFPreferencesAppSynchronize(ISPrefsDomain);
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("enabled"), ISPrefsDomain));
    return value ? [value boolValue] : YES;
}

static inline double ISDistance(void) {
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("distance"), ISPrefsDomain));
    return value ? [value doubleValue] : 30.0;
}
