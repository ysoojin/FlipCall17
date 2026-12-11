#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <math.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <errno.h>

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
// Opt-in diagnostics: no caller identifiers, phone numbers, or touch coordinates.
static void Trace(NSString *message){
 if(!Setting(@"Debug",NO))return;
 NSString *bundle=NSBundle.mainBundle.bundleIdentifier;
 NSString *name=[bundle isEqualToString:@"com.apple.springboard"]?@"SpringBoard":@"InCallService";
 NSString *path=[@"/var/mobile/Media" stringByAppendingPathComponent:[NSString stringWithFormat:@"FlipCall17-%@.log",name]];
 int fd=open(path.fileSystemRepresentation,O_WRONLY|O_CREAT|O_APPEND|O_NOFOLLOW,0600);
 if(fd<0){NSLog(@"[FlipCall17] log open failed: %d",errno);return;}
 struct stat st;
 if(fstat(fd,&st)==0 && S_ISREG(st.st_mode)){
  if(st.st_size>65536)ftruncate(fd,0);
  NSString *line=[NSString stringWithFormat:@"%@ %@\n",NSDate.date,message];
  NSData *data=[line dataUsingEncoding:NSUTF8StringEncoding];
  (void)write(fd,data.bytes,data.length);
 }
 close(fd);
}
static void SettingsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
 dispatch_async(dispatch_get_main_queue(), ^{ CFPreferencesAppSynchronize(CFSTR("com.local.flipcall17")); Trace(@"settings changed"); });
}
static NSString *lastMuted;
static NSTimeInterval lastAction;
static void Act(NSString *source,NSString *expected){
 @try{
  if(!Setting(@"Enabled",YES)||!Setting(source,YES))return;
  id c=Ringing(); NSString *cid=CallID(c);
  if(!cid||![cid isEqualToString:expected]){Trace(@"action: no matching incoming call");return;}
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
  else {Trace(@"action: no mute selector");NSLog(@"[FlipCall17] No supported mute selector");return;}
  lastMuted=[cid copy];lastAction=now;
  Trace([NSString stringWithFormat:@"action: mute requested (%@)",source]);NSLog(@"[FlipCall17] mute requested");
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
  if(![motionCall isEqualToString:cid]){Trace(@"poll: incoming call detected");motionCall=[cid copy];armed=NO;upSamples=downSamples=0;}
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
static void (*OriginalWindowEvent)(id,SEL,UIEvent *);
static BOOL inEvent;
// Restrict taps to the incoming-call UI, not arbitrary SpringBoard windows.
static BOOL CallSurface(UIView *v){
 if([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.InCallService"])return YES;
 for(UIResponder *r=v;r;r=r.nextResponder){
  NSString *n=NSStringFromClass(r.class).lowercaseString;
  if([n containsString:@"incomingcall"]||[n containsString:@"incomingphone"]||[n containsString:@"callwaiting"]||[n containsString:@"callview"]||[n containsString:@"callcontainer"]||[n containsString:@"callbackground"]||[n containsString:@"callalert"]||[n containsString:@"callpresentation"])return YES;
 }
 return NO;
}
static BOOL Blank(UITouch *t){
 UIView *v=t.view;UIWindow *w=t.window;
 if(!v||!w)return NO;
 // iOS 17 delivers the tested taps through the system gesture overlay.
 // Observe only during a ringing call; never consume or cancel system events.
 BOOL systemGesture=[NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"] &&
  [NSStringFromClass(v.class) isEqualToString:@"UISystemGestureView"] &&
  [NSStringFromClass(w.class) isEqualToString:@"_UISystemGestureWindow"];
 if(systemGesture){
  if(!Ringing())return NO;
  CGPoint point=[w convertPoint:[t locationInView:w] toCoordinateSpace:w.screen.coordinateSpace];
  CGRect bounds=w.screen.coordinateSpace.bounds;
  CGFloat bottom=CGRectGetMaxY(bounds),height=CGRectGetHeight(bounds);
  BOOL allowed=height>0 && point.y>=bottom-height*0.25 && point.y<=bottom && point.x>=CGRectGetMinX(bounds)+16 && point.x<=CGRectGetMaxX(bounds)-16;
  Trace([NSString stringWithFormat:@"system gesture: lower zone=%d",allowed]);
  return allowed;
 }
 if(w.hidden||w.alpha<0.9||w.bounds.size.height<UIScreen.mainScreen.bounds.size.height*0.8)return NO;
 CGPoint p=[t locationInView:w];CGFloat h=w.bounds.size.height;
 if(p.y<h*0.65||p.y>h-MAX(w.safeAreaInsets.bottom,24.0))return NO;
 if(!CallSurface(v))return NO;
 for(UIView *a=v;a;a=a.superview){
  if([a isKindOfClass:UIControl.class]||[a isKindOfClass:UIScrollView.class])return NO;
  NSString *n=NSStringFromClass(a.class).lowercaseString;
  if([n containsString:@"button"]||[n containsString:@"slider"]||[n containsString:@"keypad"])return NO;
 }
 return YES;
}
static CGPoint touchStart;
static NSTimeInterval touchStartTime;
static NSString *touchCall;
static BOOL touchMoved;
static CGPoint ScreenPoint(UITouch *t){
 UIWindow *w=t.window;
 return w?[w convertPoint:[t locationInView:w] toCoordinateSpace:w.screen.coordinateSpace]:CGPointZero;
}
static void HandleEvent(id self,SEL cmd,UIEvent *event,void (*original)(id,SEL,UIEvent *)){
 if(inEvent){original(self,cmd,event);return;}
 inEvent=YES;
 NSString *cid=nil;
 @try{
  if(event.type==UIEventTypeTouches&&Setting(@"Enabled",YES)&&Setting(@"Tap",YES)){
   UITouch *t=nil;
   NSUInteger active=0;
   for(UITouch *candidate in event.allTouches){
    if(candidate.phase==UITouchPhaseBegan||candidate.phase==UITouchPhaseMoved||candidate.phase==UITouchPhaseStationary)active++;
    if(candidate.phase==UITouchPhaseBegan||candidate.phase==UITouchPhaseEnded||candidate.phase==UITouchPhaseMoved||candidate.phase==UITouchPhaseCancelled)t=candidate;
   }
   if(active>1){touchCall=nil;touchMoved=YES;}
   else if(t&&t.phase==UITouchPhaseBegan){
    NSString *ringing=CallID(Ringing());
    BOOL blank=Blank(t);
    touchCall=blank?[ringing copy]:nil;
    touchStart=ScreenPoint(t);
    touchStartTime=NSProcessInfo.processInfo.systemUptime;
    touchMoved=NO;
    if(ringing)Trace([NSString stringWithFormat:@"touch began: eligible=%d count=%lu",blank,(unsigned long)event.allTouches.count]);
   }else if(t&&t.phase==UITouchPhaseMoved&&touchCall){
    CGPoint p=ScreenPoint(t);
    if(hypot(p.x-touchStart.x,p.y-touchStart.y)>30)touchMoved=YES;
   }else if(t&&t.phase==UITouchPhaseCancelled){touchCall=nil;Trace(@"touch cancelled");}
   else if(t&&t.phase==UITouchPhaseEnded){
    CGPoint p=ScreenPoint(t);
    double elapsed=NSProcessInfo.processInfo.systemUptime-touchStartTime;
    double distance=hypot(p.x-touchStart.x,p.y-touchStart.y);
    NSString *current=CallID(Ringing());
    BOOL same=touchCall&&[current isEqualToString:touchCall];
    // UIKit may detach the view/window at touch end; eligibility was verified at touch begin.
    BOOL zone=touchCall!=nil;
    BOOL validTime=elapsed>=0&&elapsed<=1.0;
    BOOL validMove=!touchMoved&&distance<=30;
    if(same&&zone&&validTime&&validMove)cid=[current copy];
    if(current)Trace([NSString stringWithFormat:@"touch ended: accepted=%d tracked=%d sameCall=%d startZone=%d timeOK=%d moveOK=%d",cid!=nil,touchCall!=nil,same,zone,validTime,validMove]);
    touchCall=nil;
   }
  }
 }@catch(NSException *e){touchCall=nil;Trace([NSString stringWithFormat:@"touch error: %@",e.name]);}
 @try{original(self,cmd,event);}@finally{inEvent=NO;}
 if(cid)dispatch_async(dispatch_get_main_queue(),^{Trace(@"bottom tap accepted");Act(@"Tap",cid);});
}
static void SendEvent(id self,SEL cmd,UIEvent *event){HandleEvent(self,cmd,event,OriginalSendEvent);}
static void WindowEvent(id self,SEL cmd,UIEvent *event){HandleEvent(self,cmd,event,OriginalWindowEvent);}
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
   }
   Class cls=object_getClass(UIApplication.sharedApplication);
   SEL selector=@selector(sendEvent:);
   Method m=class_getInstanceMethod(cls,selector);
   if(m){
    OriginalSendEvent=(void*)method_getImplementation(m);
    class_replaceMethod(cls,selector,(IMP)SendEvent,method_getTypeEncoding(m));
   }
   Method wm=class_getInstanceMethod(UIWindow.class,selector);
   if(wm)OriginalWindowEvent=(void*)method_setImplementation(wm,(IMP)WindowEvent);
   Trace([NSString stringWithFormat:@"loaded: app hook=%d window hook=%d",m!=NULL,wm!=NULL]);
   NSLog(@"[FlipCall17] loaded in %@; app hook=%d window hook=%d",bundle,m!=NULL,wm!=NULL);
  });
 }
}
