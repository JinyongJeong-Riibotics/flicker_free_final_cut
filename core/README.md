# Independent exposure stabilizer

`Deflicker.hpp` exposes a dependency-free C++17 engine for linear, premultiplied
float RGBA. Call `flicker::process` with chronological, consecutive full frames,
the current frame index, an output buffer and settings. The function is
reentrant and has no global cache. Input and output row strides are float counts.
An exact alias of the center input and output is supported; other overlaps are
not supported. The host must provide correctly sized buffers and linearize its
working color space before calling this engine. Keep the same RGB primaries for
every input; luminance estimation uses Rec.709 coefficients.

The algorithm estimates exposure ratios from corresponding pixels using robust
log-luminance medians. Chromatic differences and exposure-normalized residuals
reject some moving content. It averages the accepted exposure estimates over
time, then multiplies the current image's RGB by a global or row-dependent gain.
It does not average image content, which prevents temporal blend trails.

`radius` is the number of selected neighbor frames on each side. `step` is their
spacing in the supplied consecutive frame sequence. With radius 4 and step 2,
the host supplies up to 17 frames and the engine selects offsets -8,-6,-4,-2,
0,2,4,6,8. Intervening frames are checked for scene discontinuities too. Short
windows at clip boundaries use only available frames.

Settings:

- `strength`: 0–1, with 0 giving exact identity.
- `sensitivity`: allowed residual in natural-log luminance units; 0.3 default.
  Lower values reject more moving pixels. This is an original parameter scale,
  not a reproduction of another product's sensitivity scale.
- `maxGain`: reciprocal lower and upper gain limit, default 1/4–4.
- `sceneCutThreshold`: maximum inconsistent-sample fraction, default 0.45.
- `rollingBandStrength`: 0 for global exposure, 1 for full row gain correction.
- `rowSmoothingRadius`: vertical box smoothing radius for row gains, default 2.

Alpha and pixel geometry are preserved. HDR values are not clipped to [0,1].
Finite RGB values are saturated only at the float representable range. Input
NaN/Inf values are ignored for estimation and preserved in their original output
locations. Black and transparent frames produce identity when no estimate exists.
Invalid layouts and settings throw `std::invalid_argument` before any output
write; allocation failures may throw `std::bad_alloc`.

This is not optical-flow motion compensation. Large camera moves, objects that
cover most of the frame, local flicker, colored lighting changes, very narrow
bands and severe clipping can defeat the estimator. A cut between two uniformly
lit, otherwise identical frames cannot be distinguished from exposure flicker.
Intentional exposure ramps may be smoothed. No equivalence to Digital Anarchy
Flicker Free is claimed, and no vendor algorithm, assets, license system or
watermark code is included.

Build and run the synthetic tests from the project root:

```sh
clang++ -std=c++17 -Wall -Wextra -Wpedantic -Werror -O2 \
  core/Deflicker.cpp tests/DeflickerTests.cpp -o /tmp/flicker_core_tests
/tmp/flicker_core_tests
```
