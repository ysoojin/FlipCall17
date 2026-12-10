#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

static id Obj(id o,const char *n) {
 SEL s=sel_registerName(n);
 return [o respondsToSelector:s] ? ((id(*)(id,SEL))objc_msgSend)(o,s):nil;
}
static BOOL Flag(id o,const char *n) {
 SEL s=sel_registerName(n);
 return [o respondsToSelector:s] && ((BOOL(*)(id,SEL))objc_msgSend)(o,s);
}
static id Center(void){return Obj(NSClassFromString(@"TUCallCenter"),"sharedInstance");}
static id Ringing(void){
 id c=Obj(Center(),"incomingCall"); SEL s=sel_registerName("status");
 if(!c || ![c respondsToSelector:s] || !Flag(c,"isIncoming") || Flag(c,"isSOS"))return nil;
 return ((int(*)(id,SEL))objc_msgSend)(c,s)==4?c:nil;
}
static NSString *CallID(id c){
 id v=Obj(c,"uniqueProxyIdentifier");
 return [v isKindOfClass:NSString.class] && [v length]?v:nil;
}
static BOOL Setting(NSString *key,BOOL fallback){
 CFPropertyListRef v=CFPreferencesCopyAppValue((__bridge CFStringRef)key,CFSTR("com.local.flipcall17"));
 if(!v)return fallback;
 id value=CFBridgingRelease(v);
 return [value isKindOfClass:NSNumber.class]?[value boolValue]:fallback;
}
static void SettingsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
 dispatch_async(dispatch_get_main_queue(), ^{ CFPreferencesAppSynchronize(CFSTR("com.local.flipcall17")); });
}
static NSString *lastMuted;
static NSTimeInterval lastAction;
static void Act(NSString *source,NSString *expected){
 @try{
  if(!Setting(@"Enabled",YES)||!Setting(source,YES))return;
  id c=Ringing(); NSString *cid=CallID(c);
  if(!cid||![cid isEqualToString:expected])return;
  NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
  if(now-lastAction<1.0)return;
  BOOL muted=Flag(c,"shouldSuppressRingtone");
  if(muted && [lastMuted isEqualToString:cid] && Setting(@"Decline",NO)){
   id center=Center(); SEL end=sel_registerName("disconnectCall:");
   if([center respondsToSelector:end] && [CallID(Ringing()) isEqualToString:cid]){
    lastAction=now;lastMuted=nil;
    ((void(*)(id,SEL,id))objc_msgSend)(center,end,c);
   } return;
  }
  SEL suppress=sel_registerName("suppressRingtone"), setter=sel_registerName("setShouldSuppressRingtone:");
  if([c respondsToSelector:suppress])((void(*)(id,SEL))objc_msgSend)(c,suppress);
  else if([c respondsToSelector:setter])((void(*)(id,SEL,BOOL))objc_msgSend)(c,setter,YES);
  else {NSLog(@"[FlipCall17] No supported mute selector");return;}
  lastMuted=[cid copy];lastAction=now;
  NSLog(@"[FlipCall17] mute requested");
 }@catch(NSException *e){NSLog(@"[FlipCall17] %@",e.name);}
}
static CMMotionManager *motion;
static NSTimer *pollTimer;
static NSString *motionCall;
static BOOL armed;
static NSUInteger upSamples,downSamples;
static void Poll(void){
 @try{
  NSString *cid=CallID(Ringing());
  if(!cid||!Setting(@"Enabled",YES)||!Setting(@"Flip",YES)){
   if(motion.deviceMotionActive)[motion stopDeviceMotionUpdates];
   motionCall=nil;armed=NO;upSamples=downSamples=0;if(!cid)lastMuted=nil;return;
  }
  if(![motionCall isEqualToString:cid]){motionCall=[cid copy];armed=NO;upSamples=downSamples=0;}
  if(!motion.deviceMotionAvailable)return;
  if(!motion.deviceMotionActive){motion.deviceMotionUpdateInterval=0.1;[motion startDeviceMotionUpdates];return;}
  CMDeviceMotion *sample=motion.deviceMotion;
  if(!sample||NSProcessInfo.processInfo.systemUptime-sample.timestamp>1.0)return;
  double z=sample.gravity.z;
  upSamples=z< -0.75?MIN(upSamples+1,3):0;
  downSamples=z>0.75?MIN(downSamples+1,3):0;
  if(upSamples>=3)armed=YES;
  if(armed&&downSamples>=3){armed=NO;upSamples=downSamples=0;Act(@"Flip",cid);}
 }@catch(NSException *e){NSLog(@"[FlipCall17] %@",e.name);}
}
static void (*OriginalSendEvent)(id,SEL,UIEvent *);
static BOOL Blank(UITouch *t){
 UIView *v=t.view;UIWindow *w=t.window;
 if(!v||!w||w.hidden||w.alpha<0.9||w.bounds.size.height<UIScreen.mainScreen.bounds.size.height*0.8)return NO;
 CGPoint p=[t locationInView:w];CGFloat h=w.bounds.size.height;
 if(p.y<h*0.76||p.y>h*0.90)return NO;
 for(UIView *a=v;a;a=a.superview)
  if([a isKindOfClass:UIControl.class]||a.gestureRecognizers.count||[a isKindOfClass:UIScrollView.class])return NO;
 return YES;
}
static void SendEvent(id self,SEL cmd,UIEvent *event){
 NSString *cid=nil;
 @try{
  if(event.type==UIEventTypeTouches&&event.allTouches.count==1&&Setting(@"Tap",YES)){
   UITouch *t=event.allTouches.anyObject;
   if(t.phase==UITouchPhaseEnded&&t.tapCount==1&&Blank(t))cid=[CallID(Ringing()) copy];
  }
 }@catch(NSException *e){NSLog(@"[FlipCall17] %@",e.name);}
 OriginalSendEvent(self,cmd,event);
 if(cid)dispatch_async(dispatch_get_main_queue(),^{Act(@"Tap",cid);});
}
__attribute__((constructor)) static void Start(void){
 @autoreleasepool{
  NSString *bundle=NSBundle.mainBundle.bundleIdentifier;
  BOOL sb=[bundle isEqualToString:@"com.apple.springboard"];
  BOOL incall=[bundle isEqualToString:@"com.apple.InCallService"];
  if(!sb&&!incall)return;
  CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, SettingsChanged, CFSTR("com.local.flipcall17/settingschanged"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
  dlopen("/System/Library/PrivateFrameworks/TelephonyUtilities.framework/TelephonyUtilities",RTLD_LAZY);
  dispatch_async(dispatch_get_main_queue(),^{
   if(sb){
    motion=[CMMotionManager new];
    pollTimer=[NSTimer timerWithTimeInterval:0.2 repeats:YES block:^(__unused NSTimer *timer){Poll();}];
    [[NSRunLoop mainRunLoop] addTimer:pollTimer forMode:NSRunLoopCommonModes];
   }else{
    Method m=class_getInstanceMethod(UIApplication.class,@selector(sendEvent:));
    if(m)OriginalSendEvent=(void*)method_setImplementation(m,(IMP)SendEvent);
   }
   NSLog(@"[FlipCall17] loaded in %@",bundle);
  });
 }
}
