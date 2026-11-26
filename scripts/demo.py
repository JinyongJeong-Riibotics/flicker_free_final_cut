#!/usr/bin/env python3
"""Synthetic visual check, not a comparison against the commercial product."""
from array import array
from pathlib import Path
import json
import math
import statistics
import subprocess
import tempfile

root=Path(__file__).resolve().parent.parent
output=root/'build'/'demo'
output.mkdir(parents=True,exist_ok=True)
width,height,count=160,90,60
means_before=[]
with tempfile.TemporaryDirectory(prefix='clear-flicker-demo-') as temp:
    temp=Path(temp)
    raw=temp/'input.rgba32f'
    with raw.open('wb') as f:
        for frame in range(count):
            pixels=array('f')
            total=0
            for y in range(height):
                gain=math.exp((.4 if frame%2 else -.4)+.2*math.sin(2*math.pi*(3*y/height+frame/3)))
                for x in range(width):
                    base=.12+.20*x/width+.12*((x//12+y//12)%2)
                    if abs(x-(frame*2)%width)<5 and 25<y<60: base=.65
                    value=base*gain
                    total+=value
                    pixels.extend((value,value*.85,value*.65,1))
            means_before.append(total/(width*height))
            pixels.tofile(f)
    corrected=temp/'corrected.rgba32f'
    subprocess.run([str(root/'build/core/deflicker_raw'),str(width),str(height),str(raw),str(corrected),'4','1'],check=True)
    original=array('f'); original.frombytes(raw.read_bytes())
    result=array('f'); result.frombytes(corrected.read_bytes())
    means_after=[]
    preview=temp/'comparison.rgb24'
    def srgb(v):
        v=max(0,min(1,v))
        return round(255*(12.92*v if v<=.0031308 else 1.055*v**(1/2.4)-.055))
    with preview.open('wb') as f:
        for frame in range(count):
            start=frame*width*height*4
            means_after.append(statistics.fmean(result[start:start+width*height*4:4]))
            for y in range(height):
                for data in (original,result):
                    rgb=bytearray()
                    for x in range(width):
                        at=start+(y*width+x)*4
                        rgb.extend(srgb(data[at+c]) for c in range(3))
                    f.write(rgb)
    # Interior frames avoid truncated temporal windows at clip boundaries.
    before=statistics.pstdev(means_before[5:-5])/statistics.fmean(means_before[5:-5])
    after=statistics.pstdev(means_after[5:-5])/statistics.fmean(means_after[5:-5])
    report={'fixture':'synthetic grayscale texture with global/row flicker and moving rectangle',
        'layout':'left: input; right: Clear Flicker independent engine',
        'frames':count,'width':width,'height':height,
        'mean_brightness_coefficient_of_variation_before':before,
        'mean_brightness_coefficient_of_variation_after':after,
        'relative_variation_reduction':1-after/before,
        'scope':'CPU core only; not FxPlug/FCP or commercial-product equivalence validation'}
    (output/'metrics.json').write_text(json.dumps(report,indent=2)+'\n')
    subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-f','rawvideo',
        '-pixel_format','rgb24','-video_size',f'{width*2}x{height}','-framerate','30','-i',str(preview),
        '-vf','scale=960:270:flags=neighbor','-c:v','libx264','-pix_fmt','yuv420p','-movflags','+faststart',
        str(output/'comparison.mp4')],check=True)
    print(json.dumps(report,indent=2))
    print(output/'comparison.mp4')
