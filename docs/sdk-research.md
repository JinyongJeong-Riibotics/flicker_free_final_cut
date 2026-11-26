# FxPlug SDK and adapter status

Updated 2026-11-26. The adapter now compiles against authentic Apple FxPlug SDK 4.3.6 and has rendered previews and two 60-frame H.264 exports in Final Cut Pro. See [validation.md](validation.md) for scope, defects corrected and remaining checks. It is not a verified equivalent of Flicker Free.

## SDK and build environment

The user supplied `~/Downloads/FxPlug_SDK_4.3.6.dmg`. It was mounted read-only and expanded into `vendor-downloads/fxplug-4.3.6`. Build scripts use SDK stubs/headers from `SDKs/FxPlug.sdk/Library/Frameworks` and embed the Apple-provided runtimes from `Frameworks`. The selected Command Line Tools successfully compiled universal arm64/x86_64 binaries. No commercial plugin frameworks or artwork were copied. Motion is not installed; the independently authored template was validated in FCP, not edited in Motion.

## Bundle structure

Apple's [manual build guide](https://developer.apple.com/documentation/professional-video-applications/building-an-fxplug-plug-in-manually) describes a macOS wrapper app containing a `.pluginkit` XPC extension. The extension starts using `[FxPrincipal startServicePrincipal]` and embeds FxPlug and PluginManager frameworks. Link Foundation/AppKit, CoreImage, CoreGraphics, CoreMedia, and IOSurface for this implementation. The [property-list guide](https://developer.apple.com/documentation/professional-video-applications/editing-property-lists-for-fxplug-plug-ins) documents static registration and requires a unique effect UUID; the advertised type remains `FxFilter` even though implementation conforms to `FxTileableEffect`.

## Verified public API surface used

The public [scheduling API](https://developer.apple.com/documentation/professional_video_applications/fxtileableeffect/scheduleinputs(_:withpluginstate:at:)) uses `scheduleInputs:withPluginState:atTime:error:`. Each `FxImageTileRequest` is constructed with `initWithSource:time:includeFilters:parameterID:`. Requests for the clip use `kFxImageTileRequestSourceEffectClip` and parameter ID zero. `includeFilters:YES` requests prior effects too. The adapter schedules consecutive frames, including intervening Step frames needed by cut detection.

The [timing API](https://developer.apple.com/documentation/professional_video_applications/fxtimingapi_v4) provides `frameDuration:`, `startTimeOfInputToFilter:`, and `durationTimeOfInputToFilter:`. [Timing documentation](https://developer.apple.com/documentation/professional-video-applications/understanding-time-in-fxplug) distinguishes input and timeline coordinates, and native clip frame duration from retimed timeline duration. The adapter uses rational `CMTime` and has no hard-coded frame rate. Its current boundary checks assume the host render time is in the input coordinate system used by these methods. **Trimmed/retimed/template time mapping still needs host verification; the adapter returns an error for an out-of-range time instead of silently sampling unrelated media.**

[FxImageTile](https://developer.apple.com/documentation/professional_video_applications/fximagetile) publicly exposes `IOSurface *ioSurface`, `CGColorSpaceRef colorSpace`, `FxRect imagePixelBounds`, `FxRect tilePixelBounds`, `FxImageOrigin imageOrigin`, `FxMatrix44 *pixelTransform`, `FxMatrix44 *inversePixelTransform`, `CMTime mediaTime`, and `NSError *requestError`. `metalTextureForDevice:` is also available. This implementation uses the documented IOSurface route and the installed macOS Core Image headers to perform float RGBA conversion. It requests linear rendering, a full buffer, and minimum scale-only pixel transform support.

Parameter creation uses `FxParameterCreationAPI_v5`; reads use `FxParameterRetrievalAPI_v6`. Both are checked for availability. State is immutable per render; no host APIs are called from the render method. Host render errors, absent images, unsupported bounds/scales, parameter errors, C++ exceptions, and Objective-C rendering exceptions are surfaced as NSError.

## Parameters

| ID | Name | Default | Range |
|---|---|---:|---:|
| 1 | Strength | 1 | 0–1 |
| 2 | Time Radius | 4 | 0–19 |
| 3 | Step | 1 | 1–5 |
| 4 | Motion Sensitivity | 0.3 | 0.01–2 |
| 5 | Maximum Gain | 4 | 1–16 |
| 6 | Scene Cut Threshold | 0.45 | 0–0.99 |
| 7 | Rolling Bands | 0 | 0–1 |
| 8 | Band Smoothing | 2 | 0–64 |

These are original controls and do not claim numeric equivalence with the commercial effect. The source list and one output float buffer are limited to 2 GiB per render; Core Image and the host use additional memory. Large frames/windows can fail with a request to lower Radius or Step. Multiple concurrent host calls can multiply memory use. The software Core Image path prioritizes an explicit portable reference implementation; it is not a real-time or GPU-optimized implementation.

## Remaining host acceptance work

1. Completed: authentic SDK compilation and local FCP preview/export. Extend runtime testing to Intel and other host versions.
2. Validate the Final Cut effect in Motion following Apple's [template workflow](https://developer.apple.com/documentation/professional-video-applications/preparing-plug-ins-for-use-in-final-cut-pro), publishing the eight parameters above. A `.pluginkit` alone is insufficient for Final Cut's effect browser.
3. Verify temporal ordering and boundaries on start/end frames, trimmed clips, speed ramps, reverse playback, and repeated frames.
4. Check IOSurface orientation, alpha/premultiplication, linear SDR, wide gamut, HDR float ranges, proxy resolutions, and host-scaled images. The core preserves center alpha, but color conversions/host output formats may round channel values.
5. Extend the completed 960×270/30fps export check to 1080p/4K and concurrent use. Measure CPU time and memory under realistic workloads.
