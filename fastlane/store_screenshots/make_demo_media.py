"""Makes the demo photos and videos (original artwork) in the folder given as argument."""
import math
import os
import subprocess
import sys

import numpy as np
from PIL import Image
def scene(seed,w=3024,h=4032,noise=6):
    r=np.random.default_rng(seed)
    pal=[((255,170,110),(90,60,130),(35,30,70)),((150,205,240),(70,120,150),(25,60,70)),((250,215,160),(200,110,80),(80,40,50)),((180,220,200),(70,130,110),(20,60,55)),((235,190,210),(130,90,150),(50,35,85)),((200,225,250),(100,140,200),(30,55,110))][seed%6]
    top,mid,dark=[np.array(c,float) for c in pal]
    y=np.linspace(0,1,h)[:,None,None]; img=np.repeat(top*(1-y)+(top*.5+mid*.5)*y,w,1)
    X,Y=np.meshgrid(np.arange(w),np.arange(h)); cx,cy=w*r.uniform(.25,.75),h*r.uniform(.2,.35); d=np.hypot(X-cx,Y-cy)
    img+= (np.clip(1-d/(w*.5),0,1)**2*60)[...,None]; img[d<w*.075]=(255,245,225)
    xs=np.arange(w)
    for k in range(5):
        base=h*(.45+.12*k); line=base+sum(h*.05/(i+1)*np.sin(xs/w*math.pi*2*(i+1)*r.uniform(.7,1.6)+r.uniform(0,6)) for i in range(5))
        t=k/4; c=mid*(1-t)+dark*t; m=Y>line[None,:]; img[m]=c+((Y-line[None,:])[m]/h*-30)[:,None]
    img+=r.normal(0,noise,(h,w,1))
    return Image.fromarray(np.clip(img,0,255).astype('uint8'))


os.makedirs(sys.argv[1], exist_ok=True)
os.chdir(sys.argv[1])
for i in range(6):
    scene(i).save(f"IMG_20{i + 1}.jpg", quality=97)
for i in range(3):
    scene(i + 7, 1920, 1080).save(f"still{i}.png")
    subprocess.run([
        "ffmpeg", "-v", "error", "-y", "-loop", "1", "-i", f"still{i}.png", "-t", str(14 + i * 8), "-r", "30",
        "-vf", "scale=2304:1296,crop=1920:1080:'192+190*sin(t/3)':'100+90*cos(t/4)',noise=alls=18:allf=t",
        "-c:v", "h264_videotoolbox", "-b:v", f"{50 + i * 35}M", "-pix_fmt", "yuv420p", f"VID_30{i + 1}.mov",
    ], check=True)
