#include "Deflicker.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <stdexcept>

namespace flicker {
namespace {
constexpr float kBlack = 1e-6f;

float median(std::vector<float>& values) {
    if (values.empty()) return 0;
    const auto mid = values.begin() + values.size() / 2;
    std::nth_element(values.begin(), mid, values.end());
    const float upper = *mid;
    if (values.size() % 2) return upper;
    return 0.5f * (upper + *std::max_element(values.begin(), mid));
}

float luminance(const float* p) {
    return 0.2126f * p[0] + 0.7152f * p[1] + 0.0722f * p[2];
}

bool usable(const float* p, float luma) {
    return std::isfinite(p[0]) && std::isfinite(p[1]) &&
           std::isfinite(p[2]) && std::isfinite(p[3]) &&
           p[3] > kBlack && std::isfinite(luma) && luma > kBlack;
}

struct Sample { float ratio; bool chromaMatches; };
struct Pair {
    bool comparable = false;
    bool sceneCut = false;
    float logGain = 0;
    std::vector<float> rows;
};

// Exposure-invariant comparisons at corresponding coordinates reject moving
// objects. This is motion rejection, not optical-flow motion compensation.
Pair compare(FrameView reference, FrameView other, const Settings& s) {
    Pair result;
    result.rows.assign(reference.height, 0);
    const std::size_t xStep = std::max<std::size_t>(1, reference.width / 128);
    std::vector<std::vector<Sample>> samples(reference.height);
    std::vector<float> all;
    std::size_t potentiallyVisible = 0;
    for (std::size_t y = 0; y < reference.height; ++y) {
        auto& row = samples[y];
        std::vector<float> ratios;
        for (std::size_t x = 0; x < reference.width; x += xStep) {
            const float* a = reference.pixels + y * reference.rowStrideFloats + 4 * x;
            const float* b = other.pixels + y * other.rowStrideFloats + 4 * x;
            float la = luminance(a), lb = luminance(b);
            if (usable(a, la) || usable(b, lb)) ++potentiallyVisible;
            if (!usable(a, la) || !usable(b, lb)) continue;
            // Normalize both RGB and luminance by alpha to support premultiplied
            // pixels without treating opacity animation as exposure flicker.
            const float ratio = (std::log(lb) - std::log(b[3])) -
                                (std::log(la) - std::log(a[3]));
            float colorDifference = 0;
            for (int c = 0; c < 3; ++c)
                colorDifference += std::abs(a[c] / la - b[c] / lb);
            const bool match = colorDifference < 0.45f;
            row.push_back({ratio, match});
            if (match) ratios.push_back(ratio);
        }
        result.rows[y] = ratios.empty() ? std::numeric_limits<float>::quiet_NaN() : median(ratios);
        all.insert(all.end(), ratios.begin(), ratios.end());
    }
    if (all.empty()) {
        result.sceneCut = potentiallyVisible != 0;
        return result;
    }
    result.logGain = median(all);
    std::vector<float> accepted;
    std::size_t inliers = 0;
    for (std::size_t y = 0; y < reference.height; ++y) {
        std::vector<float> local;
        const float baseline = std::isfinite(result.rows[y]) ? result.rows[y] : result.logGain;
        for (const auto& sample : samples[y]) {
            if (sample.chromaMatches && std::abs(sample.ratio - baseline) <= s.sensitivity) {
                ++inliers;
                local.push_back(sample.ratio);
                accepted.push_back(sample.ratio);
            }
        }
        result.rows[y] = local.empty() ? result.logGain : median(local);
    }
    const double fraction = potentiallyVisible ? double(inliers) / potentiallyVisible : 0;
    result.sceneCut = fraction < 1.0 - s.sceneCutThreshold;
    result.comparable = !result.sceneCut && !accepted.empty();
    if (result.comparable) result.logGain = median(accepted);
    return result;
}

void validate(const std::vector<FrameView>& frames, std::size_t center,
              MutableFrameView output, const Settings& s) {
    if (frames.empty() || center >= frames.size())
        throw std::invalid_argument("Missing center frame");
    const auto& input = frames[center];
    if (!input.width || !input.height || input.width > std::numeric_limits<std::size_t>::max() / 4)
        throw std::invalid_argument("Invalid image dimensions");
    const auto row = input.width * 4;
    const auto validLayout = [&](const float* pixels, std::size_t width, std::size_t height, std::size_t stride) {
        return pixels && width == input.width && height == input.height &&
               stride >= row && stride <= std::numeric_limits<std::size_t>::max() / sizeof(float) / height;
    };
    if (!validLayout(output.pixels, output.width, output.height, output.rowStrideFloats))
        throw std::invalid_argument("Invalid output layout");
    for (const auto& f : frames)
        if (!validLayout(f.pixels, f.width, f.height, f.rowStrideFloats))
            throw std::invalid_argument("Inconsistent input frame layout");
    if (s.radius < 0 || s.radius > 100 || s.step < 1 || s.step > 100 ||
        !std::isfinite(s.strength) || s.strength < 0 || s.strength > 1 ||
        !std::isfinite(s.sensitivity) || s.sensitivity <= 0 ||
        !std::isfinite(s.maxGain) || s.maxGain < 1 || s.maxGain > 100 ||
        !std::isfinite(s.sceneCutThreshold) || s.sceneCutThreshold < 0 || s.sceneCutThreshold >= 1 ||
        !std::isfinite(s.rollingBandStrength) || s.rollingBandStrength < 0 || s.rollingBandStrength > 1 ||
        s.rowSmoothingRadius < 0 || s.rowSmoothingRadius > 1024)
        throw std::invalid_argument("Invalid deflicker settings");
}
} // namespace

Result process(const std::vector<FrameView>& frames, std::size_t center,
               MutableFrameView output, const Settings& s) {
    validate(frames, center, output, s);
    const auto input = frames[center];
    Result result;
    result.rowGains.assign(input.height, 1);
    std::vector<double> rowSum(input.height, 0);
    double globalSum = 0;
    if (s.strength > 0 && s.radius > 0) {
        for (const int direction : {-1, 1}) {
            std::size_t previous = center;
            for (int distance = 1; distance <= s.radius * s.step; ++distance) {
                if ((direction < 0 && std::size_t(distance) > center) ||
                    (direction > 0 && std::size_t(distance) >= frames.size() - center)) break;
                const auto index = direction < 0 ? center - distance : center + distance;
                // Check intervening frames too: a large step cannot jump a cut.
                const auto adjacent = compare(frames[previous], frames[index], s);
                if (adjacent.sceneCut) break;
                previous = index;
                if (distance % s.step != 0) continue;
                const auto pair = (distance == 1) ? adjacent : compare(input, frames[index], s);
                if (pair.sceneCut) break;
                if (!pair.comparable) continue;
                ++result.acceptedNeighbors;
                globalSum += pair.logGain;
                for (std::size_t y = 0; y < input.height; ++y) rowSum[y] += pair.rows[y];
            }
        }
    }
    // The center contributes log(1)=0 with unit weight. A uniform time window
    // estimates the geometric-mean exposure without blending image contents.
    const double count = double(result.acceptedNeighbors + 1);
    const double global = globalSum / count;
    const double limit = std::log(s.maxGain);
    result.globalGain = float(std::exp(std::clamp(global * s.strength, -limit, limit)));
    for (std::size_t y = 0; y < input.height; ++y) {
        const auto radius = std::size_t(s.rowSmoothingRadius);
        const auto start = y > radius ? y - radius : 0;
        const auto end = std::min(input.height - 1, y + std::min(radius, input.height - 1 - y));
        double local = 0;
        for (auto yy = start; yy <= end; ++yy) local += rowSum[yy] / count;
        local /= double(end - start + 1);
        const double correction = s.strength * (global + s.rollingBandStrength * (local - global));
        result.rowGains[y] = float(std::exp(std::clamp(correction, -limit, limit)));
        const float gain = result.rowGains[y];
        const float* src = input.pixels + y * input.rowStrideFloats;
        float* dst = output.pixels + y * output.rowStrideFloats;
        if (gain == 1) {
            if (src != dst) std::memcpy(dst, src, input.width * 4 * sizeof(float));
            continue;
        }
        for (std::size_t x = 0; x < input.width; ++x) {
            for (int c = 0; c < 3; ++c) {
                const float v = src[4*x+c];
                const double scaled = double(v) * gain;
                // Keep finite HDR values finite without restricting to SDR [0,1].
                dst[4*x+c] = std::isfinite(v)
                    ? float(std::clamp(scaled, -double(std::numeric_limits<float>::max()), double(std::numeric_limits<float>::max())))
                    : v;
            }
            dst[4*x+3] = src[4*x+3];
        }
    }
    return result;
}
} // namespace flicker
