#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "../Shared.h"

@interface PSViewController : UIViewController
@end

@interface LSApplicationProxy : NSObject
- (NSString *)applicationIdentifier;
- (NSString *)localizedName;
- (NSArray *)appTags;
@end
@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (NSArray<LSApplicationProxy *> *)allInstalledApplications;
@end

@interface UIImage (ISPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleID format:(int)format scale:(CGFloat)scale;
@end

#pragma mark - RemoteCompanion's config

static NSMutableDictionary *ISReadConfig(void) {
    NSData *data = [NSData dataWithContentsOfFile:ISRCConfigPath];
    if (!data) return nil;
    id config = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:NULL error:NULL];
    return [config isKindOfClass:[NSMutableDictionary class]] && [config[@"triggers"] isKindOfClass:[NSMutableDictionary class]] ? config : nil;
}

// RemoteCompanion and its app both reload when this notification arrives.
static void ISWriteConfig(NSDictionary *config) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:config format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    if (!data || ![data writeToFile:ISRCConfigPath atomically:YES]) return;
    chmod(ISRCConfigPath.fileSystemRepresentation, 0600); // it can hold passwords
    notify_post(ISRCConfigChanged);
}

static NSString *ISAppName(NSString *bundleID) {
    for (LSApplicationProxy *app in [[NSClassFromString(@"LSApplicationWorkspace") defaultWorkspace] allInstalledApplications]) {
        if ([app.applicationIdentifier isEqualToString:bundleID]) return app.localizedName ?: bundleID;
    }
    return bundleID;
}

static UIImage *ISAppIcon(NSString *bundleID) {
    return [UIImage _applicationIconImageForBundleIdentifier:bundleID format:0 scale:UIScreen.mainScreen.scale];
}

// Short description of what a key does, or nil if nothing is assigned.
static NSString *ISSummary(NSDictionary *config, NSString *key) {
    if (!ISAssigned(config, key)) return nil;
    NSDictionary *entry = config[@"triggers"][key];
    if (!ISHasActions(entry)) return @"rule";
    NSArray *actions = entry[@"actions"];
    if (actions.count == 1 && [actions[0] isKindOfClass:[NSString class]]) return actions[0];
    return actions.count == 1 ? @"1 action" : [NSString stringWithFormat:@"%lu actions", (unsigned long)actions.count];
}

// Hands off to RemoteCompanion's own action editor for this key.
static void ISEdit(UIViewController *from, NSString *key, NSString *name) {
    NSMutableDictionary *config = ISReadConfig();
    if (config && name && !config[@"triggers"][key]) { // so it isn't listed as a raw ID over there
        config[@"triggers"][key] = @{ @"enabled": @NO, @"actions": @[], @"name": name };
        ISWriteConfig(config);
    }
    NSURLComponents *url = [NSURLComponents new];
    url.scheme = @"remotecompanion";
    url.host = @"trigger";
    url.queryItems = @[ [NSURLQueryItem queryItemWithName:@"key" value:key] ];
    [UIApplication.sharedApplication openURL:url.URL options:@{} completionHandler:^(BOOL opened) {
        if (opened) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Couldn't open RemoteCompanion"
            message:@"Check that it is installed and shows on the Home Screen." preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [from presentViewController:alert animated:YES completion:nil];
    }];
}

#pragma mark - Base table

@interface ISTableController : PSViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSDictionary *config;
@end

@implementation ISTableController
- (void)loadView {
    self.table = [[UITableView alloc] initWithFrame:UIScreen.mainScreen.bounds style:UITableViewStyleInsetGrouped];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.view = self.table;
}
- (void)reload {
    self.config = ISReadConfig();
    [self.table reloadData];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self reload];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return 0; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path { return [UITableViewCell new]; }
- (UITableViewCell *)cell:(NSString *)title detail:(NSString *)detail {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.text = title;
    cell.detailTextLabel.text = detail;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)removeKeys:(NSArray *)keys {
    NSMutableDictionary *config = ISReadConfig();
    if (!config) return;
    [config[@"triggers"] removeObjectsForKeys:keys];
    ISWriteConfig(config);
    [self reload];
}
- (UISwipeActionsConfiguration *)clearAction:(NSArray *)keys {
    UIContextualAction *action = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Clear"
        handler:^(UIContextualAction *a, UIView *view, void (^done)(BOOL)) { [self removeKeys:keys]; done(YES); }];
    return [UISwipeActionsConfiguration configurationWithActions:@[ action ]];
}
@end

#pragma mark - One app

@interface ISAppController : ISTableController
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *appName;
@end

@implementation ISAppController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.appName;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return 4; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    NSString *direction = ISDirections[path.row];
    NSString *own = ISSummary(self.config, ISKey(direction, self.bundleID));
    NSString *global = ISSummary(self.config, ISKey(direction, nil));
    NSString *detail = own ?: global ? (own ?: [@"Any App: " stringByAppendingString:global]) : @"Not set";
    UITableViewCell *cell = [self cell:ISDirectionTitles[path.row] detail:detail];
    if (!own) cell.detailTextLabel.textColor = UIColor.tertiaryLabelColor;
    return cell;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return @"A swipe set here replaces the Any App swipe for this app. Swipe a row left to clear it.";
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    ISEdit(self, ISKey(ISDirections[path.row], self.bundleID),
           [NSString stringWithFormat:@"%@ · %@", self.appName, ISDirectionTitles[path.row]]);
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    NSString *key = ISKey(ISDirections[path.row], self.bundleID);
    return self.config[@"triggers"][key] ? [self clearAction:@[ key ]] : nil;
}
@end

#pragma mark - App picker

@interface ISPickerController : ISTableController <UISearchResultsUpdating>
@property (nonatomic, strong) NSArray<LSApplicationProxy *> *apps;
@property (nonatomic, strong) NSArray<LSApplicationProxy *> *shown;
@end

@implementation ISPickerController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Choose App";
    NSMutableArray *apps = [NSMutableArray array];
    for (LSApplicationProxy *app in [[NSClassFromString(@"LSApplicationWorkspace") defaultWorkspace] allInstalledApplications]) {
        if (app.localizedName.length && app.applicationIdentifier && ![app.appTags containsObject:@"hidden"]) [apps addObject:app];
    }
    [apps sortUsingComparator:^NSComparisonResult(LSApplicationProxy *a, LSApplicationProxy *b) {
        return [a.localizedName localizedCaseInsensitiveCompare:b.localizedName];
    }];
    self.apps = self.shown = apps;
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
}
- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    NSString *text = search.searchBar.text;
    self.shown = text.length ? [self.apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LSApplicationProxy *app, id bindings) {
        return [app.localizedName localizedCaseInsensitiveContainsString:text];
    }]] : self.apps;
    [self.table reloadData];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.shown.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    LSApplicationProxy *app = self.shown[path.row];
    UITableViewCell *cell = [self cell:app.localizedName detail:nil];
    cell.imageView.image = ISAppIcon(app.applicationIdentifier);
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    ISAppController *next = [ISAppController new];
    next.bundleID = self.shown[path.row].applicationIdentifier;
    next.appName = self.shown[path.row].localizedName;
    self.navigationItem.searchController.active = NO;
    UINavigationController *navigation = self.navigationController;
    NSMutableArray *stack = [navigation.viewControllers mutableCopy];
    [stack removeObject:self];
    [stack addObject:next];
    [navigation setViewControllers:stack animated:YES];
}
@end

#pragma mark - Root

@interface ISRootController : ISTableController
@property (nonatomic, strong) NSArray<NSString *> *appIDs;
@end

@implementation ISRootController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"IconSwipe";
}
- (void)reload {
    self.config = ISReadConfig();
    NSMutableSet *ids = [NSMutableSet set];
    for (NSString *key in self.config[@"triggers"]) {
        for (int i = 0; i < 4; i++) {
            NSString *prefix = [ISKey(ISDirections[i], nil) stringByAppendingString:@"."];
            if ([key hasPrefix:prefix] && ISAssigned(self.config, key)) [ids addObject:[key substringFromIndex:prefix.length]];
        }
    }
    self.appIDs = [ids.allObjects sortedArrayUsingSelector:@selector(compare:)];
    [self.table reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 4; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 2;
    if (section == 1) return 4;
    if (section == 2) return self.appIDs.count + 1;
    return 0;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section == 1 ? @"Any App" : section == 2 ? @"Specific Apps" : nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == 0 && !self.config) return @"RemoteCompanion has no settings yet. Open it once, then come back.";
    if (section == 0 && ![self.config[@"masterEnabled"] boolValue]) return @"RemoteCompanion is switched off, so swipes do nothing.";
    if (section == 1) return @"Tap a swipe to choose its actions in RemoteCompanion. A direction with nothing set behaves as iOS normally would.";
    if (section == 2) return @"An app's own swipe replaces the Any App swipe in that direction.";
    if (section == 3) return @"Inspired by Ryan Petrich";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 0 && path.row == 0) {
        UITableViewCell *cell = [self cell:@"Enabled" detail:nil];
        UISwitch *toggle = [UISwitch new];
        toggle.on = ISEnabled();
        [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    if (path.section == 0) {
        UITableViewCell *cell = [self cell:@"Swipe Length" detail:nil];
        UISegmentedControl *control = [[UISegmentedControl alloc] initWithItems:@[ @"Short", @"Medium", @"Long" ]];
        double distance = ISDistance();
        control.selectedSegmentIndex = distance < 25 ? 0 : distance < 45 ? 1 : 2;
        [control addTarget:self action:@selector(lengthChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = control;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    if (path.section == 1) {
        return [self cell:ISDirectionTitles[path.row] detail:ISSummary(self.config, ISKey(ISDirections[path.row], nil)) ?: @"Not set"];
    }
    if (path.row == (NSInteger)self.appIDs.count) {
        UITableViewCell *cell = [self cell:@"Choose App…" detail:nil];
        cell.textLabel.textColor = self.view.tintColor;
        return cell;
    }
    NSString *bundleID = self.appIDs[path.row];
    UITableViewCell *cell = [self cell:ISAppName(bundleID) detail:nil];
    cell.imageView.image = ISAppIcon(bundleID);
    return cell;
}
- (void)toggled:(UISwitch *)toggle {
    CFPreferencesSetAppValue(CFSTR("enabled"), (__bridge CFPropertyListRef)@(toggle.on), ISPrefsDomain);
    CFPreferencesAppSynchronize(ISPrefsDomain);
}
- (void)lengthChanged:(UISegmentedControl *)control {
    double values[] = { 18, 30, 60 };
    CFPreferencesSetAppValue(CFSTR("distance"), (__bridge CFPropertyListRef)@(values[control.selectedSegmentIndex]), ISPrefsDomain);
    CFPreferencesAppSynchronize(ISPrefsDomain);
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == 1) {
        ISEdit(self, ISKey(ISDirections[path.row], nil), nil);
    } else if (path.section == 2 && path.row == (NSInteger)self.appIDs.count) {
        [self.navigationController pushViewController:[ISPickerController new] animated:YES];
    } else if (path.section == 2) {
        ISAppController *next = [ISAppController new];
        next.bundleID = self.appIDs[path.row];
        next.appName = ISAppName(next.bundleID);
        [self.navigationController pushViewController:next animated:YES];
    }
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 1) {
        NSString *key = ISKey(ISDirections[path.row], nil);
        return self.config[@"triggers"][key] ? [self clearAction:@[ key ]] : nil;
    }
    if (path.section == 2 && path.row < (NSInteger)self.appIDs.count) {
        NSMutableArray *keys = [NSMutableArray array];
        for (int i = 0; i < 4; i++) [keys addObject:ISKey(ISDirections[i], self.appIDs[path.row])];
        return [self clearAction:keys];
    }
    return nil;
}
@end
