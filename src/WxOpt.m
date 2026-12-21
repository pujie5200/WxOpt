// 微信优化 v1.1.2  ——  一个插件，四个开关
//   独立卡包 : 在「我」页「服务」下面显示原生卡包入口（走微信自己的卡包路由）
//   小薇     : 屏蔽小薇（拦入口 + 拦 push + 自动关闭 + 藏入口视图）
//   作品     : 屏蔽「我」页「作品」行（_dr_viewId = wx_profile_finder_entrance）
//   小店     : 屏蔽「我」页「小店与卡包」行（_dr_viewId = wx_profile_ecs_shop_entrance）
// 设置入口：在「我」页「设置」分组里加一行「微信优化」，点开是 4 个 UISwitch。
// 开关存入 NSUserDefaults(suite: com.pujie.wxopt)；小薇立即生效，作品/小店/独立卡包需重进「我」页（重建表格）生效。
// v1.1.1：从加号面板的数据源移除「问小微」；彻底移除只作用于微信自身类的方法钩子，
// 不再误钩公共父类；收紧刷新时机，降低启动/切页卡住的概率。
// v1.1.2：屏蔽微信主界面左上角的小薇眼睛图标（MainFrameLeftBarView）。
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

#pragma mark - 配置

static NSString *const kSuite = @"com.pujie.wxopt";
static NSString *const kPluginVersion = @"1.1.2";
static NSString *const kCard = @"opt_card";      // 显示独立卡包入口
static NSString *const kXiaoWei = @"opt_xiaowei"; // 屏蔽小薇
static NSString *const kWorks = @"opt_works";     // 屏蔽作品
static NSString *const kShop = @"opt_shop";       // 屏蔽小店与卡包

static NSUserDefaults *UDS(void) {
    static NSUserDefaults *ud = nil;
    if (!ud) ud = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
    return ud;
}

static BOOL OptOn(NSString *key) {
    id v = [UDS() objectForKey:key];
    if (!v) return YES;          // 默认全开
    return [v boolValue];
}

static void OptSet(NSString *key, BOOL on) {
    [UDS() setBool:on forKey:key];
    [UDS() synchronize];
}

#pragma mark - 日志

static void OLog(NSString *fmt, ...) {
    @autoreleasepool {
        va_list ap; va_start(ap, fmt);
        NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
        va_end(ap);
        NSDateFormatter *df = [NSDateFormatter new]; df.dateFormat = @"HH:mm:ss";
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [df stringFromDate:[NSDate date]], msg];
        NSString *p = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/微信优化.log"];
        NSData *d = [line dataUsingEncoding:NSUTF8StringEncoding];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
        if (!fh) [d writeToFile:p atomically:YES];
        else { [fh seekToEndOfFile]; [fh writeData:d]; [fh closeFile]; }
    }
}

#pragma mark - 只钩目标类自身，不误改公共父类

// 类自身实现：直接替换；仅继承：在目标类上补一个覆盖方法，原实现仍指向父类。
static IMP HookOwnMethod(Class cls, SEL sel, IMP replacement) {
    if (!cls || !sel || !replacement) return NULL;
    unsigned int count = 0;
    Method *list = class_copyMethodList(cls, &count);
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(list[i]) == sel) {
            IMP old = method_setImplementation(list[i], replacement);
            free(list);
            return old;
        }
    }
    free(list);
    Method inherited = class_getInstanceMethod(cls, sel);
    if (!inherited) return NULL;
    const char *types = method_getTypeEncoding(inherited);
    IMP old = method_getImplementation(inherited);
    return class_addMethod(cls, sel, replacement, types) ? old : NULL;
}

#pragma mark - 「我」页表格：插行（独立卡包 / 微信优化入口）

static NSString *const kMarkCard = @"wxopt_card_row";
static NSString *const kMarkOpt  = @"wxopt_setting_row";

static id IvarOf(id obj, const char *name) {
    Ivar iv = class_getInstanceVariable([obj class], name);
    return iv ? object_getIvar(obj, iv) : nil;
}

static id SecAllCells(id sec) {
    SEL s = NSSelectorFromString(@"getAllCells");
    return [sec respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(sec, s) : nil;
}

static BOOL MoreHasMark(id mgr, NSString *mark) {
    SEL allSec = NSSelectorFromString(@"getAllSections");
    if (![mgr respondsToSelector:allSec]) return NO;
    for (id sec in ((id (*)(id, SEL))objc_msgSend)(mgr, allSec)) {
        for (id cell in SecAllCells(sec)) {
            SEL getU = NSSelectorFromString(@"getUserInfoValueForKey:");
            if ([cell respondsToSelector:getU]) {
                id v = ((id (*)(id, SEL, id))objc_msgSend)(cell, getU, mark);
                if ([v boolValue]) return YES;
            }
        }
    }
    return NO;
}

static id MakeCell(id vc, SEL action, NSString *title, id image) {
    Class cellCls = objc_getClass("WCTableViewNormalCellManager");
    if (!cellCls) return nil;
    SEL make = NSSelectorFromString(@"normalCellForSel:target:title:detail:image:accessoryType:");
    if (![cellCls respondsToSelector:make]) return nil;
    return ((id (*)(id, SEL, SEL, id, id, id, id, long long))objc_msgSend)(
        cellCls, make, action, vc, title, (id)nil, image, (long long)1);
}

static void MarkCell(id cell, NSString *mark) {
    SEL addU = NSSelectorFromString(@"addUserInfoValue:forKey:");
    if ([cell respondsToSelector:addU]) ((void (*)(id, SEL, id, id))objc_msgSend)(cell, addU, @YES, mark);
}

static void InsertCellIntoSection(id sec, id cell, NSInteger idx) {
    SEL insert = NSSelectorFromString(@"insertCell:atIndex:");
    if ([sec respondsToSelector:insert]) {
        ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(sec, insert, cell, idx);
    } else {
        SEL add = NSSelectorFromString(@"addCell:");
        if ([sec respondsToSelector:add]) ((void (*)(id, SEL, id))objc_msgSend)(sec, add, cell);
    }
}

static UIImage *WTIcon(void) {
    // 线描钱包：24x24 / 1.6 线宽 / 柔和绿（用户指定的那版）
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24, 24)];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIColor *line = [UIColor colorWithRed:0.20 green:0.72 blue:0.62 alpha:1.0];
        [line setStroke];
        UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(2.8, 7.2, 17.6, 12.4) cornerRadius:3.6];
        body.lineWidth = 1.6; body.lineJoinStyle = kCGLineJoinRound; [body stroke];
        UIBezierPath *flap = [UIBezierPath bezierPath];
        [flap moveToPoint:CGPointMake(6.0, 7.2)]; [flap addLineToPoint:CGPointMake(9.5, 4.1)];
        [flap addLineToPoint:CGPointMake(19.0, 6.8)];
        flap.lineWidth = 1.6; flap.lineCapStyle = kCGLineCapRound; flap.lineJoinStyle = kCGLineJoinRound; [flap stroke];
        UIBezierPath *clasp = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(15.8, 11.1, 5.8, 4.6) cornerRadius:2.0];
        clasp.lineWidth = 1.6; clasp.lineJoinStyle = kCGLineJoinRound; [clasp stroke];
    }];
}

static UIImage *OptIcon(void) {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24, 24)];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIColor *line = [UIColor colorWithRed:0.20 green:0.72 blue:0.62 alpha:1.0];
        [line setStroke];
        // 简单「三横线+圆点」的开关图形
        for (int i = 0; i < 3; i++) {
            UIBezierPath *bar = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3.0, 6.0 + i * 4.6, 18.0, 1.6) cornerRadius:0.8];
            bar.lineWidth = 1.6; [bar stroke];
            UIBezierPath *dot = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(4.0 + (i == 1 ? 11 : 4), 4.9 + i * 4.6, 3.8, 3.8)];
            [[UIColor colorWithRed:0.20 green:0.72 blue:0.62 alpha:1.0] setFill]; [dot fill];
        }
        (void)ctx;
    }];
}

static void ModifyMoreVC(id vc) {
    id mgr = IvarOf(vc, "m_tableViewMgr");
    if (!mgr) return;
    SEL allSecSel = NSSelectorFromString(@"getAllSections");
    if (![mgr respondsToSelector:allSecSel]) return;
    NSArray *secs = ((id (*)(id, SEL))objc_msgSend)(mgr, allSecSel);
    if (!secs.count) return;

    BOOL inserted = NO;

    // 1) 独立卡包：第一个非空分组第一行之后
    if (OptOn(kCard) && !MoreHasMark(mgr, kMarkCard)) {
        SEL action = NSSelectorFromString(@"wxopt_openCard:");
        id cell = MakeCell(vc, action, @"卡包", WTIcon());
        if (cell) {
            MarkCell(cell, kMarkCard);
            for (id sec in secs) {
                NSArray *cells = SecAllCells(sec);
                if (cells.count > 0) {
                    NSInteger idx = (cells.count > 1) ? 1 : (NSInteger)cells.count;
                    InsertCellIntoSection(sec, cell, idx);
                    inserted = YES;
                    break;
                }
            }
        }
    }
    // 只有真的插入了新行才刷新，避免每次 appear 都白白触发一次表格重载。
    if (inserted) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SEL reload = NSSelectorFromString(@"reloadTableView");
            if ([mgr respondsToSelector:reload]) ((void (*)(id, SEL))objc_msgSend)(mgr, reload);
        });
    }
}

#pragma mark - 点击：卡包路由 / 设置页

static void OpenCard(id self, SEL _cmd, id sender) {
    UINavigationController *nav = [self isKindOfClass:[UIViewController class]] ?
        ((UIViewController *)self).navigationController : nil;
    if (!nav) {
        UIWindow *w = [UIApplication sharedApplication].keyWindow;
        UIViewController *root = w.rootViewController;
        if ([root isKindOfClass:[UITabBarController class]]) {
            UIViewController *sel = ((UITabBarController *)root).selectedViewController;
            nav = sel.navigationController ?: (UINavigationController *)sel;
        } else if ([root isKindOfClass:[UINavigationController class]]) nav = (UINavigationController *)root;
    }
    if (!nav) return;
    Class reg = objc_getClass("MMUIRouteRegistry");
    SEL route = NSSelectorFromString(@"openCardHolderWeAppWithNavigationController:");
    if (reg && [reg respondsToSelector:route]) ((void (*)(id, SEL, id))objc_msgSend)(reg, route, nav);
}

@interface WXOptVC : UITableViewController
@end

@implementation WXOptVC
- (instancetype)init { return [super initWithStyle:UITableViewStyleGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"微信优化";
    self.tableView.backgroundColor = [UIColor systemBackgroundColor];
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 16, 0, 0);
    self.tableView.sectionHeaderHeight = CGFLOAT_MIN;
    self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1, CGFLOAT_MIN)];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 1; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return 4; }
- (CGFloat)tableView:(UITableView *)t heightForHeaderInSection:(NSInteger)s { return CGFLOAT_MIN; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return @"独立卡包：开 = 显示入口\n屏蔽小薇：开 = 隐藏入口\n屏蔽作品：开 = 隐藏这一行\n屏蔽小店：开 = 隐藏这一行\n改动后重进「我」页生效";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    static NSString *cid = @"optcell";
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:cid];
    if (!c) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        UISwitch *sw = [UISwitch new];
        sw.tag = 1000;
        [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    NSArray *titles = @[@"独立卡包", @"屏蔽小薇", @"屏蔽作品", @"屏蔽小店"];
    NSArray *keys = @[kCard, kXiaoWei, kWorks, kShop];
    c.backgroundColor = [UIColor systemBackgroundColor];
    c.textLabel.text = titles[ip.row];
    c.textLabel.font = [UIFont systemFontOfSize:17];
    UISwitch *sw = (UISwitch *)c.accessoryView;
    sw.on = OptOn(keys[ip.row]);
    sw.tag = 1000 + ip.row;
    return c;
}
- (void)switchChanged:(UISwitch *)sw {
    NSArray *keys = @[kCard, kXiaoWei, kWorks, kShop];
    NSInteger i = sw.tag - 1000;
    if (i >= 0 && i < keys.count) {
        OptSet(keys[i], sw.on);
        OLog(@"开关 %@ -> %d", keys[i], sw.on);
    }
}
@end

static void OpenSettings(id self, SEL _cmd, id sender) {
    UIViewController *vc = (UIViewController *)self;
    WXOptVC *s = [WXOptVC new];
    UINavigationController *nav = vc.navigationController;
    if (nav) { [nav pushViewController:s animated:YES]; return; }
    // 兜底：包一层导航从当前控制器 present
    UINavigationController *n2 = [[UINavigationController alloc] initWithRootViewController:s];
    [vc presentViewController:n2 animated:YES completion:nil];
}

#pragma mark - 屏蔽：小店 / 作品（按 _dr_viewId）

static BOOL IsBlockedViewId(NSString *v) {
    if (v.length == 0) return NO;
    if ([v isEqualToString:@"wx_profile_ecs_shop_entrance"] && OptOn(kShop)) return YES;
    if ([v isEqualToString:@"wx_profile_finder_entrance"] && OptOn(kWorks)) return YES;
    return NO;
}

static NSString *ViewIdOf(id cell) {
    if (!cell) return nil;
    Ivar iv = class_getInstanceVariable([cell class], "_dr_viewId");
    if (!iv) {
        Class c = [cell class];
        while (c && !iv) { c = class_getSuperclass(c); if (c) iv = class_getInstanceVariable(c, "_dr_viewId"); }
    }
    if (!iv) return nil;
    id v = object_getIvar(cell, iv);
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

static void (*gOrigAddCell)(id, SEL, id) = NULL;
static void (*gOrigInsertCell)(id, SEL, id, NSInteger) = NULL;

static void HookAddCell(id self, SEL _cmd, id cell) {
    if (IsBlockedViewId(ViewIdOf(cell))) return;
    if (gOrigAddCell) gOrigAddCell(self, _cmd, cell);
}
static void HookInsertCell(id self, SEL _cmd, id cell, NSInteger idx) {
    if (IsBlockedViewId(ViewIdOf(cell))) return;
    if (gOrigInsertCell) gOrigInsertCell(self, _cmd, cell, idx);
}

#pragma mark - 屏蔽：小薇

static BOOL IsXiaoWeiName(NSString *s) {
    if (!s.length) return NO;
    NSString *low = s.lowercaseString;
    return ([low containsString:@"xiaowei"] || [low containsString:@"chatbot"]);
}

#pragma mark - 屏蔽：加号面板的小薇入口

static BOOL (*gOrigEntryXiaoWei)(id, SEL) = NULL;
static BOOL HookEntryXiaoWei(id self, SEL _cmd) {
    if (OptOn(kXiaoWei)) return NO;   // 构建加号面板条目时直接跳过「问小微」
    return gOrigEntryXiaoWei ? gOrigEntryXiaoWei(self, _cmd) : NO;
}

static void (*gOrigOnXiaoWeiClick)(id, SEL, id) = NULL;
static void HookOnXiaoWeiClick(id self, SEL _cmd, id sender) {
    if (OptOn(kXiaoWei)) { OLog(@"拦截加号面板小薇点击"); return; }
    if (gOrigOnXiaoWeiClick) gOrigOnXiaoWeiClick(self, _cmd, sender);
}

static BOOL (*gOrigAskFloatAllowed)(id, SEL) = NULL;
static BOOL HookAskFloatAllowed(id self, SEL _cmd) {
    if (OptOn(kXiaoWei)) return NO;   // 聊天页的小薇浮动入口不再显示
    return gOrigAskFloatAllowed ? gOrigAskFloatAllowed(self, _cmd) : NO;
}

// 微信主界面左上角的「小薇眼睛」入口（MainFrameLeftBarView）。
// 它是标题栏固定按钮，没有列表数据源；直接不生成图标并禁用交互。
static void ClearXiaoWeiLeftBar(id bar) {
    if (!bar || !OptOn(kXiaoWei) || ![bar isKindOfClass:[UIView class]]) return;
    UIView *v = (UIView *)bar;
    id icon = IvarOf(bar, "_iconView");
    if ([icon isKindOfClass:[UIImageView class]]) ((UIImageView *)icon).image = nil;
    id red = IvarOf(bar, "_cbtAsstHomeReddotView");
    if ([red isKindOfClass:[UIView class]]) ((UIView *)red).hidden = YES;
    id edu = IvarOf(bar, "_educationLabel");
    if ([edu isKindOfClass:[UIView class]]) ((UIView *)edu).hidden = YES;
    id anim = IvarOf(bar, "_newbieAnimationView");
    if ([anim isKindOfClass:[UIView class]]) ((UIView *)anim).hidden = YES;
    v.userInteractionEnabled = NO;
    v.accessibilityElementsHidden = YES;
}

static void (*gOrigRefreshLeftBar)(id, SEL) = NULL;
static void HookRefreshLeftBar(id self, SEL _cmd) {
    if (OptOn(kXiaoWei)) {
        ClearXiaoWeiLeftBar(self);
        return;
    }
    if (gOrigRefreshLeftBar) gOrigRefreshLeftBar(self, _cmd);
    UIView *v = (UIView *)self;
    id icon = IvarOf(self, "_iconView");
    if ([icon isKindOfClass:[UIImageView class]]) ((UIImageView *)icon).hidden = NO;
    v.userInteractionEnabled = YES;
    v.accessibilityElementsHidden = NO;
}

static void (*gOrigPush)(id, SEL, UIViewController *, BOOL) = NULL;
static void HookPush(id self, SEL cmd, UIViewController *vc, BOOL animated) {
    @try {
        if (OptOn(kXiaoWei) && vc && IsXiaoWeiName(NSStringFromClass([vc class]))) {
            OLog(@"拦截小微 push: %@", NSStringFromClass([vc class]));
            return;
        }
    } @catch (NSException *e) { (void)e; }
    if (gOrigPush) gOrigPush(self, cmd, vc, animated);
}

static void (*gOrigXWWillAppear)(id, SEL, BOOL) = NULL;
static void HookXWWillAppear(id self, SEL cmd, BOOL animated) {
    if (gOrigXWWillAppear) gOrigXWWillAppear(self, cmd, animated);
    @try {
        if (!OptOn(kXiaoWei) || !IsXiaoWeiName(NSStringFromClass([self class]))) return;
        UIViewController *vc = (UIViewController *)self;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (vc.navigationController && vc.navigationController.topViewController == vc)
                [vc.navigationController popViewControllerAnimated:NO];
            else if (vc.presentingViewController)
                [vc dismissViewControllerAnimated:NO completion:nil];
        });
    } @catch (NSException *e) { (void)e; }
}

static void HideXWViews(UIView *v, int depth) {
    if (!v || depth > 48 || !OptOn(kXiaoWei)) return;
    @try {
        NSString *cn = NSStringFromClass([v class]);
        if ([cn isEqualToString:@"MainFrameLeftBarView"]) ClearXiaoWeiLeftBar(v);
        else if (IsXiaoWeiName(cn) && !v.hidden) v.hidden = YES;
    } @catch (NSException *e) { (void)e; }
    for (UIView *s in v.subviews) HideXWViews(s, depth + 1);
}
static void SweepXW(void) {
    if (!OptOn(kXiaoWei)) return;
    for (UIWindow *w in [UIApplication sharedApplication].windows) if (!w.isHidden) HideXWViews(w, 0);
}


#pragma mark - 设置页（我 → 设置 → 功能）里插入「微信优化」入口

static NSString *CellText(UITableViewCell *c) {
    if (c.textLabel.text.length) return c.textLabel.text;
    for (UIView *v in c.contentView.subviews)
        if ([v isKindOfClass:[UILabel class]] && ((UILabel *)v).text.length) return ((UILabel *)v).text;
    return nil;
}

static BOOL HasPluginSorter(void) { return objc_getClass("WCPluginsMgr") != NULL; }

static void SetupSettingsVC(id vc) {
    if (HasPluginSorter()) return;   // 已交给「插件收纳」显示
    if (![vc isKindOfClass:[UIViewController class]]) return;
    UIView *root = ((UIViewController *)vc).view;
    UITableView *tv = nil;
    // 找 UITableView
    {
        NSMutableArray *q = [NSMutableArray arrayWithObject:root];
        while (q.count) {
            UIView *v = q.lastObject; [q removeLastObject];
            if ([v isKindOfClass:[UITableView class]]) { tv = (UITableView *)v; break; }
            for (UIView *s in v.subviews) [q addObject:s];
        }
    }
    if (!tv) return;

    id mgr = (id)tv.dataSource;
    SEL allSec = NSSelectorFromString(@"getAllSections");
    if (![mgr respondsToSelector:allSec]) {
        id cand = IvarOf(vc, "m_tableViewMgr");
        if (cand && [cand respondsToSelector:allSec]) mgr = cand;
        else { OLog(@"设置页找不到 manager"); return; }
    }
    if (MoreHasMark(mgr, kMarkOpt)) return;
    NSArray *secs = ((id (*)(id, SEL))objc_msgSend)(mgr, allSec);

    // 找含「聊天」的那一组（= 功能）
    NSInteger target = -1;
    for (UITableViewCell *c in tv.visibleCells) {
        NSString *t = CellText(c);
        if ([t isEqualToString:@"聊天"] || [t isEqualToString:@"音视频通话"] || [t isEqualToString:@"其他功能"]) {
            NSIndexPath *ip = [tv indexPathForCell:c];
            if (ip) { target = ip.section; break; }
        }
    }
    if (target < 0 || target >= (NSInteger)secs.count) { OLog(@"设置页没找到「功能」分组"); return; }
    id sec = secs[target];

    SEL action = NSSelectorFromString(@"wxopt_openSettings:");
    if (![vc respondsToSelector:action]) { OLog(@"设置页没有 wxopt_openSettings:（方法没加上）"); return; }
    id cell = MakeCell(vc, action, @"微信优化", nil);
    if (!cell) return;
    MarkCell(cell, kMarkOpt);
    NSArray *cells = SecAllCells(sec);
    InsertCellIntoSection(sec, cell, (NSInteger)cells.count);

    dispatch_async(dispatch_get_main_queue(), ^{
        SEL reload = NSSelectorFromString(@"reloadTableView");
        if ([mgr respondsToSelector:reload]) ((void (*)(id, SEL))objc_msgSend)(mgr, reload);
    });
    OLog(@"设置页已插入 微信优化 到 section=%ld", (long)target);
}

static void (*gOrigSetWillAppear)(id, SEL, BOOL) = NULL;
static void HookSetWillAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigSetWillAppear) gOrigSetWillAppear(self, _cmd, animated);
    SetupSettingsVC(self);
}
static void (*gOrigSetDidAppear)(id, SEL, BOOL) = NULL;
static void HookSetDidAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigSetDidAppear) gOrigSetDidAppear(self, _cmd, animated);
    SetupSettingsVC(self);
}

#pragma mark - 「我」页 hooks

static void (*gOrigAddWCMall)(id, SEL) = NULL;
static void (*gOrigMoreWillAppear)(id, SEL, BOOL) = NULL;

static void HookAddWCMall(id self, SEL _cmd) {
    if (gOrigAddWCMall) gOrigAddWCMall(self, _cmd);
    ModifyMoreVC(self);
}
static void HookMoreWillAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigMoreWillAppear) gOrigMoreWillAppear(self, _cmd, animated);
    ModifyMoreVC(self);
}


#pragma mark - 注册到「插件收纳」(wcplugins)

static void RegisterToPluginSorter(void) {
    Class mgrCls = objc_getClass("WCPluginsMgr");
    if (!mgrCls) return;   // 没装插件收纳 → 走设置页入口
    @try {
        SEL shared = NSSelectorFromString(@"sharedInstance");
        if (![mgrCls respondsToSelector:shared]) return;
        id mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, shared);
        SEL reg = NSSelectorFromString(@"registerControllerWithTitle:version:controller:");
        if (!mgr || ![mgr respondsToSelector:reg]) { OLog(@"插件收纳没有 registerController 方法"); return; }
        // 反汇编确认：pushPluginController 里是 NSClassFromString(controller) → [cls alloc] → init → 要传类名字符串
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(mgr, reg, @"微信优化", kPluginVersion, @"WXOptVC");
        OLog(@"已注册到插件收纳");
    } @catch (NSException *e) { OLog(@"注册插件收纳异常: %@", e.reason); }
}

#pragma mark - 安装

__attribute__((constructor)) static void WXOptInit(void) {
    OLog(@"=== 微信优化 v%@ 加载 ===", kPluginVersion);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        IMP old = NULL;

        // 1) 「我」页
        Class more = objc_getClass("MoreViewController");
        if (more) {
            class_addMethod(more, NSSelectorFromString(@"wxopt_openCard:"), (IMP)OpenCard, "v@:@");
            class_addMethod(more, NSSelectorFromString(@"wxopt_openSettings:"), (IMP)OpenSettings, "v@:@");
            old = HookOwnMethod(more, NSSelectorFromString(@"addWCMallSection"), (IMP)HookAddWCMall);
            if (old) gOrigAddWCMall = (void (*)(id, SEL))old;
            old = HookOwnMethod(more, @selector(viewWillAppear:), (IMP)HookMoreWillAppear);
            if (old) gOrigMoreWillAppear = (void (*)(id, SEL, BOOL))old;
        }

        // 2) 行过滤
        Class sec = objc_getClass("WCTableViewSectionManager");
        if (sec) {
            old = HookOwnMethod(sec, NSSelectorFromString(@"addCell:"), (IMP)HookAddCell);
            if (old) gOrigAddCell = (void (*)(id, SEL, id))old;
            old = HookOwnMethod(sec, NSSelectorFromString(@"insertCell:atIndex:"), (IMP)HookInsertCell);
            if (old) gOrigInsertCell = (void (*)(id, SEL, id, NSInteger))old;
        }

        // 2.5) 设置页
        // NewSettingViewController 自己没有实现 viewWillAppear:/viewDidAppear:。
        // v1.1.0 直接 method_setImplementation(class_getInstanceMethod(...)) 会改到公共父类，
        // 让整个 App 的视图控制器都跑进来；v1.1.1 改为只在目标类上补覆盖方法。
        Class svc = objc_getClass("NewSettingViewController");
        if (svc) {
            class_addMethod(svc, NSSelectorFromString(@"wxopt_openSettings:"), (IMP)OpenSettings, "v@:@");
            old = HookOwnMethod(svc, @selector(viewWillAppear:), (IMP)HookSetWillAppear);
            if (old) gOrigSetWillAppear = (void (*)(id, SEL, BOOL))old;
            old = HookOwnMethod(svc, @selector(viewDidAppear:), (IMP)HookSetDidAppear);
            if (old) gOrigSetDidAppear = (void (*)(id, SEL, BOOL))old;
            OLog(@"设置页 hook 完成: %@ (will=%d did=%d)", NSStringFromClass(svc), gOrigSetWillAppear != NULL, gOrigSetDidAppear != NULL);
        } else {
            OLog(@"没找到 NewSettingViewController");
        }

        // 3) 小薇
        old = HookOwnMethod([UINavigationController class], @selector(pushViewController:animated:), (IMP)HookPush);
        if (old) gOrigPush = (void (*)(id, SEL, UIViewController *, BOOL))old;
        Class page = objc_getClass("ChatBotFlutterVoIPViewController");
        if (page) {
            old = HookOwnMethod(page, @selector(viewWillAppear:), (IMP)HookXWWillAppear);
            if (old) gOrigXWWillAppear = (void (*)(id, SEL, BOOL))old;
        }

        // 4) 加号面板：让数据源不再构建「问小微」；点击处理再兜一层。
        Class entry = objc_getClass("MsgSendOpEntry");
        SEL xwGetter = NSSelectorFromString(@"xiaowei");
        if (entry) {
            Method getter = class_getInstanceMethod(entry, xwGetter);
            const char *types = getter ? method_getTypeEncoding(getter) : NULL;
            if (types && types[0] == 'B') {
                old = HookOwnMethod(entry, xwGetter, (IMP)HookEntryXiaoWei);
                if (old) gOrigEntryXiaoWei = (BOOL (*)(id, SEL))old;
            }
        }
        Class input = objc_getClass("MMInputToolView");
        if (input) {
            old = HookOwnMethod(input, NSSelectorFromString(@"onXiaoWeiButtonClicked:"), (IMP)HookOnXiaoWeiClick);
            if (old) gOrigOnXiaoWeiClick = (void (*)(id, SEL, id))old;
        }

        // 5) 聊天页小薇浮动入口：场景判断直接返回不允许，原逻辑会顺手隐藏已有按钮。
        Class base = objc_getClass("BaseMsgContentViewController");
        if (base) {
            old = HookOwnMethod(base, NSSelectorFromString(@"isAskXiaoweiFloatButtonSceneAllowed"), (IMP)HookAskFloatAllowed);
            if (old) gOrigAskFloatAllowed = (BOOL (*)(id, SEL))old;
        }

        // 5.5) 微信主界面左上角的小薇眼睛图标：不要生成图片，不只等它显示后再藏。
        Class leftBar = objc_getClass("MainFrameLeftBarView");
        if (leftBar) {
            old = HookOwnMethod(leftBar, NSSelectorFromString(@"refreshIconImage"), (IMP)HookRefreshLeftBar);
            if (old) gOrigRefreshLeftBar = (void (*)(id, SEL))old;
        }

        // 6) 仅作兜底：把仍冒出来的小薇相关视图藏掉（类名含 XiaoWei / ChatBot）。
        // 先立即清一次已经建好的入口，之后才交给定时兜底。
        SweepXW();
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) { SweepXW(); }];
        OLog(@"安装完成: more=%d addCell=%d insert=%d push=%d 加号禁用=%d 点击兜底=%d 浮窗禁用=%d 左栏=%d",
             more != NULL, gOrigAddCell != NULL, gOrigInsertCell != NULL, gOrigPush != NULL,
             gOrigEntryXiaoWei != NULL, gOrigOnXiaoWeiClick != NULL, gOrigAskFloatAllowed != NULL,
             gOrigRefreshLeftBar != NULL);
        RegisterToPluginSorter();
    });
}
