// Inside the RemoteCompanion app: per-app swipes get the same arrow as the "Any App" ones.
// RemoteCompanion only knows icons for triggers listed in the add-on file, and apps can't be listed there.
#import <Foundation/Foundation.h>

%hook RCAddOnCatalog
+ (NSString *)iconForTriggerKey:(NSString *)key {
    for (NSString *direction in @[ @"up", @"down", @"left", @"right" ]) {
        if ([key hasPrefix:[NSString stringWithFormat:@"addon_iconswipe_%@.", direction]])
            return [@"arrow." stringByAppendingString:direction];
    }
    return %orig;
}
%end
