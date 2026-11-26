#import <Foundation/Foundation.h>
#import <FxPlug/FxPlugSDK.h>

// Requires Apple's official FxPlug 4 SDK. No replacement SDK declarations.
@interface CFClearFlicker : NSObject <FxTileableEffect>
@property(nonatomic, weak) id<PROAPIAccessing> apiManager;
@end
