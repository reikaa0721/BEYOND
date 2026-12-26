"""Analytic light caustics around an inclined circular aperture. Python, numpy, Pillow."""
import numpy as np
from PIL import Image
y,x=np.mgrid[-1:1:2048j,-1:1:2048j].astype(np.float32)
u=(x*.92+y*.392)
v=(-x*.392+y*.92)
r=np.hypot(u/.59, v/.766)
a=np.arctan2(v/.766,u/.59)
g=lambda s:np.exp(-s*s)
def rgb(l,c):return l[...,None]*np.array(c,dtype=np.float32)
out=rgb(1-.4*r,(10,15,27))
for start,shade in [(-2.12,(64,173,255)),(.97,(240,121,54)),(-.38,(43,65,255))]:
    t=1-np.cos(a-start)
    out+=rgb((g((r-1)/.41)*.44+g((r-1)/.1)*.6)*np.exp(-t*3),shade)
    for j in range(28):
        f=j/27
        arc=1-.17*f*(1+np.sin(a+.4))+.09*np.sin(a*2+f*2)*f
        out+=rgb(g((r-arc)/(.008+.022*f))*np.exp(-t*2.4)*(.28-.23*f),shade)
    out+=rgb(g((r-1)/.041)*np.exp(-t*6),shade)
out+=rgb(g((r-1)/.014)*(1.05+.54*np.sin(2*a)),(230,245,255))
out+=rgb(g((r-.988)/.005), (159,194,220))
out+=rgb(g(y/.0025)*g(x/.77), (108,146,178))
for i in (-1,1):
    h=x-i*.608
    out+=rgb(g(h/.18)*g(y/.014)+g(h/.036)*g(y/.08)+g(h/.009)*g(y/.21), (200,247,255) if i<0 else (255,216,149))
Image.fromarray(np.uint8(np.clip(out,0,255))).resize((1024,1024),Image.Resampling.LANCZOS).save('App/Assets.xcassets/AppIcon.appiconset/Portal.png')
