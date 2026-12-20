// LCExternalDisplay: LiveContainer tweak that makes AirPlay / external displays work in guest apps on iOS 27.
//
// Apps linked against the iOS 27 SDK (LiveContainer is) no longer get a
// windowExternalDisplayNonInteractive scene automatically. They must register a
// UISceneAccessory from a presented view controller. Guest apps never do, so this
// registers one on their behalf, using the external display scene configuration
// declared in the guest's own Info.plist. UNTESTED: the ObjC selector names for the
// accessory API are looked up at runtime (the API is only documented for Swift).
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

static const void *kRegistrationKey = &kRegistrationKey;
static id gConfig = nil;
static BOOL gConfigResolved = NO;

static id LCResolveConfig(void) {
    if(gConfigResolved) return gConfig;
    gConfigResolved = YES;
    NSDictionary *manifest = NSBundle.mainBundle.infoDictionary[@"UIApplicationSceneManifest"];
    NSDictionary *configs = [manifest[@"UISceneConfigurations"] isKindOfClass:NSDictionary.class] ? manifest[@"UISceneConfigurations"] : nil;
    NSDictionary *entry = nil;
    for(NSString *key in @[@"UIWindowSceneSessionRoleExternalDisplayNonInteractive", @"UIWindowSceneSessionRoleExternalDisplay"]) {
        NSArray *arr = configs[key];
        if([arr isKindOfClass:NSArray.class] && arr.count > 0 && [arr[0] isKindOfClass:NSDictionary.class]) { entry = arr[0]; break; }
    }
    if(!entry) { NSLog(@"[LCExternalDisplay] guest declares no external display scene, doing nothing"); return nil; }
    NSString *name = entry[@"UISceneConfigurationName"];
    UISceneConfiguration *c = [[UISceneConfiguration alloc] initWithName:(name.length ? name : @"LCExternalDisplay") sessionRole:UIWindowSceneSessionRoleExternalDisplayNonInteractive];
    NSString *delegateName = entry[@"UISceneDelegateClassName"];
    Class dc = delegateName.length ? NSClassFromString(delegateName) : nil;
    if(dc) c.delegateClass = dc;
    NSLog(@"[LCExternalDisplay] using guest scene config name=%@ delegate=%@", name, delegateName);
    gConfig = c;
    return c;
}

static id LCMakeAccessory(id config) {
    Class cls = NSClassFromString(@"UISceneAccessory");
    if(!cls) { NSLog(@"[LCExternalDisplay] UISceneAccessory class not found"); return nil; }
    for(NSString *n in @[@"externalNonInteractiveWithSceneConfiguration:", @"externalNonInteractiveSceneConfiguration:", @"externalNonInteractive:"]) {
        SEL s = NSSelectorFromString(n);
        if([cls respondsToSelector:s]) return ((id(*)(Class, SEL, id))objc_msgSend)(cls, s, config);
    }
    NSLog(@"[LCExternalDisplay] no known externalNonInteractive factory selector on UISceneAccessory");
    return nil;
}

@interface UIViewController (LCExternalDisplay)
@end
@implementation UIViewController (LCExternalDisplay)
- (void)lcext_viewDidAppear:(BOOL)animated {
    [self lcext_viewDidAppear:animated];
    if(objc_getAssociatedObject(self, kRegistrationKey)) return;
    NSString *cn = NSStringFromClass(self.class);
    if([cn hasPrefix:@"_"] || [cn hasPrefix:@"UIInput"] || [cn hasPrefix:@"UISystem"] || [cn hasPrefix:@"UIAlert"]) return;
    id config = LCResolveConfig();
    if(!config) return;
    SEL reg = NSSelectorFromString(@"registerSceneAccessory:");
    if(![self respondsToSelector:reg]) { NSLog(@"[LCExternalDisplay] registerSceneAccessory: not available"); return; }
    id accessory = LCMakeAccessory(config);
    if(!accessory) return;
    id registration = ((id(*)(id, SEL, id))objc_msgSend)(self, reg, accessory);
    // keep the registration alive, otherwise the accessory is dropped
    objc_setAssociatedObject(self, kRegistrationKey, registration ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSLog(@"[LCExternalDisplay] registered external display accessory on %@ -> %@", cn, registration);
}
@end

__attribute__((constructor)) static void LCExternalDisplayInit(void) {
    if(@available(iOS 27.0, *)) {
        Method a = class_getInstanceMethod(UIViewController.class, @selector(viewDidAppear:));
        Method b = class_getInstanceMethod(UIViewController.class, @selector(lcext_viewDidAppear:));
        method_exchangeImplementations(a, b);
        NSLog(@"[LCExternalDisplay] loaded");
    }
}
