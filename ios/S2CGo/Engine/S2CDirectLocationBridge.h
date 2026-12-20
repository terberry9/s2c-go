#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

NS_ASSUME_NONNULL_BEGIN

/// Direct on-device CoreLocation simulation bridge using Apple's CLSimulationManager.
/// Requires `com.apple.locationd.simulation` entitlement (TrollStore / Jailbroken iOS).
/// Requires ZERO PC/Mac, ZERO pairing file, ZERO VPN, and ZERO USB cable.
@interface S2CDirectLocationBridge : NSObject

@property (nonatomic, readonly) BOOL isAvailable;
@property (nonatomic, readonly) BOOL isSimulating;

+ (instancetype)shared;

- (BOOL)setLatitude:(double)latitude
          longitude:(double)longitude
           altitude:(double)altitude
              speed:(double)speed
             course:(double)course
              error:(NSError * _Nullable * _Nullable)error;

- (BOOL)clearLocationWithError:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
