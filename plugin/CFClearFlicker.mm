#import "CFClearFlicker.h"
#import <CoreImage/CoreImage.h>
#import <CoreMedia/CoreMedia.h>
#import <IOSurface/IOSurface.h>
#import <os/log.h>
#include "../core/Deflicker.hpp"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <exception>
#include <limits>
#include <vector>

namespace {
constexpr uint32_t kStateMagic = 0x43464C31;
constexpr size_t kMemoryBudget = size_t(2) * 1024 * 1024 * 1024;
enum : UInt32 { Strength = 1, Radius, Step, Sensitivity, MaximumGain,
                SceneCut, RollingBands, BandSmoothing };
// Serialized per render, not mutable instance state. CMTime is a value type.
struct State {
    uint32_t magic;
    int radius, step, smoothing, firstOffset, lastOffset;
    float strength, sensitivity, maxGain, sceneCut, rollingBands;
    CMTime frameDuration;
};
BOOL fail(NSError **error, NSString *message) {
    os_log_error(OS_LOG_DEFAULT, "Clear Flicker: %{public}@", message);
    if (error) *error = [NSError errorWithDomain:FxPlugErrorDomain
        code:kFxError_ThirdPartyDeveloperStart + 1 userInfo:@{NSLocalizedDescriptionKey: message}];
    return NO;
}
bool numeric(CMTime t) { return CMTIME_IS_NUMERIC(t) && t.timescale > 0; }
bool stateFromData(NSData *data, State &s) {
    if (data.length != sizeof(s)) return false;
    [data getBytes:&s length:sizeof(s)];
    return s.magic == kStateMagic && s.radius >= 0 && s.radius <= 19 &&
        s.step >= 1 && s.step <= 5 && s.smoothing >= 0 && s.smoothing <= 64 &&
        s.firstOffset <= 0 && s.firstOffset >= -s.radius * s.step &&
        s.lastOffset >= 0 && s.lastOffset <= s.radius * s.step &&
        numeric(s.frameDuration) && CMTimeCompare(s.frameDuration, kCMTimeZero) > 0 &&
        std::isfinite(s.strength) && s.strength >= 0 && s.strength <= 1 &&
        std::isfinite(s.sensitivity) && s.sensitivity >= .01f && s.sensitivity <= 2 &&
        std::isfinite(s.maxGain) && s.maxGain >= 1 && s.maxGain <= 16 &&
        std::isfinite(s.sceneCut) && s.sceneCut >= 0 && s.sceneCut <= .99f &&
        std::isfinite(s.rollingBands) && s.rollingBands >= 0 && s.rollingBands <= 1;
}
bool equalRect(FxRect a, FxRect b) {
    return a.left == b.left && a.bottom == b.bottom &&
           a.right == b.right && a.top == b.top;
}
bool equalTransform(FxImageTile *a, FxImageTile *b) {
    FxMatrix44 *ma = a.pixelTransform, *mb = b.pixelTransform;
    if (!ma || !mb) return false;
    Matrix44Data *da = [ma matrix], *db = [mb matrix];
    for (int y = 0; y < 4; ++y) for (int x = 0; x < 4; ++x) {
        if (!std::isfinite((*da)[y][x]) || !std::isfinite((*db)[y][x]) ||
            std::abs((*da)[y][x] - (*db)[y][x]) > 1e-9) return false;
    }
    return true;
}
FxPoint2D mapPoint(FxPoint2D point, FxImageTile *source, FxImageTile *destination) {
    return [destination.inversePixelTransform transform2DPoint:
        [source.pixelTransform transform2DPoint:point]];
}
struct ColorSpace {
    CGColorSpaceRef value = CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
    ~ColorSpace() { if (value) CGColorSpaceRelease(value); }
};
}

@implementation CFClearFlicker

- (instancetype)initWithAPIManager:(id<PROAPIAccessing>)manager {
    if ((self = [super init])) _apiManager = manager;
    return self;
}

- (BOOL)properties:(NSDictionary **)properties error:(NSError **)error {
    if (!properties) return fail(error, @"Missing properties output.");
    *properties = @{
        kFxPropertyKey_ChangesOutputSize: @NO,
        kFxPropertyKey_NeedsFullBuffer: @YES,
        kFxPropertyKey_MayRemapTime: @YES,
        kFxPropertyKey_VariesWhenParamsAreStatic: @YES,
        kFxPropertyKey_PixelTransformSupport: @(kFxPixelTransform_Scale),
        kFxPropertyKey_DesiredProcessingColorInfo: @(kFxImageColorInfo_RGB_LINEAR)
    };
    return YES;
}

- (BOOL)addParametersWithError:(NSError **)error {
    id<FxParameterCreationAPI_v5> api =
        [self.apiManager apiForProtocol:@protocol(FxParameterCreationAPI_v5)];
    if (!api) return fail(error, @"Host does not provide FxParameterCreationAPI_v5.");
    const FxParameterFlags flags = (FxParameterFlags)0;
    BOOL ok = [api addFloatSliderWithName:@"Strength" parameterID:Strength defaultValue:1
        parameterMin:0 parameterMax:1 sliderMin:0 sliderMax:1 delta:.01 parameterFlags:flags];
    ok &= [api addIntSliderWithName:@"Time Radius" parameterID:Radius defaultValue:4
        parameterMin:0 parameterMax:19 sliderMin:0 sliderMax:19 delta:1 parameterFlags:flags];
    ok &= [api addIntSliderWithName:@"Step" parameterID:Step defaultValue:1
        parameterMin:1 parameterMax:5 sliderMin:1 sliderMax:5 delta:1 parameterFlags:flags];
    ok &= [api addFloatSliderWithName:@"Motion Sensitivity" parameterID:Sensitivity defaultValue:.3
        parameterMin:.01 parameterMax:2 sliderMin:.01 sliderMax:2 delta:.01 parameterFlags:flags];
    ok &= [api addFloatSliderWithName:@"Maximum Gain" parameterID:MaximumGain defaultValue:4
        parameterMin:1 parameterMax:16 sliderMin:1 sliderMax:16 delta:.1 parameterFlags:flags];
    ok &= [api addFloatSliderWithName:@"Scene Cut Threshold" parameterID:SceneCut defaultValue:.45
        parameterMin:0 parameterMax:.99 sliderMin:0 sliderMax:.99 delta:.01 parameterFlags:flags];
    ok &= [api addFloatSliderWithName:@"Rolling Bands" parameterID:RollingBands defaultValue:0
        parameterMin:0 parameterMax:1 sliderMin:0 sliderMax:1 delta:.01 parameterFlags:flags];
    ok &= [api addIntSliderWithName:@"Band Smoothing" parameterID:BandSmoothing defaultValue:2
        parameterMin:0 parameterMax:64 sliderMin:0 sliderMax:64 delta:1 parameterFlags:flags];
    return ok ? YES : fail(error, @"Host could not create Clear Flicker parameters.");
}

- (BOOL)pluginState:(NSData **)pluginState atTime:(CMTime)renderTime
            quality:(FxQuality)quality error:(NSError **)error {
    if (!pluginState || !numeric(renderTime)) return fail(error, @"Invalid render state request.");
    id<FxParameterRetrievalAPI_v6> api =
        [self.apiManager apiForProtocol:@protocol(FxParameterRetrievalAPI_v6)];
    id<FxTimingAPI_v4> timing = [self.apiManager apiForProtocol:@protocol(FxTimingAPI_v4)];
    if (!api || !timing) return fail(error, @"Host lacks parameter retrieval or FxTimingAPI_v4.");
    State s{};
    s.magic = kStateMagic;
    double strength, sensitivity, maxGain, sceneCut, rollingBands;
    BOOL ok = [api getFloatValue:&strength fromParameter:Strength atTime:renderTime];
    ok &= [api getIntValue:&s.radius fromParameter:Radius atTime:renderTime];
    ok &= [api getIntValue:&s.step fromParameter:Step atTime:renderTime];
    ok &= [api getFloatValue:&sensitivity fromParameter:Sensitivity atTime:renderTime];
    ok &= [api getFloatValue:&maxGain fromParameter:MaximumGain atTime:renderTime];
    ok &= [api getFloatValue:&sceneCut fromParameter:SceneCut atTime:renderTime];
    ok &= [api getFloatValue:&rollingBands fromParameter:RollingBands atTime:renderTime];
    ok &= [api getIntValue:&s.smoothing fromParameter:BandSmoothing atTime:renderTime];
    if (!ok) return fail(error, @"Host could not read Clear Flicker parameters.");
    s.strength = strength; s.sensitivity = sensitivity; s.maxGain = maxGain;
    s.sceneCut = sceneCut; s.rollingBands = rollingBands;
    [timing frameDuration:&s.frameDuration];
    if (!numeric(s.frameDuration) || CMTimeCompare(s.frameDuration, kCMTimeZero) <= 0)
        return fail(error, @"Host returned an invalid native frame duration.");
    if (s.radius < 0 || s.radius > 19 || s.step < 1 || s.step > 5)
        return fail(error, @"Invalid temporal window.");
    CMTime start = kCMTimeInvalid, duration = kCMTimeInvalid;
    [timing startTimeOfInputToFilter:&start];
    [timing durationTimeOfInputToFilter:&duration];
    if (!numeric(start) || !numeric(duration) || CMTimeCompare(duration, kCMTimeZero) <= 0)
        return fail(error, @"Host returned invalid clip boundaries.");
    const CMTime end = CMTimeAdd(start, duration);
    if (!numeric(end) || CMTimeCompare(renderTime, start) < 0 || CMTimeCompare(renderTime, end) >= 0)
        return fail(error, @"Render time is outside the input range. Retimed/template time mapping needs host verification.");
    // Request consecutive frames so scene-cut detection cannot skip a cut at Step > 1.
    const int span = s.strength == 0 ? 0 : s.radius * s.step;
    for (int i = 1; i <= span; ++i) {
        CMTime t = CMTimeSubtract(renderTime, CMTimeMultiply(s.frameDuration, i));
        if (CMTimeCompare(t, start) < 0) break;
        s.firstOffset = -i;
    }
    for (int i = 1; i <= span; ++i) {
        CMTime t = CMTimeAdd(renderTime, CMTimeMultiply(s.frameDuration, i));
        if (CMTimeCompare(t, end) >= 0) break;
        s.lastOffset = i;
    }
    NSData *data = [NSData dataWithBytes:&s length:sizeof(s)];
    State check{};
    if (!stateFromData(data, check)) return fail(error, @"Nonfinite or out-of-range parameter value.");
    *pluginState = data;
    return YES;
}

- (BOOL)scheduleInputs:(NSArray<FxImageTileRequest *> **)requests
        withPluginState:(NSData *)pluginState atTime:(CMTime)renderTime error:(NSError **)error {
    State s{};
    if (!requests || !stateFromData(pluginState, s) || !numeric(renderTime))
        return fail(error, @"Invalid scheduling state.");
    NSMutableArray<FxImageTileRequest *> *result = [NSMutableArray array];
    for (int i = s.firstOffset; i <= s.lastOffset; ++i) {
        CMTime t = CMTimeAdd(renderTime, CMTimeMultiply(s.frameDuration, i));
        FxImageTileRequest *request = [[FxImageTileRequest alloc]
            initWithSource:kFxImageTileRequestSourceEffectClip time:t
            includeFilters:YES parameterID:0];
        if (!request) return fail(error, @"Host could not create a temporal image request.");
        [result addObject:request];
    }
    *requests = result;
    return YES;
}

- (BOOL)destinationImageRect:(FxRect *)rect sourceImages:(NSArray<FxImageTile *> *)images
             destinationImage:(FxImageTile *)destination pluginState:(NSData *)pluginState
                       atTime:(CMTime)time error:(NSError **)error {
    State s{};
    if (!rect || !stateFromData(pluginState, s) || images.count != NSUInteger(s.lastOffset - s.firstOffset + 1))
        return fail(error, @"Missing temporal source image metadata.");
    FxImageTile *source = images[NSUInteger(-s.firstOffset)];
    if (!source.pixelTransform || !destination.inversePixelTransform)
        return fail(error, @"Missing host pixel transforms.");
    FxRect input = source.imagePixelBounds;
    FxPoint2D a = mapPoint({double(input.left),double(input.bottom)}, source, destination);
    FxPoint2D b = mapPoint({double(input.right),double(input.top)}, source, destination);
    *rect = {SInt32(std::floor(std::min(a.x,b.x))),SInt32(std::floor(std::min(a.y,b.y))),
             SInt32(std::ceil(std::max(a.x,b.x))),SInt32(std::ceil(std::max(a.y,b.y)))};
    return YES;
}

- (BOOL)sourceTileRect:(FxRect *)rect sourceImageIndex:(NSUInteger)index
           sourceImages:(NSArray<FxImageTile *> *)images destinationTileRect:(FxRect)destinationRect
        destinationImage:(FxImageTile *)destination pluginState:(NSData *)pluginState
                  atTime:(CMTime)time error:(NSError **)error {
    if (!rect || index >= images.count) return fail(error, @"Invalid source image index.");
    *rect = images[index].imagePixelBounds;
    return YES;
}

- (BOOL)renderDestinationImage:(FxImageTile *)destination
                  sourceImages:(NSArray<FxImageTile *> *)images pluginState:(NSData *)pluginState
                        atTime:(CMTime)renderTime error:(NSError **)error {
    // Use the host's autorelease pool: NSError returned through an autoreleasing
    // out parameter must survive until FxPlug serializes its XPC reply.
      @try {
        State s{};
        if (!stateFromData(pluginState, s) || images.count != NSUInteger(s.lastOffset - s.firstOffset + 1))
            return fail(error, @"Temporal source count does not match the scheduled window.");
        const NSUInteger center = NSUInteger(-s.firstOffset);
        FxImageTile *reference = images[center];
        if (!destination.ioSurface || !reference.ioSurface)
            return fail(error, @"Host supplied no IOSurface for rendering.");
        const FxRect bounds = reference.imagePixelBounds;
        if (!equalRect(reference.tilePixelBounds, bounds))
            return fail(error, @"Clear Flicker requires the full source frame for exposure estimation.");
        IOSurfaceRef outputSurface = (__bridge IOSurfaceRef)destination.ioSurface;
        const int64_t logicalWidth = int64_t(bounds.right) - bounds.left;
        const int64_t logicalHeight = int64_t(bounds.top) - bounds.bottom;
        if (logicalWidth <= 0 || logicalHeight <= 0 || logicalWidth > 32768 || logicalHeight > 32768)
            return fail(error, @"Unsupported full-frame IOSurface dimensions.");
        const size_t width = size_t(logicalWidth), height = size_t(logicalHeight);
        const size_t frameBytes = width * height * 4 * sizeof(float);
        if (frameBytes > kMemoryBudget / (images.count + 1))
            return fail(error, @"Temporal window exceeds the 2 GiB CPU buffer limit. Reduce Time Radius or Step.");
        try {
            ColorSpace linear;
            if (!linear.value) return fail(error, @"Could not create linear RGB color space.");
            // A per-render software CIContext avoids GPU ownership assumptions and shared mutable state.
            CIContext *context = [CIContext contextWithOptions:@{
                kCIContextUseSoftwareRenderer: @YES,
                kCIContextWorkingColorSpace: (__bridge id)linear.value,
                kCIContextWorkingFormat: @(kCIFormatRGBAf),
                kCIContextCacheIntermediates: @NO
            }];
            if (!context) return fail(error, @"Could not create Core Image context.");
            CGRect area = CGRectMake(0, 0, width, height);
            std::vector<std::vector<float>> storage(images.count);
            std::vector<flicker::FrameView> views;
            views.reserve(images.count);
            for (NSUInteger i = 0; i < images.count; ++i) {
                FxImageTile *tile = images[i];
                if (tile.requestError || !tile.ioSurface ||
                    !equalRect(tile.imagePixelBounds, bounds) || !equalRect(tile.tilePixelBounds, bounds) ||
                    tile.imageOrigin != reference.imageOrigin || !equalTransform(tile, reference))
                    return fail(error, @"A temporal source is missing or has incompatible bounds, scale, or orientation.");
                IOSurfaceRef surface = (__bridge IOSurfaceRef)tile.ioSurface;
                if (IOSurfaceGetWidth(surface) < width || IOSurfaceGetHeight(surface) < height)
                    return fail(error, @"A temporal source has incompatible surface dimensions.");
                if (!tile.colorSpace) return fail(error, @"A temporal source has no color-space metadata.");
                CIImage *image = [CIImage imageWithIOSurface:surface
                    options:@{kCIImageColorSpace: (__bridge id)tile.colorSpace}];
                if (!image) return fail(error, @"Core Image cannot read a source IOSurface.");
                storage[i].resize(width * height * 4);
                [context render:image toBitmap:storage[i].data() rowBytes:width * 4 * sizeof(float)
                    bounds:area format:kCIFormatRGBAf colorSpace:linear.value];
                views.push_back({storage[i].data(), width, height, width * 4});
            }
            if (destination.imageOrigin != reference.imageOrigin ||
                !destination.inversePixelTransform || !destination.colorSpace)
                return fail(error, @"Destination has unsupported orientation or missing color/transform metadata.");
            std::vector<float> output(width * height * 4);
            flicker::Settings settings;
            settings.radius = s.radius; settings.step = s.step; settings.strength = s.strength;
            settings.sensitivity = s.sensitivity; settings.maxGain = s.maxGain;
            settings.sceneCutThreshold = s.sceneCut; settings.rollingBandStrength = s.rollingBands;
            settings.rowSmoothingRadius = s.smoothing;
            flicker::process(views, center, {output.data(), width, height, width * 4}, settings);
            // No-copy NSData remains valid until this synchronous render completes.
            NSData *bytes = [NSData dataWithBytesNoCopy:output.data() length:frameBytes freeWhenDone:NO];
            CIImage *result = [CIImage imageWithBitmapData:bytes bytesPerRow:width * 4 * sizeof(float)
                size:CGSizeMake(width, height) format:kCIFormatRGBAf colorSpace:linear.value];
            if (!result) return fail(error, @"Could not create the corrected output image.");
            // Host previews and exports can request a scaled or partial output
            // tile. Analyze the full source, then map the corrected image into
            // the destination tile's pixel coordinates.
            FxPoint2D origin = mapPoint({double(bounds.left),double(bounds.bottom)}, reference, destination);
            FxPoint2D unitX = mapPoint({double(bounds.left)+1,double(bounds.bottom)}, reference, destination);
            FxPoint2D unitY = mapPoint({double(bounds.left),double(bounds.bottom)+1}, reference, destination);
            FxRect tileRect = destination.tilePixelBounds;
            CGAffineTransform transform = CGAffineTransformMake(unitX.x-origin.x,unitX.y-origin.y,
                unitY.x-origin.x,unitY.y-origin.y,origin.x-tileRect.left,origin.y-tileRect.bottom);
            result = [result imageByApplyingTransform:transform];
            CGRect destinationArea = CGRectMake(0,0,IOSurfaceGetWidth(outputSurface),IOSurfaceGetHeight(outputSurface));
            [context render:result toIOSurface:outputSurface bounds:destinationArea colorSpace:destination.colorSpace];
            return YES;
        } catch (const std::exception &exception) {
            return fail(error, [NSString stringWithFormat:@"Clear Flicker render failed: %s", exception.what()]);
        }
      } @catch (NSException *exception) {
          return fail(error, [NSString stringWithFormat:@"Core Image render raised %@: %@",
              exception.name, exception.reason ?: @"No additional details"]);
      }
}
@end
