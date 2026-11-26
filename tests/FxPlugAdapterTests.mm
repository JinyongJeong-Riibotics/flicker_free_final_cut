#import "../plugin/CFClearFlicker.h"
#import <CoreImage/CoreImage.h>
#import <CoreVideo/CoreVideo.h>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <vector>

// Host doubles supply metadata and real IOSurfaces. Rendering uses the actual
// compiled adapter, Apple FxPlug framework and Core Image, not a renderer mock.
@interface TestHost : NSObject
@property double strength;
@end
@implementation TestHost
- (id)apiForProtocol:(Protocol *)protocol { return self; }
- (BOOL)getFloatValue:(double *)value fromParameter:(UInt32)p atTime:(CMTime)t {
    switch(p) { case 1:*value=self.strength;break;case 4:*value=.3;break;
        case 5:*value=4;break;case 6:*value=.45;break;case 7:*value=0;break;default:return NO; }
    return YES;
}
- (BOOL)getIntValue:(int *)value fromParameter:(UInt32)p atTime:(CMTime)t {
    switch(p) {case 2:*value=1;break;case 3:*value=1;break;case 8:*value=2;break;default:return NO;}
    return YES;
}
- (void)frameDuration:(CMTime *)t { *t=CMTimeMake(1,30); }
- (void)startTimeOfInputToFilter:(CMTime *)t { *t=kCMTimeZero; }
- (void)durationTimeOfInputToFilter:(CMTime *)t { *t=CMTimeMake(3,30); }
@end

@interface TestTile : FxImageTile
@property(nonatomic,strong) IOSurface *surface;
@property(nonatomic) size_t width;
@property(nonatomic) size_t height;
@property(nonatomic) CGColorSpaceRef space;
@property(nonatomic,strong) FxMatrix44 *transform;
@end
@implementation TestTile
- (IOSurface *)ioSurface { return self.surface; }
- (FxRect)imagePixelBounds { return {0,0,(int)self.width,(int)self.height}; }
- (FxRect)tilePixelBounds { return self.imagePixelBounds; }
- (FxMatrix44 *)pixelTransform { return self.transform; }
- (FxMatrix44 *)inversePixelTransform { return [[FxMatrix44 alloc] initWithInverseOfFxMatrix:self.transform]; }
- (FxImageOrigin)imageOrigin { return kFxImageOrigin_BOTTOM_LEFT; }
- (CGColorSpaceRef)colorSpace { return self.space; }
- (NSError *)requestError { return nil; }
@end

static void require(bool ok, const char *message) { if(!ok) throw std::runtime_error(message); }
static TestTile *tile(CGColorSpaceRef space, float gain, size_t w=32, size_t h=24) {
    IOSurfaceRef surface=IOSurfaceCreate((__bridge CFDictionaryRef)@{
        (id)kIOSurfaceWidth:@(w),(id)kIOSurfaceHeight:@(h),
        (id)kIOSurfaceBytesPerElement:@16,(id)kIOSurfaceBytesPerRow:@(w*16),
        (id)kIOSurfaceAllocSize:@(w*h*16),(id)kIOSurfacePixelFormat:@(kCVPixelFormatType_128RGBAFloat)});
    require(surface!=nullptr,"IOSurface allocation failed");
    IOSurfaceLock(surface,0,nullptr);
    auto *data=(float *)IOSurfaceGetBaseAddress(surface);
    const size_t stride=IOSurfaceGetBytesPerRow(surface)/sizeof(float);
    for(size_t y=0;y<h;++y) for(size_t x=0;x<w;++x) {
        const float alpha=.5f;
        const float v=(.1f+.4f*((x*7+y*11)%19)/19.f)*gain*alpha;
        data[y*stride+x*4]=v; data[y*stride+x*4+1]=v*.8f;
        data[y*stride+x*4+2]=v*.4f; data[y*stride+x*4+3]=alpha;
    }
    IOSurfaceUnlock(surface,0,nullptr);
    TestTile *result=[[TestTile alloc] init];
    result.surface=CFBridgingRelease(surface); result.width=w; result.height=h; result.space=space;
    result.transform=[[FxMatrix44 alloc] init];
    return result;
}

int main() { @autoreleasepool { @try { try {
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
    TestHost *host=[TestHost new]; host.strength=1;
    CFClearFlicker *plugin=[[CFClearFlicker alloc] initWithAPIManager:(id)host];
    NSError *error=nil;
    NSData *state=nil;
    require([plugin pluginState:&state atTime:CMTimeMake(1,30) quality:kFxQuality_HIGH error:&error],
        error.localizedDescription.UTF8String ?: "pluginState failed");
    NSArray *requests=nil;
    require([plugin scheduleInputs:&requests withPluginState:state atTime:CMTimeMake(1,30) error:&error],"scheduling failed");
    require(requests.count==3,"wrong temporal count");
    NSArray *inputs=@[tile(space,1),tile(space,2),tile(space,1)];
    TestTile *output=tile(space,0);
    const BOOL success=[plugin renderDestinationImage:output sourceImages:inputs pluginState:state atTime:CMTimeMake(1,30) error:&error];
    if(!success) throw std::runtime_error(error.localizedDescription.UTF8String ?: "render failed");
    IOSurfaceRef surface=(__bridge IOSurfaceRef)output.surface;
    IOSurfaceLock(surface,kIOSurfaceLockReadOnly,nullptr);
    const float *pixels=(const float *)IOSurfaceGetBaseAddress(surface);
    const size_t stride=IOSurfaceGetBytesPerRow(surface)/sizeof(float);
    float maxError=0;
    for(size_t y=0;y<24;++y) for(size_t x=0;x<32;++x) {
        float expected=(.1f+.4f*((x*7+y*11)%19)/19.f)*std::cbrt(2.f)*.5f;
        maxError=std::max(maxError,std::abs(pixels[y*stride+x*4]-expected));
        require(std::abs(pixels[y*stride+x*4+3]-.5f)<.0001f,"alpha changed");
    }
    IOSurfaceUnlock(surface,kIOSurfaceLockReadOnly,nullptr);
    require(maxError<.0005f,"rendered pixels do not match exposure correction");
    std::cout<<"PASS real IOSurface/Core Image temporal render; maximum RGB error "<<maxError<<"\n";
    TestTile *scaled=tile(space,0,16,12);
    Matrix44Data scale={{2,0,0,0},{0,2,0,0},{0,0,1,0},{0,0,0,1}};
    scaled.transform=[[FxMatrix44 alloc] initWithMatrix44Data:scale];
    FxRect scaledBounds{};
    require([plugin destinationImageRect:&scaledBounds sourceImages:inputs destinationImage:scaled
        pluginState:state atTime:CMTimeMake(1,30) error:&error],"scaled bounds failed");
    require(scaledBounds.right==16 && scaledBounds.top==12,"scaled bounds not transformed");
    require([plugin renderDestinationImage:scaled sourceImages:inputs pluginState:state
        atTime:CMTimeMake(1,30) error:&error],"scaled output render failed");
    IOSurfaceRef scaledSurface=(__bridge IOSurfaceRef)scaled.surface;
    IOSurfaceLock(scaledSurface,kIOSurfaceLockReadOnly,nullptr);
    const float *small=(const float *)IOSurfaceGetBaseAddress(scaledSurface);
    const size_t smallStride=IOSurfaceGetBytesPerRow(scaledSurface)/sizeof(float);
    for(size_t y=1;y<11;++y) for(size_t x=1;x<15;++x) {
        require(small[y*smallStride+x*4]>.04f,"scaled output is blank");
        require(std::abs(small[y*smallStride+x*4+3]-.5f)<.001f,"scaled alpha changed");
    }
    IOSurfaceUnlock(scaledSurface,kIOSurfaceLockReadOnly,nullptr);
    std::cout<<"PASS scaled host output bounds and rendering\n";
    error=nil;
    require(![plugin renderDestinationImage:output sourceImages:@[] pluginState:state atTime:kCMTimeZero error:&error],
        "invalid input count accepted");
    require(error && [error.localizedDescription containsString:@"count"],"returned NSError did not survive render method");
    std::cout<<"PASS error lifetime after render failure\n";
    host.strength=0;
    require([plugin pluginState:&state atTime:kCMTimeZero quality:kFxQuality_HIGH error:&error],"zero-strength state failed");
    require([plugin scheduleInputs:&requests withPluginState:state atTime:kCMTimeZero error:&error],"zero scheduling failed");
    require(requests.count==1,"zero strength must request center only");
    CGColorSpaceRelease(space);
    std::cout<<"PASS zero strength and clip-boundary scheduling\n";
    return 0;
} catch(const std::exception& error) { std::cerr<<"FAIL "<<error.what()<<"\n";return 1; }
} @catch(NSException *error) { std::cerr<<"FAIL "<<error.description.UTF8String<<"\n";return 1; }
} }
