#include "Deflicker.hpp"
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <limits>
#include <stdexcept>
#include <string>
#include <vector>

// Test/preview harness: native little-endian float32 premultiplied linear RGBA.
// This is not an FCP plug-in or a general video decoder.
int main(int argc, char** argv) {
    try {
        if (argc != 7) {
            std::cerr << "Usage: deflicker_raw WIDTH HEIGHT INPUT.rgba32f OUTPUT.rgba32f RADIUS ROLLING_STRENGTH\n";
            return 2;
        }
        const auto parseSize=[](const char* s) {
            std::string v(s); size_t end=0;
            if (v.empty() || v[0]=='-') throw std::invalid_argument("Invalid size");
            auto n=std::stoull(v,&end);
            if(end!=v.size() || n==0 || n>16384) throw std::invalid_argument("Size must be 1..16384");
            return static_cast<size_t>(n);
        };
        size_t width=parseSize(argv[1]),height=parseSize(argv[2]);
        auto inputPath=std::filesystem::weakly_canonical(argv[3]);
        auto outputPath=std::filesystem::weakly_canonical(argv[4]);
        if (inputPath==outputPath || std::filesystem::exists(outputPath))
            throw std::invalid_argument("Output must be a new file distinct from input");
        flicker::Settings settings;
        size_t end=0;
        settings.radius=std::stoi(argv[5],&end);
        if(end!=std::string(argv[5]).size() || settings.radius<0 || settings.radius>19)
            throw std::invalid_argument("Radius must be 0..19");
        settings.rollingBandStrength=std::stof(argv[6],&end);
        if(end!=std::string(argv[6]).size() || !(settings.rollingBandStrength>=0 && settings.rollingBandStrength<=1))
            throw std::invalid_argument("Rolling strength must be 0..1");
        size_t floats=width*height*4, bytes=floats*sizeof(float);
        auto totalBytes=std::filesystem::file_size(inputPath);
        if (!totalBytes || totalBytes%bytes) throw std::invalid_argument("Input must contain complete float32 RGBA frames");
        size_t count=totalBytes/bytes;
        size_t capacity=std::min(count,static_cast<size_t>(settings.radius*2+1));
        if ((capacity+1)*bytes>size_t(2)*1024*1024*1024)
            throw std::invalid_argument("Window exceeds the harness 2 GiB memory limit");
        std::ifstream input(inputPath,std::ios::binary);
        if(!input) throw std::runtime_error("Cannot open input");
        std::vector<std::vector<float>> window(capacity,std::vector<float>(floats));
        std::vector<float> result(floats);
        std::ofstream output(outputPath,std::ios::binary);
        if(!output) throw std::runtime_error("Cannot create output");
        for(size_t i=0;i<count;++i) {
            size_t first=i>size_t(settings.radius)?i-settings.radius:0;
            size_t last=std::min(count-1,i+settings.radius);
            std::vector<flicker::FrameView> views;
            for(size_t j=first;j<=last;++j) {
                auto& frame=window[j-first];
                input.seekg(static_cast<std::streamoff>(j*bytes));
                if(!input.read(reinterpret_cast<char*>(frame.data()),bytes)) throw std::runtime_error("Input read failed");
                views.push_back({frame.data(),width,height,width*4});
            }
            flicker::process(views,i-first,{result.data(),width,height,width*4},settings);
            if(!output.write(reinterpret_cast<const char*>(result.data()),bytes)) throw std::runtime_error("Output write failed");
        }
        output.close();
        if(!output) throw std::runtime_error("Output close failed");
        std::cout << "Processed " << count << " frames\n";
    } catch(const std::exception& error) {
        std::cerr << error.what() << '\n'; return 1;
    }
}
