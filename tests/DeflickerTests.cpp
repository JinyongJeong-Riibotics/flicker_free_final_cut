#include "../core/Deflicker.hpp"

#include <cmath>
#include <cstring>
#include <functional>
#include <iostream>
#include <limits>
#include <stdexcept>
#include <vector>

namespace {
void require(bool condition, const char* message) {
    if (!condition) throw std::runtime_error(message);
}
void near(float actual, float expected, float tolerance, const char* message) {
    require(std::abs(actual - expected) < tolerance, message);
}
struct Image {
    std::size_t width = 32, height = 24, stride = width * 4 + 8;
    std::vector<float> data = std::vector<float>(stride * height, -1234);
    explicit Image(float exposure = 1) {
        for (std::size_t y = 0; y < height; ++y) for (std::size_t x = 0; x < width; ++x) {
            float* p = pixel(x,y);
            const float value = (0.1f + 0.5f * ((x*7+y*11) % 19) / 19) * exposure;
            p[0] = value; p[1] = value * .8f; p[2] = value * .4f; p[3] = 1;
        }
    }
    float* pixel(std::size_t x, std::size_t y) { return data.data()+stride*y+4*x; }
    flicker::FrameView view() const { return {data.data(),width,height,stride}; }
    flicker::MutableFrameView output() { return {data.data(),width,height,stride}; }
    void scale(float factor) {
        for (std::size_t y=0;y<height;++y) for (std::size_t x=0;x<width;++x)
            for(int c=0;c<3;++c) pixel(x,y)[c] *= factor;
    }
};
std::vector<flicker::FrameView> views(const std::vector<Image>& images) {
    std::vector<flicker::FrameView> result;
    for (const auto& image:images) result.push_back(image.view());
    return result;
}
void globalFlicker() {
    std::vector<Image> inputs;
    for (float exposure : {1.f, 2.f, 1.f, .5f, 1.f}) inputs.emplace_back(exposure);
    const auto frames = views(inputs);
    flicker::Settings settings;
    settings.radius = 10;
    Image out;
    // With a common complete window each result has the same target exposure.
    for (std::size_t center=0; center<inputs.size(); ++center) {
        const auto result = flicker::process(frames,center,out.output(),settings);
        require(result.acceptedNeighbors == 4, "all exposure neighbors accepted");
        near(out.pixel(5,9)[0], Image().pixel(5,9)[0], 1e-5f, "global flicker removed");
    }
}
void rollingBands() {
    std::vector<Image> inputs(3);
    for (std::size_t y=0;y<inputs[0].height;++y) {
        const float gain = std::exp(.5f*std::sin(float(y)*.5f));
        for (std::size_t x=0;x<inputs[0].width;++x)
            for (int c=0;c<3;++c) {
                inputs[0].pixel(x,y)[c] *= gain;
                inputs[2].pixel(x,y)[c] /= gain;
            }
    }
    flicker::Settings settings;
    settings.rollingBandStrength=1;
    settings.rowSmoothingRadius=0;
    Image out, reference;
    for (std::size_t center=0;center<3;++center) {
        flicker::process(views(inputs),center,out.output(),settings);
        for (std::size_t y=0;y<out.height;++y)
            near(out.pixel(4,y)[0],reference.pixel(4,y)[0],1e-5f,"row flicker removed");
    }
}
void cutsAndStep() {
    std::vector<Image> inputs(5);
    for (std::size_t frame=2;frame<5;++frame) {
        for (std::size_t y=0;y<inputs[frame].height;++y)
            for (std::size_t x=0;x<inputs[frame].width;++x) {
                auto* p=inputs[frame].pixel(x,y);
                p[0]=.02f;p[1]=.2f;p[2]=.8f;
            }
    }
    Image out;
    auto result=flicker::process(views(inputs),1,out.output());
    require(result.acceptedNeighbors==1,"scene cut stops outward traversal");
    near(result.globalGain,1,1e-6f,"cut does not leak exposure");
    // A step of three must still notice a cut in the intervening frame.
    flicker::Settings settings;settings.step=3;
    inputs[3]=Image(2);
    result=flicker::process(views(inputs),0,out.output(),settings);
    require(result.acceptedNeighbors==0,"step cannot jump across scene change");
}
void motionAndNoGhosts() {
    std::vector<Image> inputs{Image(.5f),Image(2.f),Image(1.f)};
    for(std::size_t x=0;x<5;++x) for(std::size_t y=0;y<inputs[0].height;++y) {
        auto* p=inputs[0].pixel(x,y);p[0]=.9f;p[1]=.01f;p[2]=.01f;
    }
    Image out;
    auto result=flicker::process(views(inputs),1,out.output());
    require(result.acceptedNeighbors==2,"minority motion rejected without rejecting frame");
    near(result.globalGain,.5f,1e-5f,"motion does not corrupt exposure estimate");
    for(std::size_t x=0;x<out.width;++x) for(std::size_t y=0;y<out.height;++y)
        near(out.pixel(x,y)[0],inputs[1].pixel(x,y)[0]*.5f,1e-5f,"no neighbor image ghosting");
}
void identityAlphaHDR() {
    Image input(12), other(24), out;
    const auto original=input.data;
    flicker::Settings settings;settings.strength=0;
    flicker::process({input.view(),other.view()},0,out.output(),settings);
    require(out.data==original,"zero strength bitwise identity including padding fixture");
    settings.strength=1;
    for(std::size_t y=0;y<input.height;++y) for(std::size_t x=0;x<input.width;++x) {
        const float alpha=.1f+.8f*float(x)/float(input.width);
        input.pixel(x,y)[3]=alpha;other.pixel(x,y)[3]=alpha;
        for(int c=0;c<3;++c) {input.pixel(x,y)[c]*=alpha;other.pixel(x,y)[c]*=alpha;}
    }
    auto result=flicker::process({input.view(),other.view()},0,out.output(),settings);
    near(result.globalGain,std::sqrt(2.f),1e-5f,"HDR exposure estimated");
    require(out.pixel(15,3)[0]>1,"HDR not clipped to SDR");
    for(std::size_t y=0;y<input.height;++y) for(std::size_t x=0;x<input.width;++x)
        require(out.pixel(x,y)[3]==input.pixel(x,y)[3],"alpha preserved exactly");
    const auto expected=out.data;
    flicker::process({input.view(),other.view()},0,input.output(),settings);
    require(input.data==expected,"in-place center rendering");

    Image opacityA,opacityB;
    for(std::size_t y=0;y<opacityA.height;++y) for(std::size_t x=0;x<opacityA.width;++x) {
        opacityB.pixel(x,y)[3]=.25f;
        for(int c=0;c<3;++c) opacityB.pixel(x,y)[c]*=.25f;
    }
    result=flicker::process({opacityA.view(),opacityB.view()},0,out.output());
    near(result.globalGain,1,1e-6f,"opacity changes are not mistaken for exposure");
    for(std::size_t y=0;y<out.height;++y)
        require(out.data[y*out.stride+out.width*4]==-1234,"row padding preserved");
}
void stepAndGrayscaleCut() {
    std::vector<Image> inputs{Image(1),Image(8),Image(4),Image(.125f),Image(.25f)};
    flicker::Settings settings;settings.step=2;settings.radius=2;
    Image out;
    auto result=flicker::process(views(inputs),2,out.output(),settings);
    require(result.acceptedNeighbors==2,"only selected step neighbors contribute");
    near(out.pixel(2,4)[0],Image().pixel(2,4)[0],1e-5f,"step excludes intermediate exposure samples");
    Image a,b;
    for(std::size_t y=0;y<a.height;++y) for(std::size_t x=0;x<a.width;++x) {
        const float value=(x%2) ? .6f : .05f;
        for(int c=0;c<3;++c) {a.pixel(x,y)[c]=value;b.pixel(x,y)[c]=.65f-value;}
    }
    result=flicker::process({a.view(),b.view()},0,out.output());
    require(result.acceptedNeighbors==0,"structural grayscale cut detected without color cue");
}
void blackInvalidAndBounds() {
    Image black(0),out;
    auto result=flicker::process({black.view(),black.view()},0,out.output());
    require(result.globalGain==1,"black remains black");
    require(out.pixel(3,4)[0]==0,"no NaN from black");
    Image a,b(100);
    flicker::Settings settings;settings.maxGain=2;
    result=flicker::process({a.view(),b.view()},0,out.output(),settings);
    near(result.globalGain,2,1e-6f,"gain limit applied");
    a.pixel(2,3)[0]=std::numeric_limits<float>::quiet_NaN();
    result=flicker::process({a.view(),b.view()},0,out.output(),settings);
    require(std::isnan(out.pixel(2,3)[0]),"nonfinite input preserved locally");
    require(std::isfinite(out.pixel(4,3)[0]),"nonfinite input does not poison frame");
    const auto rejects=[&](const std::function<void()>& call){
        try {call();} catch(const std::invalid_argument&){return;}
        throw std::runtime_error("invalid arguments accepted");
    };
    rejects([&]{flicker::process({},0,out.output());});
    rejects([&]{flicker::process({a.view()},1,out.output());});
    auto bad=a.view();bad.rowStrideFloats=1;
    rejects([&]{flicker::process({bad},0,out.output());});
    settings.step=0;
    rejects([&]{flicker::process({a.view()},0,out.output(),settings);});
    settings={};settings.strength=std::numeric_limits<float>::quiet_NaN();
    rejects([&]{flicker::process({a.view()},0,out.output(),settings);});
}
} // namespace
int main() {
    const std::pair<const char*,std::function<void()>> tests[]={{"global flicker",globalFlicker},
        {"rolling bands",rollingBands},{"scene cuts and step",cutsAndStep},
        {"motion rejection and ghost prevention",motionAndNoGhosts},
        {"identity, alpha, HDR, in-place",identityAlphaHDR},
        {"step sampling and grayscale cuts",stepAndGrayscaleCut},
        {"black, limits, invalid inputs",blackInvalidAndBounds}};
    try {
        for(const auto& test:tests){test.second();std::cout<<"PASS "<<test.first<<'\n';}
    } catch(const std::exception& error){std::cerr<<"FAIL "<<error.what()<<'\n';return 1;}
}
