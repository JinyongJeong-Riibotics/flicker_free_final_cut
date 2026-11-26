#pragma once

#include <cstddef>
#include <vector>

// Original, independent exposure stabilization algorithm. No vendor code.
namespace flicker {

struct FrameView {
    const float* pixels = nullptr;
    std::size_t width = 0, height = 0, rowStrideFloats = 0;
};

struct MutableFrameView {
    float* pixels = nullptr;
    std::size_t width = 0, height = 0, rowStrideFloats = 0;
};

struct Settings {
    int radius = 4;
    int step = 1;
    float strength = 1.0f;
    // Maximum log-luminance residual accepted after exposure normalization.
    // Smaller values reject more moving pixels. Natural logarithm units.
    float sensitivity = 0.3f;
    float maxGain = 4.0f;
    // Maximum fraction of spatially inconsistent samples before a scene cut.
    float sceneCutThreshold = 0.45f;
    float rollingBandStrength = 0.0f;
    int rowSmoothingRadius = 2;
};

struct Result {
    float globalGain = 1.0f;
    std::size_t acceptedNeighbors = 0;
    std::vector<float> rowGains;
};

// Consecutive, chronological, full-frame linear premultiplied RGBA inputs.
// Fully opaque straight RGBA is equivalent. Strides
// are in float elements, not bytes. Only RGB is scaled; alpha is copied exactly.
// Selects up to radius frames on each side at step-frame intervals. Missing
// boundaries are handled with the available frames, without padding/duplication.
// Scene changes stop traversal in each direction, including between step frames.
// Inputs may alias output only when output is exactly the center input buffer.
// No image blending, spatial warping, clipping or watermarking is performed.
// Throws std::invalid_argument for invalid layouts/settings, before writing.
Result process(const std::vector<FrameView>& frames, std::size_t center,
               MutableFrameView output, const Settings& settings = {});

} // namespace flicker
