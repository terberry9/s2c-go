#import "S2CDirectLocationBridge.h"
#import <objc/message.h>

@interface S2CDirectLocationBridge ()
@property (nonatomic, strong, nullable) id simManager;
@property (nonatomic, assign, readwrite) BOOL isSimulating;
@end

@implementation S2CDirectLocationBridge

+ (instancetype)shared {
    static S2CDirectLocationBridge *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[S2CDirectLocationBridge alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        Class cls = NSClassFromString(@"CLSimulationManager");
        if (cls) {
            _simManager = [[cls alloc] init];
        }
    }
    return self;
}

- (BOOL)isAvailable {
    return self.simManager != nil;
}

- (BOOL)setLatitude:(double)latitude
          longitude:(double)longitude
           altitude:(double)altitude
              speed:(double)speed
             course:(double)course
              error:(NSError * _Nullable * _Nullable)error {
    if (!self.simManager) {
        if (error) {
            *error = [NSError errorWithDomain:@"com.s2cgo.zeropc"
                                         code:1001
                                     userInfo:@{NSLocalizedDescriptionKey: @"CLSimulationManager class unavailable on this iOS build."}];
        }
        return NO;
    }

    id mgr = self.simManager;

    SEL selDelivery = NSSelectorFromString(@"setLocationDeliveryBehavior:");
    if ([mgr respondsToSelector:selDelivery]) {
        // 2 = immediate delivery
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(mgr, selDelivery, 2);
    }

    SEL selRepeat = NSSelectorFromString(@"setLocationRepeatBehavior:");
    if ([mgr respondsToSelector:selRepeat]) {
        // 1 = repeat last location continuously
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(mgr, selRepeat, 1);
    }

    SEL selClear = NSSelectorFromString(@"clearSimulatedLocations");
    if ([mgr respondsToSelector:selClear]) {
        ((void (*)(id, SEL))objc_msgSend)(mgr, selClear);
    }

    CLLocationCoordinate2D coord = CLLocationCoordinate2DMake(latitude, longitude);
    CLLocation *loc = [[CLLocation alloc] initWithCoordinate:coord
                                                    altitude:altitude
                                          horizontalAccuracy:5.0
                                            verticalAccuracy:5.0
                                                      course:course >= 0 ? course : 0.0
                                                       speed:speed >= 0 ? speed : 0.0
                                                   timestamp:[NSDate date]];

    SEL selAppend = NSSelectorFromString(@"appendSimulatedLocation:");
    if ([mgr respondsToSelector:selAppend]) {
        ((void (*)(id, SEL, CLLocation *))objc_msgSend)(mgr, selAppend, loc);
    } else {
        if (error) {
            *error = [NSError errorWithDomain:@"com.s2cgo.zeropc"
                                         code:1002
                                     userInfo:@{NSLocalizedDescriptionKey: @"CLSimulationManager does not respond to appendSimulatedLocation:."}];
        }
        return NO;
    }

    SEL selFlush = NSSelectorFromString(@"flush");
    if ([mgr respondsToSelector:selFlush]) {
        ((void (*)(id, SEL))objc_msgSend)(mgr, selFlush);
    }

    SEL selStart = NSSelectorFromString(@"startLocationSimulation");
    if ([mgr respondsToSelector:selStart]) {
        ((void (*)(id, SEL))objc_msgSend)(mgr, selStart);
    }

    self.isSimulating = YES;
    return YES;
}

- (BOOL)clearLocationWithError:(NSError * _Nullable * _Nullable)error {
    if (!self.simManager) {
        self.isSimulating = NO;
        return YES;
    }

    id mgr = self.simManager;

    SEL selStop = NSSelectorFromString(@"stopLocationSimulation");
    if ([mgr respondsToSelector:selStop]) {
        ((void (*)(id, SEL))objc_msgSend)(mgr, selStop);
    }

    SEL selClear = NSSelectorFromString(@"clearSimulatedLocations");
    if ([mgr respondsToSelector:selClear]) {
        ((void (*)(id, SEL))objc_msgSend)(mgr, selClear);
    }

    SEL selFlush = NSSelectorFromString(@"flush");
    if ([mgr respondsToSelector:selFlush]) {
        ((void (*)(id, SEL))objc_msgSend)(mgr, selFlush);
    }

    self.isSimulating = NO;
    return YES;
}

@end
