#include <metal_stdlib>
using namespace metal;

struct Universe {
    float4x4 rays;
    float4x4 uvTransform;
    float4 eyeTime;
    float4 settings;
    float4 effects;
};

struct Raster {
    float4 position [[position]];
    float2 ndc;
};

vertex Raster vertexMain(uint id [[vertex_id]]) {
    float2 p = float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1);
    return {float4(p, 0, 1), p};
}

// The analytic intersections below start at the glass. All lengths are measured
// in aperture radii. Only the first hit along each ray is shaded.
float hash21(float2 p) {
    float3 h = fract(p.xyx * float3(.1031, .1030, .0973));
    h += dot(h, h.yzx + 33.33);
    return fract((h.x + h.y) * h.z);
}

float grain(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f*f*(3.0 - 2.0*f);
    return mix(mix(hash21(i), hash21(i+float2(1,0)), f.x),
               mix(hash21(i+float2(0,1)), hash21(i+1.0), f.x), f.y);
}

float cloud(float2 p) {
    float a = .55 * grain(p);
    p = float2(p.x - 1.77*p.y, 1.77*p.x + p.y);
    a += .26 * grain(p);
    p = float2(p.x - 1.77*p.y, 1.77*p.x + p.y);
    return a + .13*grain(p) + .06*grain(p*2.1);
}

float lineAt(float d, float w) {
    return 1.0 - smoothstep(0.0, w, abs(d));
}

float2 rotate2(float2 p, float a) {
    float2 sc = float2(sin(a),cos(a));
    return float2(sc.y*p.x-sc.x*p.y, dot(sc,p));
}

float3 palette(int w) {
    return w==0 ? float3(1,.48,.16) : w==1 ? float3(.63,.38,1) : float3(.02,.86,1);
}

float3 tone(float3 v) {
    v = max(v, float3(0));
    return sqrt(saturate((v*(2.51*v+.03))/(v*(2.43*v+.59)+.14)));
}

float sparks(float2 p, float size, float time) {
    float2 id = floor(p);
    float f = hash21(id);
    float2 offset = float2(fract(f*13.4), fract(f*37.6));
    float d = length(fract(p) - .15 - .7*offset) / size;
    return f*f*f * (.7 + .3*sin(2*time + 19*f))/(1.0 + d*d*6.0);
}

// Entry distance, or a sentinel beyond the far plane.
float hitSphere(float3 p, float3 v, float r) {
    float b = dot(p, v);
    float h = b*b-dot(p,p)+r*r;
    return h > 0.0 && b < 0.0 ? -b-sqrt(h) : 1e4;
}

float3 cosmos(float3 o, float3 v, float t, float q) {
    float2 sky = v.xy/(.65-v.z);
    float gas = cloud(11.0*sky+float2(4,2));
    float trail = sky.y - sky.x*.52 + .11;
    float haze = exp(-abs(trail + .18*(gas-.5))*21.0);
    float3 col = float3(.004,.004,.014) +
                 mix(float3(.05,.18,.41),float3(.64,.15,.33),grain(19.0*sky)) *
                 pow(saturate(1.38*gas-.28), 3.0);
    col += haze * mix(float3(.046,.06,.21),float3(.44,.16,.19),gas)*gas*gas;
    col += float3(.75,.88,1) * sparks(sky*174.0,.066,t);
    col += float3(1,.86,.69) * 2.6*sparks(sky*57.0,.03,t);
    if (q>.55) col += (.14+haze)*sparks(sky*435.0,.092,t);
    float3 center = float3(-.08,.13,-3.6);
    float3 p = o-center;
    float3 sun = normalize(float3(-.63,.77,-.42));
    float orbit = t*.17 + .73;
    float3 moon = float3(1.29*cos(orbit),1.57*sin(orbit),1.64*cos(orbit));
    float3 ring = normalize(float3(-.43,1,.25+.074*sin(t*.14)));
    float rd = dot(v,ring);
    float rt = -dot(p,ring)/(abs(rd)<.0001 ? .0001 : rd);
    float body = hitSphere(p,v,1.0);
    float satellite = hitSphere(p-moon,v,.163);
    float h = min(body,satellite);
    float3 edge = p-v*dot(p,v);
    float rim = max(0.0,dot(normalize(edge+float3(.00001)),sun));
    float3 ice = float3(.27,.6,1.0);
    float3 light = float3(1,.62,.31);
    col += (.12*ice+rim*rim*light)*exp(-max(length(edge)-1.0,0.0)*8.0);
    if (h < 9999.0) {
        float3 point = p+h*v;
        bool isMoon = satellite < body;
        float3 n = normalize(isMoon ? point-moon : point);
        float3 lon = n - ring*dot(n,ring);
        float2 map = float2(dot(lon,float3(sin(t*.13),0,cos(t*.13))),dot(n,ring));
        float curl = cloud(map*5.0);
        float y = map.y + .094*curl+.009*(grain(map*32.0)-.5);
        float veins = cloud(float2(map.x*3.0,y*66.0));
        float band = .5+.5*sin(y*25.0+veins*4.0);
        float3 stone = mix(float3(.17,.075,.056),float3(1.0,.71,.42),.54*veins+.46*band);
        stone = mix(stone, float3(.85,.91,1.0),smoothstep(.59,.88,curl+.19*sin(9.0*y)));
        if (isMoon) { stone = (.18+.82*cloud(n.xy*4.7))*float3(.72,.76,.90); }
        float lambert = saturate(dot(n,sun));
        float st = -dot(point,ring)/dot(sun,ring);
        float r = length(point + st*sun);
        if (st > 0.0 && r>1.33 && r<2.36 && !isMoon) { lambert *= .40+.27*lineAt(r-1.93,.053); }
        if (!isMoon && hitSphere(point-moon,sun,.163)<9999.0) lambert *= .12;
        if (isMoon && hitSphere(point,sun,1.0)<9999.0) { lambert = 0.0; }
        float f = pow(saturate(1.0+dot(v,n)),3.6);
        col = stone * (lambert*1.74*float3(1,.91,.75)+float3(.038,.061,.124))
            + (isMoon ? .12 : 1.0)*f*(ice*.38+light*lambert*4.0);
    }
    if (rt>0.0 && rt<h) {
        float3 x = p+v*rt;
        float r = length(x);
        float mask = smoothstep(1.32,1.53,r)*(1.0-smoothstep(2.12,2.39,r));
        float strata = .26+.61*grain(float2(r*31,12))+.09*sin(136*r);
        mask *= (1.0-.94*lineAt(r-1.93,.053)) * (1.0-.78*lineAt(r-1.61,.021));
        float shade = hitSphere(x,sun,1.0)<9999.0 ? .09 : 1.0;
        float3 dust = mix(ice,light,grain(float2(8.0*r,8)))*shade;
        col = mix(col,dust*(.42+strata),saturate(mask*strata*1.32));
        if (q>.45) col += dust * mask * sparks(rotate2(x.xz,t*.026)*27.0,.12,t);
    }
    return col;
}

// Multiple polished reflections are evaluated by folding the ray in the
// unfolded rectangular corridor, preserving parallax even at grazing angles.
float3 infinityHall(float3 o, float3 v, float t, float q) {
    float2 slope = v.xy / max(.02,-v.z);
    float3 copper = float3(1,.43,.12);
    float3 mist = float3(.26,.47,.70);
    float3 material = mist * 2.6;
    float3 scatter = float3(0);
    float depth = 60.0;
    float2 walls = float2(1.27,1.97);
    float3 core = o - float3(0,.13+.14*sin(t*.65),-9.7);
    float orb = hitSphere(core,v,.647);
    float halo = abs(length(core-v*dot(core,v))-.647);
    for (int i=0; i<19; i++) {
        float fi = float(i);
        float z = fi*2.42+.38;
        if (orb<9999.0 && -v.z*orb < z) {
            float3 n = normalize(core+v*orb);
            float3 reflected = reflect(v,n);
            float2 sheen = reflected.xy/max(.1,abs(reflected.z));
            float shine = abs(sheen.y+.34*sin(sheen.x*2.2+t*.24));
            float3 light = normalize(float3(sin(t*.46),.64,cos(t*.46)));
            float gloss = pow(saturate(dot(reflected,light)),24.0);
            float fr = pow(saturate(1.0+dot(n,v)),1.45);
            material = float3(.007,.013,.024)+mist*.093*saturate(n.y) + fr*fr*4.0*copper;
            material += mist*(.62*gloss+.094*lineAt(shine,.28));
            depth = -v.z*orb;
            break;
        }
        float2 a = abs(o.xy + slope*z);
        float2 b = abs(fract((a+walls)/(4.0*walls))-.5)*4.0*walls;
        float2 reflected = abs(b-walls);
        float2 coord = mix(a,reflected,step(walls,a));
        float2 aperture = float2(.823,1.41) + .083*sin(float2(1.56,1.82)*fi + .31*t);
        float2 u = coord-aperture;
        float outer = max(u.x,u.y);
        float bevel = dot(u,float2(.7071))+.12;
        float d = max(outer,bevel);
        float fac = exp(-.61*dot(floor((a+walls)/(2.0*walls)),float2(1.0)));
        float moving = .48+.52*cos(1.04*fi-.83*t);
        scatter += fac*copper*(.11+.24*moving)*exp(-abs(d)*15.0);
        if (d>=0.0) {
            depth = z;
            float s = (u.x>u.y ? coord.y : coord.x);
            float groove = lineAt(fract(9.0*s)-.5,.066);
            float bolt = lineAt(fract(3.0*s)-.5,.033) * lineAt(d-.23,.009);
            float glaze = .31+.36*cos(s*5.0+fi*.31)+.2*cos(fi*.82-t*.5);
            float spec = lineAt(s-.62-.57*sin(t*.37+fi),.23);
            float panel = grain(float2(s*12.0,d*142.0));
            material = mix(float3(.005,.009,.018),mist,.014+.26*glaze*glaze);
            material *= .89+panel*.22;
            material *= (1.0-.72*groove) * (.23+.77*smoothstep(.0,.14,d));
            material += (.19+.81*moving)*copper*(lineAt(d-.021,.016)*3.1+lineAt(d-.136,.006)*.61);
            material += mist*(.13+.76*spec)*lineAt(d-.078,.037);
            material += copper*(bolt*4.0 + lineAt(d-.286,.004)*.24);
            if (bevel>outer) material += copper*(.08+.76*spec);
            material *= fac;
            break;
        }
    }
    float trans = exp(-depth*.034);
    float3 c = mix(mist*(.09+depth*.013),material,trans);
    if (depth>8.7) c += copper*(.45*exp(-halo*5.4)+1.47*exp(-halo*52.0));
    c += scatter*.75;
    if (q>.35) c += .65*copper*sparks((o.xy+slope*min(4.0,depth))*7.4+float2(0,t*.65),.057,t);
    return c;
}

float3 abyss(float3 o, float3 v, float t, float q) {
    float2 slope = v.xy / max(.01,-v.z);
    float3 water = float3(.014,.142,.49);
    float3 cyan = float3(.013,.85,1);
    float3 col = float3(.002,.006,.016);
    float3 light = float3(0);
    float occ = 1.0;
    for (int i=0; i<22; i++) {
        float fi = float(i);
        float z = .62+fi*1.43;
        float2 p = o.xy + slope*z + .16*float2(sin(fi*.3+t*.27),cos(fi*.39));
        float r = length(p);
        float2 n = p/max(.0001,r);
        float f = atan2(n.y,n.x+1.0e-7f)/6.2831853;
        float a = f+.023*t*cos(1.93*fi)+fi*.18;
        float sector = floor(86.0*a);
        float h = hash21(float2(sector - 86.0*floor(sector/86.0),fi));
        float undulation = sin(12.56637*a + fi*.51);
        float radius = 1.11+.22*sin(fi*.42+t*.35)+.118*h+.164*undulation;
        float d = r-radius;
        float emit = pow(saturate(sin(a*18.85+fi*.58)*.5+.49),3.0)*(.21+.36*h);
        light += occ*cyan*emit*exp(-abs(d)*7.0);
        if (d > 0.0) {
            float strut = lineAt(fract(86.0*a)-.5,.081);
            float scales = grain(float2(fi+h*2.0,d*8.0+h));
            float ribs = pow(.5+.5*cos(93.0*d+h*1.2),7.0);
            float edge = exp(-d*14.0);
            col = water*(.08+.42*h)*(.26+.74*strut);
            col += water*(.2*scales+.26*ribs)*(.37+emit)*(.28+.72*edge);
            col += cyan*edge*(.16+.37*emit)*(.36+.64*scales);
            col += emit*cyan*(lineAt(d-.03,.018)*4.1+lineAt(d-.24,.012));
            col += water*lineAt(d-.16,.09)*.36;
            col *= occ*exp(-d*1.6);
            break;
        }
        if (q>.38 && i<7) {
            light += .76*float3(.34,.96,1)*occ*sparks(p*(4.2+.21*fi)+float2(fi*7.03,t*.34),.093,t);
        }
        occ *= .874;
    }
    return col + light + water*(.34+.32*grain(slope*43.0))*(1.0-occ)*occ;
}

float3 cameraRGB(texture2d<float> y, texture2d<float> cbcr, float2 uv) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 c = cbcr.sample(s,uv).rg-.5;
    float l = y.sample(s,uv).r;
    return saturate(l+float3(1.402*c.y,-.344136*c.x-.714136*c.y,1.772*c.x));
}

fragment float4 fragmentMain(Raster in [[stage_in]], constant Universe& u [[buffer(0)]],
                             texture2d<float> y [[texture(0)]], texture2d<float> cbcr [[texture(1)]],
                             texture2d<float> depthTex [[texture(2)]]) {
    float2 uv = in.ndc*float2(.5,-.5)+.5;
    float2 camUV = (u.uvTransform*float4(uv,0,1)).xy;
    float3 dir = (u.rays * float4(in.ndc,1,0)).xyz;
    float3 eye = u.eyeTime.xyz;
    float time = u.eyeTime.w;
    float quality = u.settings.w;
    int mode = int(u.settings.y);
    int effect = int(u.settings.z);
    int world = (mode==2 && effect==2) ? 2 : int(u.settings.x);
    float3 camera = float3(0);
    float3 rim = float3(0);
    float mask = 1.0;
    float travel = -eye.z / min(-.00001,dir.z);
    float3 o = float3(eye.xy + travel * dir.xy,0);
    if (mode>0) {
        camera = cameraRGB(y,cbcr,camUV);
        if (mode==1 || eye.z<=0.0 || dir.z>=-.00001 || u.effects.z<=.001)
            return float4(camera,1);
        float2 p = o.xy/u.effects.z;
        float r = length(p);
        float d = r-1.0;
        if (effect==1) {
            p.x += .11*sin(4.0*p.y+time)+.18*(grain(float2(14*p.y,time))-.5);
            d = abs(p.x)-.28*(1.0-p.y*p.y);
        } else if (effect==2) {
            d += .04*grain(9.0*p+time);
        }
        if (d>.34) return float4(camera,1);
        if (u.effects.x>.5) {
            constexpr sampler s(filter::nearest,address::clamp_to_edge);
            float real = depthTex.sample(s,camUV).r;
            if (real>.05 && real+.045 < travel*u.effects.y) return float4(camera,1);
        }
        float aa = clamp(2.4*travel/(max(1.0,u.effects.w)*u.effects.z),.002,.046);
        float2 bend = p/(.1+r)*.037*exp(-abs(d)*18.0);
        if (effect==3) {
            bend = p*(.21*sin(16.0*r-3.0*time)+.31)*(1.0-smoothstep(.0,1.19,r));
        }
        float2 delta = (u.uvTransform*float4(bend.x,-bend.y,0,0)).xy;
        camera = cameraRGB(y,cbcr,camUV+delta);
        camera.r = cameraRGB(y,cbcr,camUV+delta*1.23).r;
        camera.b = cameraRGB(y,cbcr,camUV+delta*.81).b;
        if (effect==3) return float4(camera,1);
        mask = 1.0-smoothstep(-aa,aa,d);
        rim = palette(world)*(.54*exp(-abs(d)*16.0)+.87*lineAt(d,max(aa,.014)));
        if (mask<=0.0) return float4(camera+rim,1);
    }
    float3 v = normalize(dir);
    float3 col;
    if (world==0) col = infinityHall(o,v,time,quality);
    else if (world==1) col = cosmos(o,v,time,quality);
    else col = abyss(o,v,time,quality);
    if (mode==0) col *= 1.0-.23*dot(in.ndc,in.ndc);
    float3 rgb = mix(camera,tone(col),mask)+rim;
    return float4(rgb + (hash21(in.position.xy)-.5)/255.0,1);
}
