#include <metal_stdlib>
using namespace metal;

struct Universe {
    float4x4 rays;
    float4x4 uvTransform;
    float4 eyeTime;
    float4 settings;
    float4 effects;
    float4 action;  // touch XY in world glass units, age, sustained ability
    float4 control; // drag XY, hidden event age, optical mode
    float4 extra;   // seed count, stroke count, slit radius, inward zoom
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
    if (w==0) return float3(1,.48,.16);
    if (w==1) return float3(.63,.38,1);
    if (w==2) return float3(.02,.86,1);
    if (w==3) return float3(.68,.72,1);
    return float3(.19,1,.58);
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

float impulse(float2 pos, float4 touch) {
    float dist = length(pos-touch.xy);
    float front = dist-touch.z*1.85;
    return exp(-touch.z*1.3) * (exp(-abs(front)*8.0) + .48*lineAt(front,.032));
}

// A tapered wing with two articulated lobes and a trailing tail. The ray is
// tested against the swimmer's own Z before compositing it between reef layers.
float3 manta(float2 p, float t, float flash) {
    float x = abs(p.x);
    float wing = p.y - .05*sin(2.4*t) - .21*x*sin(t*2.2+x*2.0);
    float body = smoothstep(.0,.12, (1.0-x)*.37-abs(wing+.38*x*x));
    float tail = lineAt(p.x-.022*sin(6.0*p.y+2.0*t),.022)*step(-1.08,p.y)*step(p.y,0.0);
    float spine = lineAt(wing+.38*x*x-(1.0-x)*.30,.028)*body;
    float arc = wing+.38*x*x;
    float gills = lineAt(x-.115,.076) * body * pow(.5+.5*cos(105.0*arc),5.0);
    float specks = sparks(p*19.0,.14,t)*body;
    float lip = lineAt(arc+(1.0-x)*.28,.047)*body;
    float fins = lineAt(x-.17-.04*wing,.09)*lineAt(wing-.31,.17);
    float ink = max(max(tail,body),fins);
    return float3(ink,spine*.4+specks*(1.2+flash)+.12*gills+.22*lip+.15*fins,tail);
}

float3 cosmos(float3 o, float3 v, float t, float q, float4 act, float4 drag) {
    float wave = impulse(o.xy,act);
    float nova = exp(-drag.z*.72);
    float2 shift = float2(.56*sin(drag.x),.73*sin(drag.y));
    float2 bend = o.xy-shift;
    float r2 = dot(bend,bend);
    float well = act.w * .13 / max(.14,r2);
    v = normalize(v-float3(bend*well*.17,0));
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
    // Thin hot trails with bounded recurrence; shadows still come from intersections.
    float2 shower = rotate2(sky,.66)*9.0;
    float lane = floor(shower.x*6.0);
    float cycle = fract(t*.25+hash21(float2(lane,1.0)));
    float meteor = lineAt(fract(shower.x*6.0)-.5,.07) * exp(-abs(shower.y-1.6+cycle*3.2)*18.0);
    col += float3(.7,.83,1.0)*meteor*(.2+nova*5.0+act.w);
    float3 center = float3(-.08+shift.x,.13+shift.y,-3.6);
    float3 p = o-center;
    float3 sun = normalize(float3(-.63,.77,-.42));
    float orbit = t*.17 + .73 + drag.x + wave*.025;
    float3 moon = float3(1.29*cos(orbit),1.57*sin(orbit),1.64*cos(orbit));
    moon = mix(moon,float3(.72*cos(t*.52),.48*sin(t*.52),1.63),act.w);
    float3 ring = normalize(float3(-.43+.6*sin(drag.x),1,.25+.32*sin(drag.y)+.074*sin(t*.14)));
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
    float lens = length(edge);
    col += float3(.32,.6,1.0)*wave*.42;
    col += float3(1,.58,.24)*nova*exp(-abs(lens-1.02)*5.0);
    if (act.w>.001) {
        float ringLight = exp(-abs(lens-.82)*22.0);
        col = mix(col,float3(.001,.001,.004),act.w*(1.0-smoothstep(.66,.84,lens)));
        col += act.w*ringLight*(ice*.6+light*(1.0+rim));
    }
    return col;
}

// Multiple polished reflections are evaluated by folding the ray in the
// unfolded rectangular corridor, preserving parallax even at grazing angles.
float3 infinityHall(float3 o, float3 v, float t, float q, float4 act, float4 drag) {
    float wave = impulse(o.xy,act);
    float nova = exp(-drag.z*.62);
    float2 slope = v.xy / max(.02,-v.z);
    float3 copper = mix(float3(1,.43,.12),float3(.22,.8,1.0),nova);
    float3 mist = float3(.26,.47,.70);
    float3 material = mist * 2.6;
    float3 scatter = float3(0);
    float depth = 60.0;
    float2 walls = float2(1.27,1.97);
    float3 core = o - float3(0,.13+.14*sin(t*.65),-9.7);
    float orb = hitSphere(core,v,.647*(1.0-.86*act.w));
    float halo = abs(length(core-v*dot(core,v))-.647);
    for (int i=0; i<19; i++) {
        float fi = float(i);
        float z = fi*2.42+.38;
        if (orb<9999.0 && -v.z*orb < z) {
            float3 n = normalize(core+v*orb);
            float3 reflected = reflect(v,n);
            float3 light = normalize(float3(sin(t*.46),.64,cos(t*.46)));
            float gloss = pow(saturate(dot(reflected,light)),24.0);
            float fr = pow(saturate(1.0+dot(n,v)),1.45);
            material = float3(.007,.013,.024)+mist*.093*saturate(n.y) + fr*fr*4.0*copper;
            material += mist*.62*gloss;
            depth = -v.z*orb;
            break;
        }
        float turn = .12*sin(drag.x)*fi+.077*fi*act.w+.12*sin(.44*fi+.42*t)*act.w;
        float2 a = abs(rotate2(o.xy + slope*z,turn));
        float2 b = abs(fract((a+walls)/(4.0*walls))-.5)*4.0*walls;
        float2 reflected = abs(b-walls);
        float2 coord = mix(a,reflected,step(walls,a));
        float2 aperture = float2(.823,1.41) + .083*sin(float2(1.56,1.82)*fi + .31*t);
        float opening = .22*sin(drag.y+.42*fi)-.22*sin(.42*fi);
        aperture += opening + .28*act.w + .08*wave;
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
    c += copper*wave*(.41+scatter);
    c += (act.w+nova)*mist*exp(-abs(halo)*3.1)*.36;
    return c;
}

float3 abyss(float3 o, float3 v, float t, float q, float4 act, float4 drag) {
    float wave = impulse(o.xy,act);
    float nova = exp(-drag.z*.55);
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
        float a = f+.023*t*cos(1.93*fi)+fi*.18+.13*drag.x;
        float sector = floor(86.0*a);
        float h = hash21(float2(sector - 86.0*floor(sector/86.0),fi));
        float undulation = sin(12.56637*a + fi*.51);
        float radius = 1.11+.22*sin(fi*.42+t*.35)+.118*h+.164*undulation;
        radius += .22*sin(drag.y) + .24*act.w + .12*wave;
        float d = r-radius;
        if (i==4 || i==11) {
            float x = i==4 ? .73*sin(.42*t+drag.x) : .95*sin(.33*t-1.15);
            float y = i==4 ? .75*cos(.42*t+drag.x) : -.48*cos(.5*t);
            float2 loc = rotate2(p-float2(x,y),x*.5)/(i==4 ? .63+.62*act.w : 1.0+nova);
            float3 animal = manta(loc,t+fi,wave);
            if (animal.x>.5) {
                light *= .36;
                col = float3(.0,.016,.055)+cyan*animal.y*(.59+wave+nova+.4*act.w);
                break;
            }
            light += cyan*(.027+act.w*.058+nova*.21)*exp(-dot(loc,loc)*1.64);
        }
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
    light += cyan*wave*.32 + float3(.51,.16,.83)*nova*exp(-abs(length(o.xy)-drag.z*1.34)*4.7);
    return col + light + water*(.34+.32*grain(slope*43.0))*(1.0-occ)*occ;
}

// Opposing plane pairs give an elongated bevelled octahedron. Clipping is
// done in scaled object coordinates, so both entry and exit remain analytic.
float2 clipFour(float4 p, float4 v) {
    float4 inv = 1.0 / (v + step(abs(v),float4(.000001))*.000002);
    float4 a = -p*inv;
    float4 lo = a - abs(inv);
    float4 hi = a + abs(inv);
    return float2(max(max(lo.x,lo.y),max(lo.z,lo.w)),min(min(hi.x,hi.y),min(hi.z,hi.w)));
}

float4 diamondPlanes(float3 p) {
    return float4(p.x+p.y+p.z, p.x+p.y-p.z, p.x-p.y+p.z, p.x-p.y-p.z);
}

float4 sidePlanes(float3 p) {
    return float4(p.x,p.z,.7071*(p.x+p.z),.7071*(p.x-p.z))*1.64;
}

float2 clipGem(float3 p, float3 v) {
    float2 a = clipFour(diamondPlanes(p),diamondPlanes(v));
    float2 b = clipFour(sidePlanes(p),sidePlanes(v));
    return float2(max(a.x,b.x),min(a.y,b.y));
}

float3 gemNormal(float3 p, float3 inv) {
    float4 s = abs(sidePlanes(p));
    if (s.x>.9998) return float3(sign(p.x),0,0);
    if (s.y>.9998) return float3(0,0,sign(p.z));
    if (max(s.z,s.w)>.9998) return normalize(float3(sign(p.x),0,sign(p.z))*inv);
    return normalize(sign(p)*inv);
}

float3 gemSpace(float3 p, float3 ang) {
    p.xy = rotate2(p.xy,ang.z);
    p.yz = rotate2(p.yz,ang.y);
    p.xz = rotate2(p.xz,ang.x);
    return p;
}

float3 fromGem(float3 p, float3 ang) {
    p.xz = rotate2(p.xz,-ang.x);
    p.yz = rotate2(p.yz,-ang.y);
    p.xy = rotate2(p.xy,-ang.z);
    return p;
}

float3 studio(float3 v, float t) {
    float a = dot(v,normalize(float3(.33,.71,-.1)));
    float b = dot(v,normalize(float3(-.65,.4,.7)));
    float white = lineAt(a-.63,.043)*3.0+lineAt(b+.53,.018)+.5*lineAt(b-.86,.15);
    float3 blue = float3(.023,.16,.97);
    float3 rose = float3(1,.11,.68);
    float3 sky = mix(blue,rose,smoothstep(-.4,.42,v.x))*(.025+.41*pow(abs(v.y),4.0));
    sky += float3(.34,.95,1.0)*(.53*lineAt(a+.27,.15)+.72*lineAt(b-.28,.08));
    sky += white*float3(.84,.95,1);
    sky += float3(1,.52,.15)*lineAt(a+.46+.09*sin(t*.2),.11);
    return sky;
}

float3 prism(float3 o, float3 v, float t, float q, float4 act, float4 drag) {
    float2 slope = v.xy/max(.01,-v.z);
    float burst = exp(-drag.z*.94);
    float split = act.w;
    float turn = drag.x+t*.105;
    float wave = impulse(o.xy,act);
    float focus = pow(saturate(.5-.5*cos(drag.x)),24.0);
    float3 ice = float3(.14,.63,1.0);
    float3 rose = float3(1.0,.096,.52);
    float2 bg = o.xy+slope*11.0;
    float haze = cloud(bg*.71+.04*t);
    float3 col = float3(.003,.005,.021)+mix(float3(.02,.05,.15),float3(.13,.043,.16),haze)
                 *(.08+1.21*haze*haze)*exp(-dot(bg,bg)*.078);
    col += ice*.46*sparks(bg*5.0,.076,t);
    // Three rings of individually faceted flecks, with per-ring parallax.
    for (int j=0;j<3;j++) {
        float layer = float(j);
        float2 a = o.xy+slope*(2.8+layer*1.7);
        float angle = atan2(a.y,a.x+.00001);
        float lane = (angle+turn*(.3+.27*layer))*12.732395;
        float seed = hash21(float2(floor(lane)-80.0*floor(lane/80.0),layer));
        float path = 1.11+.42*layer+.24*sin(3.0*angle+.66*t+layer)+.28*split;
        float target = path+.32*(seed-.48);
        float arc = length(a)-path;
        float strength = pow(saturate(.5+.5*sin(angle*3.0+turn*4.0+layer)),6.0);
        col += mix(ice,rose,.37*layer)*strength*(.15+.18*focus)*lineAt(arc,.009);
        float2 d = float2((fract(lane)-.5)*.13,length(a)-target);
        float edge = abs(d.x)*2.1+abs(d.y)*(.55+seed);
        float fac = 1.0-smoothstep(.003,.011,edge-.024*seed);
        col += mix(ice,rose,seed)*fac*(.07+seed*seed*.42)*(d.x*d.y>0.0 ? .19 : 1.3);
    }
    float best = 1e4;
    float3 hit = float3(0), scale = float3(1), angles = float3(0);
    float piece = 0.0;
    float3 scatter = float3(0);
    int count = q>.45 ? 23 : 15;
    for (int i=0;i<count;i++) {
        float k = float(i);
        float seed = hash21(float2(k,2));
        float orbit = turn + k*2.39996;
        float elevation = sin(k*1.78+.5);
        float radius = .78+.38*seed+split*(.47+.52*seed)+.15*burst;
        float3 center = float3(cos(orbit)*radius,elevation*(1.28+split*.6),sin(orbit)*radius);
        float extent = .19+.56*seed;
        float yaw = orbit+k;
        float tilt = .29*sin(yaw+.2*t)+.34*drag.y;
        float spin = .46*cos(orbit)+split*(k+sin(.37*t+orbit));
        float3 inv = float3(3.8,1.0,4.0)/extent;
        if (i==0) {
            center = float3(0,.06*cos(.5*t),0);
            extent = 1.75-.97*split;
            inv = float3(1.37,1.0,1.42)/extent;
            yaw = turn+.56;
            tilt = .17 + .38*sin(drag.y);
            spin = .12 + .08*sin(.24*t)+split*.35;
        }
        center.z -= 4.0;
        float3 p = o-center;
        float3 along = p-v*dot(v,p);
        if (dot(along,along)>extent*extent) continue;
        float3 a = float3(yaw,tilt,spin);
        float3 local = gemSpace(p,a)*inv;
        float3 dir = gemSpace(v,a)*inv;
        float2 range = clipGem(local,dir);
        if (range.x>0.0 && range.x<range.y && range.x<best) {
            best = range.x;
            hit = local+dir*best;
            scale = inv;
            angles = a;
            piece = seed;
        }
        float3 crossLight = local-dir*dot(local,dir)/max(.001,dot(dir,dir));
        scatter += ice*.017*exp(-dot(crossLight,crossLight)*5.3);
    }
    float2 core = o.xy+slope*4.0;
    float r = length(core);
    float plane = abs(core.y+.12*core.x);
    col += ice*.23*exp(-r*r*.77)+rose*.14*exp(-abs(r-.88)*4.7);
    if (best < 9999.0) {
        float3 normal = gemNormal(hit,scale);
        float3 ray = gemSpace(v,angles);
        float3 reflected = fromGem(reflect(ray,normal),angles);
        float3 glass = refract(ray,normal,1.0/1.49);
        float thickness = max(.0,clipGem(hit,glass*scale).y);
        float3 back = hit+glass*scale*thickness;
        float3 exitN = gemNormal(back,scale);
        float3 transmitted = refract(glass,-exitN,1.49);
        if (dot(transmitted,transmitted)<.2) {
            float3 bounce = reflect(glass,exitN);
            float span = max(0.0,clipGem(back,bounce*scale).y);
            float3 facet = gemNormal(back+bounce*scale*span,scale);
            transmitted = refract(bounce,-facet,1.49);
            if (dot(transmitted,transmitted)<.2) transmitted = reflect(bounce,facet);
            thickness += .37*span;
        }
        transmitted = fromGem(transmitted,angles);
        float3 dispersion = .055*fromGem(exitN-normal,angles);
        float3 inner = studio(transmitted,t);
        if (q>.39) {
            inner.r = studio(transmitted-dispersion,t).r;
            inner.b = studio(transmitted+dispersion,t).b;
        }
        float fresnel = pow(saturate(1.0+dot(normal,ray)),3.0);
        float3 tint = mix(float3(.045,.45,.98),float3(.94,.12,.87),piece*.72);
        float3 absorption = exp(-thickness*(1.0-tint)*2.43);
        float3 depthPoint = hit + glass*scale*(.31*thickness);
        float vein = grain(22.0*depthPoint.xy+depthPoint.z*7.0);
        float stripe = .5+.5*sin(101.0*depthPoint.y+2.0*vein+.31*t);
        col = inner*absorption*(.77+.08*stripe)+studio(reflected,t)*(.29+.72*fresnel);
        float seam = abs(dot(abs(hit),float3(1))-1.0);
        float4 clipSide = abs(sidePlanes(hit));
        float edge = max(seam,abs(max(max(clipSide.x,clipSide.y),max(clipSide.z,clipSide.w))-1.0));
        col += ice*.93*lineAt(edge,.016);
        col += tint*(.024*stripe+.041)*exp(-abs(hit.y)*2.0);
        col += (.15+focus*.36)*ice*exp(-abs(back.x+.24*back.y)*12.0);
        float3 absorptionEdge = .5+.5*cos(float3(1.0,3.0,5.0)+thickness*10.0);
        col += (absorptionEdge*.86+ice*.41)*fresnel;
        col += (ice+.24)*lineAt(min(abs(hit.x),abs(hit.z)),.008)*step(seam,.001);
        col += float3(.93,.65,1.0)*exp(-r*7.3);
    }
    col += scatter+(.4+focus+3.0*burst)*ice*exp(-plane*98.0-r*1.4);
    col += (ice*.68+rose*.32)*(wave*.63 + (1.4+focus+burst*4.0)*exp(-r*12.0));
    col += rose*burst*lineAt(r-drag.z*2.1,.14);
    return col;
}

// Each flower consists of nested, tilted paraboloids. Intersect them directly,
// then clip the shell to the polar contour of its petals. This avoids marching
// and lets near petals occlude stamens and neighbouring flowers at oblique views.
float3 bloom(float3 o, float3 v, float t, float q, float4 act, float4 drag,
             int seeds, constant float4* marks) {
    float2 slope = v.xy/max(.01,-v.z);
    float3 mint = float3(.05,1,.72);
    float3 lilac = float3(.73,.37,1.0);
    float3 gold = float3(1,.67,.21);
    float nova = exp(-drag.z*.47);
    float pulse = impulse(o.xy,act);
    float2 bg = o.xy+slope*13.0;
    float gas = cloud(bg*.53+float2(.02*t,.05*t));
    float haze = pow(saturate(gas),3.0);
    float3 col = float3(.002,.005,.023)+mix(float3(.024,.052,.29),mint*.24,gas)*haze;
    col += (.012+.042*gas)*mint*exp(-abs(bg.x+.62*bg.y));
    float3 rays = float3(0);
    float nearest = 1e4;
    int n = 5+seeds;
    for (int i=0; i<n; i++) {
        float k = float(i);
        float hue = hash21(float2(k,5.7));
        float depth = 3.9;
        float radius = 1.03;
        float age = 40.0;
        float2 at = float2(.09,.16);
        if (i==1) { at=float2(-.83,1.27); radius=.55; depth=3.11; }
        if (i==2) { at=float2(.85,1.0); radius=.43; depth=5.4; }
        if (i==3) { at=float2(.69,-1.23); radius=.54; depth=2.64; }
        if (i==4) { at=float2(-.83,-.61); radius=.36; depth=2.13; }
        if (i>4) {
            float4 seed = marks[i-5];
            hue = seed.w;
            age = seed.z;
            depth = 1.05+1.46*hue;
            radius = (.22+.23*hue)*(.09+.91*smoothstep(0.0,1.23,age));
            at = seed.xy;
        }
        float phase = k*2.39996 + t*(.27+.09*hue);
        float reach = length(act.xy-at);
        float bloomWave = exp(-abs(reach-act.z*1.6)*3.0);
        float spread = act.w+.31*nova+.47*bloomWave;
        radius *= 1.0+spread*.23;
        at += smoothstep(.1,1.6,age)*float2(.095*sin(phase+.32*drag.x),.06*cos(phase+.16*drag.y));
        float3 tint = mix(mint,lilac,hue*hue);
        if (i==0) tint = mix(float3(.27,.84,1),float3(1,.056,.47),.53+.27*sin(t*.27));
        tint = mix(tint,gold,nova*.41);
        float2 p = o.xy+slope*depth-at;
        float dist = length(p);
        float zHit = depth/max(.001,-v.z);
        float stem = p.x-.21*sin(p.y*2.0)*cos(phase)-p.y*.26*sin(k+phase*.5);
        if (p.y<0.0 && zHit<nearest && abs(stem)<.22 && age>.23) {
            float g = exp(-abs(stem)*27.0);
            float tip = .5+.5*cos(p.y*9.0+phase);
            float spot = lineAt(stem,.012)*tip;
            float membrane = lineAt(stem+.065*sin(p.y*7.0),.04*tip+.002);
            float leaf = saturate(.19*g+.35*spot+.12*membrane);
            col += (tint*.7+mint*.3)*leaf*exp(.84*p.y);
        }
        if (dist>radius*1.9) continue;
        if (zHit<nearest) rays += .058*tint*exp(-1.7*(dist/radius)*(dist/radius));
        float3 ang = float3(.31*sin(k+t*.31),.31*cos(phase+1.0)+.13,phase*.32);
        float3 eye = gemSpace(float3(o.xy-at,depth),ang)/radius;
        float3 dir = gemSpace(v,ang)/radius;
        float3 pistil = eye-float3(0,0,.18);
        float tip = hitSphere(pistil*radius,dir*radius,radius*.111);
        if (tip < nearest) {
            float3 norm = normalize(pistil+dir*tip);
            col = mix(gold,tint,.38)*(1.13+1.26*grain(norm.xy*5.0)+spread);
            nearest = tip;
        }
        int layers = (i==0 || q>.45) ? 4 : 3;
        for (int layer=0;layer<layers;layer++) {
            float f = float(layer);
            float size = 1.0-f*.204;
            float lift = .043*f;
            float curvature = (.26+.185*f+.104*cos(phase)-.15*act.w)/size;
            float a = curvature*dot(dir.xy,dir.xy);
            float b = 2.0*curvature*dot(eye.xy,dir.xy)-dir.z;
            float c = curvature*dot(eye.xy,eye.xy)-eye.z+lift;
            float discriminant = b*b-4.0*a*c;
            if (discriminant<.00001) continue;
            // The second root is the front of an upward-opening bowl.
            float root = sqrt(discriminant);
            float travel = -2.0*c / max(.00001,b+root);
            if (b<0.0 && a>.00001) travel = (root-b)/(2.0*a);
            if (travel<0.0 || travel>=nearest) continue;
            float3 local = eye+travel*dir;
            float r = length(local.xy)/size;
            if (r>1.13 || r<.046) continue;
            float theta = atan2(local.y,local.x+.000001);
            float count = 11.0+f+floor(4.0*hue);
            float angle = theta*count+f*1.41+sin(phase+.27*f)+r*.87;
            float lobe = .5+.5*cos(angle);
            float taper = pow(lobe,.31);
            float border = (.24+.76*taper)*(.94+.064*sin(3.0*theta+f+phase));
            float edge = border-r;
            if (edge<0.0) continue;
            nearest = travel;
            float longitudinal = angle*.159155;
            float veins = .38+.62*grain(float2(longitudinal*16.0,r*2.1));
            float rib = pow(lobe,8.0);
            float filament = pow(saturate(.5+.5*cos(angle*6.0+r*5.0)),11.0);
            float rim = lineAt(edge,.046);
            float3 normal = normalize(float3(-2.0*curvature*local.xy,1.0));
            float incidence = saturate(dot(normal,normalize(float3(-.6,.66,.62))));
            float tintShift = .5+.5*sin(f*1.61+phase+.7*r);
            float3 petals = mix(tint,float3(.86,.068,.61),tintShift*.32);
            float lumen = .035+.21*r+.16*incidence+.23*incidence*incidence;
            col = petals*lumen*veins*(.24+.91*lobe);
            col += mix(tint,float3(1.0),.33)*(.052*filament+.077*rib)*veins;
            col += mix(tint,mint,.27)*rim*(.26+.53*r);
            col += gold*exp(-r*6.0)*(.26+.64*f);
            col += mix(gold,tint,.67)*pow(saturate(.5+.5*cos(theta*29.0+f)),6.0)*lineAt(r-.32,.15);
            col += .14*tint*spread*(.23+rib+rim);
        }
    }
    for (int i=0;i<4;i++) {
        float depth = .48+float(i)*2.11;
        float2 p = o.xy+slope*depth;
        float2 drift = float2(.26*sin(t*.41+p.y*.76),-.36*t);
        float2 coord = p*(1.62+.77*float(i))+drift;
        float dots = sparks(coord,.027+.008*float(i),t);
        float glow = sparks(coord,.131,t);
        float behind = depth<nearest*(-v.z) ? 1.0 : .0;
        rays += mix(mint,gold,float(i)*.30)*(2.4*dots+.16*glow)*behind*(1.0+2.0*nova);
    }
    return col+rays+mix(mint,lilac,.42)*pulse*.54;
}

float3 cameraRGB(texture2d<float> y, texture2d<float> cbcr, float2 uv) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 c = cbcr.sample(s,uv).rg-.5;
    float l = y.sample(s,uv).r;
    return saturate(l+float3(1.402*c.y,-.344136*c.x-.714136*c.y,1.772*c.x));
}

fragment float4 fragmentMain(Raster in [[stage_in]], constant Universe& u [[buffer(0)]],
                             constant float4* marks [[buffer(1)]],
                             texture2d<float> y [[texture(0)]], texture2d<float> cbcr [[texture(1)]],
                             texture2d<float> depthTex [[texture(2)]]) {
    float2 uv = in.ndc*float2(.5,-.5)+.5;
    float2 camUV = (u.uvTransform*float4(uv,0,1)).xy;
    float3 dir = (u.rays * float4(in.ndc,1,0)).xyz;
    float3 eye = u.eyeTime.xyz;
    float time = u.eyeTime.w;
    float quality = u.settings.w;
    float4 act = u.action;
    float4 drag = u.control;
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
            int points = clamp(int(u.extra.y),0,24);
            if (points>=2) {
                float nearest = 1e5;
                for (int i=1;i<points;i++) {
                    float2 start = marks[11+i].xy;
                    float2 segment = marks[12+i].xy-start;
                    float2 relative = p-start;
                    float f = saturate(dot(relative,segment)/max(.000001,dot(segment,segment)));
                    float2 diff = relative-segment*f;
                    nearest = min(nearest,dot(diff,diff));
                }
                float width = max(.018,u.extra.z);
                float crackle = grain(p*12.0+.29*time)-.5;
                d = sqrt(nearest)-width*(1.0+.29*crackle);
            } else {
                float width = max(.03,u.extra.z)*(1.0-p.y*p.y);
                float shimmer = .1*sin(4.0*p.y+time)+.1*(grain(float2(14*p.y,time))-.5);
                d = abs(p.x+max(0.0,width)*shimmer)-width;
            }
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
            float2 relative = p-act.xy;
            float a = length(relative);
            float falloff = 1.0-smoothstep(.0,1.11,r);
            float2 offset;
            if (drag.w<.5) {
                offset = relative*(.27/max(.09,a*a+.08));
            } else if (drag.w<1.5) {
                float phase = 19.0*a-4.3*time;
                offset = relative/max(.14,a)*(.14*sin(phase)+.19*impulse(p,act));
            } else {
                float spin = (2.4+.7*sin(.86*time))*exp(-1.32*a*a);
                offset = rotate2(relative,spin)-relative;
            }
            // Project the displaced portal point back through the actual camera
            // intrinsics. The distortion stays attached when viewing from a side.
            float3 aim = float3((p+falloff*offset)*u.effects.z,0)-eye;
            float3 rx = u.rays[0].xyz;
            float3 ry = u.rays[1].xyz;
            float3 rz = u.rays[2].xyz;
            float den = dot(aim,cross(rx,ry));
            if (abs(den)<.00001) return float4(camera,1);
            float2 target = float2(dot(aim,cross(ry,rz)),dot(aim,cross(rz,rx)))/den;
            bend = .5*(target-in.ndc);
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
    o.xy /= clamp(u.extra.w,.65,1.6);
    float3 col;
    if (world==0) col = infinityHall(o,v,time,quality,act,drag);
    else if (world==1) col = cosmos(o,v,time,quality,act,drag);
    else if (world==2) col = abyss(o,v,time,quality,act,drag);
    else if (world==3) col = prism(o,v,time,quality,act,drag);
    else col = bloom(o,v,time,quality,act,drag,clamp(int(u.extra.x),0,12),marks);
    if (mode==0) col *= 1.0-.23*dot(in.ndc,in.ndc);
    float3 rgb = mix(camera,tone(col),mask)+rim;
    return float4(rgb + (hash21(in.position.xy)-.5)/255.0,1);
}
