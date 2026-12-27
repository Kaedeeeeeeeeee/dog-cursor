#include <metal_stdlib>
using namespace metal;

struct Camera {
    float4 lens;       // viewport, model-to-pixel scale, camera distance
    float4 anchor;     // centre in pixels, sine and cosine of elevation
    float4 focus;      // focus in model space, background mode
    float4 facing;     // cosine and sine of bearing, blink, compact
    float4 eyes;       // horizontal and vertical focus, strand stride, segments
    float4 cursor;     // x, y, active, pulse
    float4 paws[4];
    float4 root;       // torso and resting contact
    float4 path;
    float4 expression; // neutral skull origin and cheek pull
    float4 ball;       // camera-aligned world centre and radius
    float4 play;       // spin, impact, mouth contact, jaw
    float4 mark;       // ground x/z, active, highlight
    float4 cursorPass;
    float4 snout;
    float4 guide[13];
};
struct Site { float4 p, n, color, uv; };
struct Strand { float4 p, n, color, end, bend; };
typedef constant float4x4* Bones;
enum Finish { Coat, Eye, Lid, Nose, Lip, Ribbon, Silver, Hole, Stitch, Nail, Eyelid };
constant float3 key = float3(-0.492,0.691,0.529);
constant float3 side = float3(0.732,0,0.681);
constant float3 sky = float3(-0.471,0.723,0.506);

float sq(float x) { return x*x; }
float norm2(float2 v) { return dot(v,v); }
float ramp(float a, float b, float x) {
    float t = saturate((x-a)/(b-a));
    return t*t*(3-2*t);
}
float hash(float2 p) {
    float3 v = fract(p.xyx*float3(0.1031,0.1030,0.0973));
    v += dot(v,v.yzx+33.33);
    return fract((v.x+v.y)*v.z);
}
float2 rotate(float2 p, float2 cs) { return float2(dot(p,float2(cs.x,-cs.y)), dot(p,cs.yx)); }
float3 world(float3 p, constant Camera& u) {
    p.xz = rotate(p.xz,u.facing.xy);
    return p;
}
float3 viewSpace(float3 p, constant Camera& u) {
    p.yz = rotate(p.yz,u.anchor.wz);
    return p;
}
float3 toEye(float3 p, constant Camera& u) {
    return normalize(world(u.focus.xyz,u) + float3(0,u.anchor.zw)*u.lens.w - p);
}
float4 project(float3 p, constant Camera& u) {
    float3 d = viewSpace(p-world(u.focus.xyz,u),u);
    bool parallel = u.lens.w>=4096;
    float w = parallel ? 1 : max(0.22,1-d.z/u.lens.w);
    float2 xy = (u.anchor.xy*w + d.xy * float2(1,-1)*u.lens.z)/u.lens.xy;
    return float4((2*xy-w)*float2(1,-1), saturate(0.48-d.z*(parallel ? 0.001:0.097))*w, w);
}
float4 sun(float3 p) {
    p.y -= 1.49;
    return float4(dot(p,side)*0.31, dot(p,sky)*0.31, 0.5-dot(p,key)*0.125,1);
}
float4x4 skin(float a, float b, float k, Bones bones) {
    return bones[uint(a)]*(1-k) + bones[uint(b)]*k;
}
// Bind-space deformation of the smile line, cheek pads and attached hairs.
// Apply before skinning in all three passes, including the shadow caster.
float3 expression(float3 point, float bone, constant Camera& u) {
#if DOUDOU
    if (bone==1 && (u.expression.w>0 || u.play.w>0)) {
        float3 p = point-u.expression.xyz;
        float z = abs(p.z);
        float upper = ramp(0.261,0.48,p.x);
        float mouth = ramp(0.052,0.175,z)*ramp(0.332,0.239,z)*upper;
        float corner = mouth*ramp(0.182,0.055,abs(p.y+0.423));
        float pad = ramp(0.308,0.159,abs(p.y+0.29))*ramp(0.211,0.367,p.x)
                    *ramp(0.081,0.253,z)*ramp(-0.079,-0.174,p.y);
        float3 pull = float3(-0.023*corner,0.041*corner+0.015*pad,
                             sign(p.z)*(0.011*corner+0.009*pad));
        point += pull*u.expression.w;
        if (u.play.w>0) {
            float hinge = ramp(0.28,0.736,p.x);
            float jaw = ramp(-0.448,-0.513,p.y)*hinge*u.play.w;
            point.y -= 0.227*jaw;
            point.x += (0.064+0.042*ramp(0.096,0,z))*jaw;
            point.z += 0.011*sign(p.z)*jaw;
        }
    }
#endif
    return point;
}
vertex float4 depthPass(uint id [[vertex_id]], device const Site* shape [[buffer(0)]],
                        constant Camera& u [[buffer(1)]], Bones bones [[buffer(2)]]) {
    Site s = shape[id];
    s.p.xyz = expression(s.p.xyz,s.p.w,u);
    if (uint(s.uv.w)==Eyelid) return float4(2,2,2,1);
    float3 p = (skin(s.p.w,s.n.w,s.color.w,bones)*float4(s.p.xyz,1)).xyz;
    return sun(world(p,u));
}

float visibility(float3 p, float3 n, depth2d<float> shadow) {
    constexpr sampler smp(coord::normalized, address::clamp_to_edge,filter::linear,compare_func::less_equal);
    float4 coord = sun(p+n*0.008);
    float2 uv = coord.xy*float2(0.5,-0.5) + 0.5;
    float k = coord.z - 0.00075;
    float amount = 0;
    for (int i=-1; i<=1; i++)
        for (int j=-1; j<=1; j++)
            amount += shadow.sample_compare(smp,uv+float2(i,j)*0.00147,k);
    return amount/9.0;
}

// Distance inside the upper or lower eyelid, in aperture coordinates.
// The upper lid descends farther than the lower lid rises.
float foldEdge(float2 uv, float blink) {
    float width = saturate(1-uv.x*uv.x);
    float meeting = (-0.159+0.057*uv.x)*width;
    return abs(uv.y-meeting*blink) - (1-blink)*sqrt(width);
}

struct VertexOut {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float3 color;
    float4 uv;
};

vertex VertexOut surface(uint id [[vertex_id]], device const Site* shape [[buffer(0)]],
                         constant Camera& u [[buffer(1)]], Bones bones [[buffer(2)]]) {
    Site s = shape[id];
    s.p.xyz = expression(s.p.xyz,s.p.w,u);
    uint finish = uint(s.uv.w);
#if DOUDOU
    // At pointer scale the webbing is just over one pixel high. Extend the
    // two edges along its actual local up axis, leaving the dog unchanged.
    if (u.facing.w>0.5 && finish==Ribbon) {
        float3 up=float3(0.47325,0.88093,0);
        if (u.lens.w>=4096) {
            float3 radius=s.p.xyz-float3(0.889,1.792,0);
            s.p.xyz+=up*s.uv.y*0.831+normalize(radius-up*dot(radius,up))*0.019;
        } else {
            s.p.xyz+=up*s.uv.y*0.392;
        }
    }
#endif
    if (finish == Eyelid) {
        float edge = foldEdge(s.uv.xy,u.facing.z);
        float roll = 0.0038*ramp(0.26,0.021,abs(edge-0.086));
        s.p.xyz += s.n.xyz*roll;
    }
    float4x4 rig = skin(s.p.w,s.n.w,s.color.w,bones);
    float3 p = world((rig*float4(s.p.xyz,1)).xyz,u);
    p.y = max(0.001f,p.y);
    float3 n = normalize(world((rig*float4(s.n.xyz,0)).xyz,u));
    return {project(p,u),p,n,s.color.xyz,s.uv};
}

float3 dogEye(float3 uv, float3 view, float3 n, float shade, constant Camera& u) {
    float2 disc = float2(-uv.x*uv.z,uv.y);
#if DOUDOU
    // A dark, dilated iris under a wet cornea. A narrow crescent of the
    // sclera shows only when his eyes turn ahead of his muzzle.
    float look = abs(u.eyes.x);
    float2 eye = disc + float2(u.eyes.x*0.401,-u.eyes.y*0.251);
    eye -= float2(uv.z*(0.196 - 0.153*look),-0.009);
    eye *= float2(0.925+0.075*look,0.836);
    float r = length(eye);
    float phi = atan2(eye.y,eye.x);
    float striation = 0.52+0.17*sin(93*phi+11*r)+0.142*cos(33*phi+6*r)
                    +0.132*sin(128*phi-3*r)+0.116*hash(floor(eye*101));
    float3 iris = mix(float3(0.129,0.077,0.063),float3(0.331,0.199,0.119),striation);
    float reach = ramp(0.443,-0.434,eye.y);
    iris *= 0.466+0.494*reach;
    float3 pupil = float3(0.025,0.019,0.023);
    float3 col = mix(pupil,iris,ramp(0.516,0.672,r)*ramp(1.036,0.824,r));
    float3 sclera = mix(float3(0.421,0.294,0.246),float3(0.801,0.722,0.667),
                        ramp(0.838,0.169,abs(disc.y)));
    col = mix(col,sclera,ramp(1.017,1.102,r));
    col *= (0.813+0.187*shade)*ramp(1.058,0.796,length(disc));
    // Several soft, off-axis reflections keep the pupil readable as the
    // camera orbits. The tiny bright point moves with the curved eye.
    float2 glass = disc + 0.23*n.xy - 0.24*view.xy;
    glass.y += 0.077*uv.z + 0.186*glass.x*glass.x;
    float cap = ramp(-0.486,0.672,glass.y)*ramp(1.29,0.384,length(glass));
    col += float3(0.085,0.092,0.101)*cap;
    float2 a = glass-float2(-0.308,0.366);
    a.x -= 0.31*a.y;
    float2 b = glass-float2(0.359,0.113);
    float window = ramp(0.369,0.054,length(a*float2(0.686,1.0)));
    float veil = ramp(0.51,0.174,length(b*float2(1,0.759)));
    float seam = ramp(0.192,0.015,abs(a.x+0.593*a.y+0.045));
    col += float3(0.237,0.268,0.298)*(window*(0.477+0.422*seam)+veil*0.147);
    float keyLight = ramp(0.112+0.291*u.facing.w,0.059,length(a+float2(0.052,-0.031)));
    float pin = ramp(0.056,0.018,length(a-float2(0.198,0.038)));
    float low = ramp(0.122,0.039,length(glass-float2(-0.347,-0.403)));
    col += (0.653+0.199*shade+0.218*uv.z)*(keyLight+pin*0.512);
    col += float3(0.193,0.175,0.154)*(low*0.679 + veil*0.418);
    float2 glint = glass - float2(0.183,-0.451);
    float reflection = ramp(0.28,0.034,length(glint*float2(0.768,1.435)));
    float softbox = ramp(0.129,0.014,max(abs(glint.x-0.036),abs(glint.y-0.127)));
    col += float3(0.238,0.243,0.229)*(0.311*reflection + 0.352*softbox)*reach;
    float gleam = ramp(0.095,0.014,abs(length(disc+float2(0.131,0.039))-0.728));
    col += float3(0.108,0.098,0.089)*gleam*ramp(-0.032,-0.689,disc.y);
    col += 0.019*hash(floor(disc*71))*ramp(-0.316,0.826,disc.y);
    float cover = foldEdge(uv.xy,u.facing.z);
    return col*(1-0.587*ramp(-0.326,0,cover));
#else
    float2 gaze = float2(-u.eyes.x*0.302,u.eyes.y*0.193);
    float2 v = disc - gaze + float2(uv.z*(-0.315+0.266*abs(u.eyes.x)),0.038);
    v *= 0.861 + 0.124*abs(u.eyes.x);
    float r = length(v);
    float phi = atan2(v.y,v.x);
    float fiber = (0.55 + 0.145*cos(105*phi + 7*r) + 0.124*sin(59*phi + 5*r)
                      + 0.18*sin(137*phi - 3*r) + 0.16*hash(floor(v*127)));
    float3 dark = float3(0.020,0.013,0.018);
    float3 brown = mix(float3(0.133,0.071,0.058),float3(0.322,0.166,0.128),fiber);
    brown *= 0.672 + 0.466*ramp(0.09,-0.76,v.y);
    float3 iris = mix(dark,brown,ramp(0.483,0.583,r)*ramp(0.984,0.751,r));
    float3 sclera = mix(float3(0.526,0.334,0.298),float3(0.853,0.762,0.707),
                        ramp(0.95,0.23,abs(disc.y)));
    float veins = 0.018*(1+sin(66*phi+sin(21*v.y)))*ramp(0.05,0.86,abs(disc.x));
    sclera -= float3(0.0,0.86,0.6)*veins;
    float3 col = mix(iris,sclera,ramp(0.972,1.019,r));
    col *= (0.731+0.269*shade)*ramp(1.097,0.788,length(disc));
    // The retina follows the target, the corneal highlights follow the room.
    float2 glass = disc + 0.12*float2(n.x,n.y) - 0.13*view.xy;
    glass.y += 0.034*uv.z + 0.11*glass.x*glass.x;
    glass.x *= 1.0-0.17*glass.y*glass.y;
    float dome = ramp(-0.34,0.65,glass.y)*ramp(1.08,0.42,length(glass));
    col += float3(0.143,0.163,0.195)*dome;
    float2 a = glass - float2(-0.231,0.296);
    a.x -= 0.095*a.y;
    float window = ramp(0.149,0.091,max(abs(a.x)*0.74,abs(a.y)));
    float muntin = ramp(0.009,0.027,min(abs(a.x+0.042),abs(a.y+0.02)));
    float strip = ramp(0.036,0.009,abs(glass.y-0.143+0.138*glass.x+0.259*glass.x*glass.x))*ramp(0.699,0.20,abs(glass.x));
    col += float3(0.246,0.316,0.364)*(window*(0.384+0.616*muntin) + strip*0.172);
    float main = ramp(0.107,0.056,length(a-float2(-0.094,0.049)));
    float small = ramp(0.063,0.019,length(glass-float2(0.104,0.276)));
    float room = ramp(0.38,0.79,abs(glass.x))*ramp(0.081,0.67,glass.y);
    float windowEdge = ramp(0.073,0.032,abs(glass.x+0.43))*ramp(0.21,0.041,abs(glass.y-0.17));
    float pane = ramp(0.55,0.15,length(glass-float2(0.492,0.501)));
    col += float3(0.212,0.229,0.248)*(pane*0.524+room*0.604+windowEdge*0.933);
    col += float3(1,1,1)*(main+0.666*small)*(0.768+0.106*uv.z+0.193*shade);
    float glint = ramp(0.111,0.033,length(glass-float2(-0.467,-0.431)));
    col += float3(0.185,0.145,0.122)*(glint+0.083*ramp(0.09,-0.67,glass.y));
    col += 0.03*hash(floor(disc*65))*smoothstep(-0.35,0.83,disc.y);
    col += float3(0.089,0.081,0.075)*ramp(0.79,0.989,length(disc))*ramp(-0.16,-0.77,disc.y);
    float cover = foldEdge(uv.xy,u.facing.z);
    return col * (1-0.514*ramp(-0.237,0,cover)*ramp(0,0.25,u.facing.z));
#endif
}
float3 chrome(float3 n, float3 view) {
    float3 r = reflect(-view,n);
    float strip = ramp(0.22,0.035,abs(r.y + 0.265));
    float upper = ramp(0.18,0.29,r.y);
    float band = ramp(0.256,0.04,abs(r.x-0.39));
    float lum = 0.118 + 0.72*upper + 0.696*strip + 0.347*band;
    lum += 0.33*powr(saturate(dot(n,normalize(view+key))),46.0);
    return float3(1.05,1.039,1.015)*lum;
}
float3 illuminate(float3 base, float3 n, float3 eye, float shade, float height) {
    float diffuse = saturate(0.44+0.56*dot(n,key))*(0.43+0.57*shade);
    float skylight = saturate(n.y*0.52+0.48);
    float3 fill = float3(0.527,0.498,0.476) + float3(0.140,0.148,0.169)*skylight;
    float3 bounce = float3(0.103,0.088,0.071)*saturate(-n.y);
    float3 light = fill + bounce + float3(0.457,0.445,0.401)*diffuse;
    return base * light * (0.58+0.42*ramp(0,0.154,height));
}
float3 furLight(float3 base,float3 n,float3 hair,float3 view,float shade,float height,float spark) {
    float3 basic = illuminate(base,n,view,shade,height);
    float facing = saturate(dot(view,n));
    float rim = saturate(0.66*dot(n,float3(0.59,0.45,-0.66))+0.34);
    float tube = powr(1-saturate(abs(dot(hair,normalize(view+key))-0.12)),4.7);
    float sideLight = (0.14 + 0.86*shade)*ramp(-0.28,0.64,dot(n,key));
    float sheen = (0.012 + tube*0.171)*sideLight*(0.40+1.136*spark);
    float edge = powr(1-facing,2.18)*(0.028+0.114*rim);
    float3 fill = float3(0.93,0.967,1.0)*(sheen+edge+0.038*rim*rim);
#if DOUDOU
    float velvet = ramp(0.495,0.193,dot(base,float3(0.33)));
    float soft = (0.027+0.043*rim+0.017*shade)*(0.341+0.659*spark);
    fill = mix(fill,fill*0.782 + float3(0.91,0.949,1.038)*soft,velvet);
#endif
    return basic+fill;
}

// A soft grazing light keeps black fur legible against a dark desktop.
// No need to capture or sample the content behind the transparent panel.
float3 desktopRim(float3 n,float3 eye,constant Camera& u) {
    if (u.cursorPass.w<=0) return 0;
    float rim = powr(saturate(1-abs(dot(n,eye))),2.1);
    return float3(0.32,0.355,0.39)*rim;
}

// Contact between the close-fitting muzzle and the felt. Keep this
// local to the physical sphere, including on the enlarged compact view.
float gripShade(float3 p,constant Camera& u) {
    if (u.play.w<=0 || u.ball.w<=0) return 1;
    float gap=length(p-u.ball.xyz)-min(0.177f,u.ball.w);
    return 1-0.42*u.play.w*ramp(0.107,-0.006,gap);
}
fragment float4 finish(VertexOut s [[stage_in]], constant Camera& u [[buffer(1)]],
                       depth2d<float> shadow [[texture(0)]]) {
    float3 n = normalize(s.normal);
    float3 eye = toEye(s.world,u);
    if (dot(n,eye)<0) n=-n;
    float3 base=s.color;
    float3 uv=s.uv.xyz;
    float shade = visibility(s.world,n,shadow);
    float3 col = illuminate(base,n,eye,shade,s.world.y);
    float spec = saturate(dot(n,normalize(eye+key)));
    switch (int(s.uv.w+0.5)) {
        case Coat: {
            col = furLight(base,n,float3(-0.4,-0.75,0.41),eye,shade,s.world.y,0.10);
            break;
        }
        case Eye: col=dogEye(uv,eye,n,shade,u); break;
        case Lid: {
            col += 0.105*powr(spec,13.0)*shade*(1-u.facing.z);
            float rumple = 0.006*cos(21*uv.x+9*uv.y);
            col += float3(0.598,0.544,0.521)*ramp(0.071,0.009,abs(length(uv.xy)-1.038+rumple))*
                   ramp(0.114,-0.85,uv.y)*(0.21+0.79*shade)*ramp(-1.0,0.54,uv.x)*(1-u.facing.z);
#if DOUDOU
            col *= 0.67;
#endif
            col = mix(col,float3(0.108,0.093,0.087)*(0.63+0.53*shade),ramp(0.23,0.80,u.facing.z));
            break;
        }
        case Eyelid: {
            float edge = foldEdge(uv.xy,u.facing.z);
            if (u.facing.z<0.003 || edge < -0.013) discard_fragment();
            float upper = ramp(-0.19,-0.05,uv.y);
            float sweep = uv.y + 0.19*uv.x*uv.x - 0.085*uv.x;
            float grain = hash(floor(float2(uv.x*13,47*sweep)));
            col *= (0.846 + 0.352*grain)*(0.923+0.138*upper);
            col += float3(0.075,0.074,0.081)*powr(spec,4.0)*shade;
            col += float3(0.019,0.018,0.016)*ramp(0.334,0.066,abs(edge-0.184));
            col *= 0.22+0.78*ramp(0.014,0.106,edge);
            col += (1-upper)*ramp(0.061,0.012,abs(edge-0.115))*float3(0.048,0.039,0.037);
            break;
        }
        case Nose: {
            float pores = hash(floor(uv.xy*325));
            col *= 0.84+0.31*pores;
            col += (1-uv.z)*shade*(0.060+0.104*pores)*powr(spec,8.7);
            col += (1-uv.z)*0.12*powr(1-saturate(dot(n,eye)),2.4);
            break;
        }
        case Lip: col += 0.12*shade*powr(spec,33.0); break;
        case Ribbon: {
            float2 freq = uv.xy*float2(665,925);
            float attenuation = 1-ramp(1.93,4.81,max(fwidth(freq).x,fwidth(freq).y));
            float weave = (sin(freq.x+1.53*sign(cos(freq.y*0.5)))*0.12+0.112*cos(freq.y));
            col = base * (0.64 + 0.46*shade*max(0.041f,0.38+0.62*dot(n,key)));
            col *= 1+weave*attenuation;
            col += shade*(0.036+0.043*weave)*powr(spec,5.0);
#if DOUDOU
            if (u.facing.w>0.5) col = mix(col,float3(1.0,0.124,0.127),0.817);
#endif
            break;
        }
        case Silver:
            col = chrome(n,eye)*(0.794+0.215*shade);
#if DOUDOU
            if (u.facing.w>0.5) col *= 0.717;
#endif
            break;
        case Hole: col=base; break;
        case Stitch: break;
        case Nail: col += shade*0.073*powr(spec,11.0); break;
    }
    return float4(saturate(col*gripShade(s.world,u)+desktopRim(n,eye,u)),1);
}

struct FiberOut {
    float4 position [[position]];
    half3 color;
    float3 world;
    half3 n;
    half3 tangent;
    half spark;
};
vertex FiberOut comb(uint id [[vertex_id]],uint instance [[instance_id]],
                     device const Strand* hair [[buffer(0)]],
                     constant Camera& u [[buffer(1)]], Bones bones [[buffer(2)]]) {
    Strand h = hair[instance*uint(u.eyes.z)];
    h.p.xyz = expression(h.p.xyz,h.p.w,u);
    float t = float(id>>1)/u.eyes.w;
    float weight = 1;
    if (h.bend.w<0) {
        // A negative glint stores the time at which the lid covers this root.
        float progress = u.facing.z + 1 + h.bend.w;
        weight = ramp(0.003,0.127,progress);
        t *= weight;
        h.bend.w = hash(h.p.xy*91)*0.58;
    }
    float4x4 bind = skin(h.p.w,h.n.w,h.color.w,bones);
    float3 offset = h.end.xyz*t + h.bend.xyz*(4*t*(1-t));
    float3 p = world((bind*float4(h.p.xyz+offset,1)).xyz,u);
    p.y = max(0.001f,p.y);
    float3 n = normalize(world((bind*float4(h.n.xyz,0)).xyz,u));
    float3 tangent = normalize(world((bind*float4(h.end.xyz+(4-8*t)*h.bend.xyz,0)).xyz,u));
    float3 view = toEye(p,u);
    float3 axis = cross(tangent,view);
    axis *= rsqrt(max(dot(axis,axis),0.000001f));
    // The compact desktop buffer already contains every twentieth strand.
    // Its storage stride is one, but its visual density is unchanged.
    float width = u.cursorPass.w>0 ? 1.4f : min(1.4f,1+0.084*u.eyes.z);
    float radius = max(h.end.w*width,0.271/u.lens.z);
    p += axis*radius*weight*(1-0.962*t)*((id&1) ? 1 : -1);
    float3 col = h.color.xyz*(0.812+0.222*t);
    return {project(p,u),half3(col),p,half3(n),half3(tangent),half(h.bend.w)};
}

fragment half4 fiber(FiberOut s [[stage_in]],constant Camera& u [[buffer(1)]],
                     depth2d<float> shadow [[texture(0)]]) {
    float3 n = float3(s.n);
    float3 view = toEye(s.world,u);
    float shade = visibility(s.world,n,shadow);
    float3 color=furLight(float3(s.color),n,float3(s.tangent),view,shade,s.world.y,s.spark);
    return half4(half3(saturate(color*gripShade(s.world,u)+desktopRim(n,view,u))),1);
}

// One continuous seam on the sphere. In the front view its two sides
// appear as opposing curved arcs. The same function shades NSCursor art.
float3 tennisColor(float3 n, float spin, float diameter, float2 xy, float shade) {
    float angle = -0.59+spin;
    float3 q = n;
    q.xy=rotate(q.xy,float2(cos(angle),sin(angle)));
    float tumble = 0.217*sin(spin+0.31);
    q.yz=rotate(q.yz,float2(cos(tumble),sin(tumble)));
    float seam=q.x*q.x-q.y*q.y-0.49*q.z;
    float3 slope=float3(2*q.x,-2*q.y,-0.49);
    float distance=abs(seam)/max(0.54,length(slope-q*dot(slope,q)));
    float seamWidth=clamp(3.14/diameter,0.061,0.161);
    float aa=0.91/diameter;
    float white=ramp(seamWidth+aa,seamWidth-aa,distance);
    float groove=ramp(seamWidth+0.067+aa,seamWidth-0.008,distance);
    float3 light=normalize(float3(-0.45,0.63,0.67));
    float d=saturate(0.36+0.643*dot(n,light));
    float3 col=mix(float3(0.122,0.481,0.081),float3(0.621,0.934,0.076),d);
    float rim=powr(1-saturate(n.z),2.23);
    float fiber=hash(floor(xy)*0.949)-0.5;
    float nap=hash(floor(q.xy*float2(105,78)+q.z*31))-0.5;
    col += float3(0.174,0.098,0.056)*ramp(0.742,1,d);
    col *= 1.0-0.22*groove;
    col = mix(col,mix(float3(0.83,0.904,0.683),float3(1),d),white);
    col += (0.081*fiber+0.088*nap)*ramp(9,54,diameter)*(1-0.39*white);
    col += rim*float3(0.079,0.075,0.066);
    return saturate(col*shade);
}
float4 cursorArt(float2 xy,constant Camera& u) {
    float radius=u.lens.x*u.cursorPass.z;
    float2 uv=(xy-u.lens.xy*0.5)/radius;
    float r=length(uv);
    float aa=0.78/radius;
    float3 n=float3(uv.x,-uv.y,sqrt(saturate(1-r*r)));
    float3 lime=tennisColor(n,0,2*radius,xy,1.0);
    float core=ramp(1+aa,1-aa,r);
    float edge=ramp(1.065+aa,1.065-aa,r);
    float shadow=0.281*ramp(1.176,0.91,length(uv-float2(0.012,0.081)));
    float3 c=mix(float3(0.093,0.261,0.048),lime,core);
    if (u.cursorPass.x>1.5) {
        // A small hollow target while the physical ball is away. Keep the
        // exact same hot spot so release never changes the click coordinate.
        float band=ramp(0.145+aa,0.145-aa,abs(r-0.737));
        float dot=ramp(0.129+aa,0.129-aa,r);
        edge=max(band,dot);
        float white=ramp(0.075+aa,0.075-aa,abs(r-0.759));
        c=mix(float3(0.123,0.382,0.064),float3(0.927,1,0.776),white);
        shadow*=band;
    }
    float a=edge+(1-edge)*shadow;
    return float4(c*edge+float3(0.082,0.122,0.035)*(1-edge)*shadow,a);
}

constant float2 corner[6]={float2(0,0),float2(1,0),float2(0,1),float2(1,0),float2(0,1),float2(1,1)};
struct BallVertex {
    float4 position [[position]];
    float3 n;
    float3 p;
};
vertex BallVertex tennis(uint id [[vertex_id]],constant Camera& u [[buffer(1)]]) {
    uint strip=id/6;
    float2 cell=float2(strip%56,strip/56)+corner[id%6];
    float2 uv=cell/float2(56,36);
    float a=uv.x*6.2831853;
    float b=(uv.y-0.5)*3.14159265;
    float3 n=float3(cos(a)*cos(b),sin(b),sin(a)*cos(b));
    float3 center=u.ball.xyz;
    // A compact demonstration enlarges the felt for legibility while keeping
    // its bottom on the floor. Never float the actual catch above his lips.
    center.y=max(center.y,u.ball.w);
    float3 p=center+u.ball.w*n;
    return {project(p,u),n,p};
}
fragment float4 felt(BallVertex in [[stage_in]],constant Camera& u [[buffer(1)]],
                     depth2d<float> shadow [[texture(0)]]) {
    float3 n=normalize(in.n);
    float3 viewNormal=viewSpace(n,u);
    float shade=0.843+0.157*visibility(in.p,n,shadow);
    // The seam travels with the sphere, the contact shadows turn with him.
    float back=-dot(n,u.snout.xyz);
    float lip=ramp(0.31,0.97,n.y+0.44*back)+0.48*ramp(0.61,1,-n.y+0.39*back);
    float bite=min(0.51,0.348*lip+0.237*ramp(0.13,0.61,back));
    shade*=1-u.play.z*bite;
    return float4(tennisColor(viewNormal,u.play.x,2*u.ball.w*u.lens.z,in.position.xy,shade),1);
}

struct Dart {float4 position [[position]]; float2 uv;};
vertex Dart guidePoint(uint id [[vertex_id]],uint index [[instance_id]],constant Camera& u [[buffer(1)]]) {
    float2 uv=corner[id]*2-1;
    float4 p=project(u.guide[index].xyz,u);
    p.xy+=uv*max(1.53,u.lens.z*(0.030+0.007*float(index)/13.0))*2/u.lens.xy*p.w;
    return {p,uv};
}
fragment float4 trail(Dart in [[stage_in]]) {
    float r=length(in.uv);
    if (r>0.985) discard_fragment();
    return float4(mix(float3(0.301,0.532,0.173),float3(1,1,0.936),ramp(0.68,0.93,r)),1);
}

float2 projectXY(float3 p,constant Camera& u) {
    float4 q=project(p,u);
    return (float2(1,-1)*q.xy/q.w+1)*u.lens.xy*0.5;
}
float3 courtMarks(float3 base,float2 xy,constant Camera& u) {
    float k=u.lens.z;
    float r=u.ball.w;
    float3 ball=u.ball.xyz;
    float2 down=projectXY(float3(ball.x,0,ball.z),u);
    float sky=max(0.0,ball.y-r);
    float width=r*(1.13+0.37*sky);
    float2 d=(xy-down)/k-float2(0.028,-0.018)*(1+sky);
    float occlusion=exp(-norm2(d/(float2(width,width*0.348))));
    base*=1.0-occlusion*(0.346*exp(-1.374*sky))*float3(0.97,0.861,1);
    float pulse=u.play.y;
    if (pulse>0 || u.mark.z>0) {
        float2 spot = u.mark.z>0 ? projectXY(float3(u.mark.x,0,u.mark.y),u) : down;
        float2 delta=(xy-spot)/float2(1,0.362);
        float range=length(delta);
        float radius=k*max(r*1.281,r*(1.30+1.63*(1-pulse)));
        if (u.mark.z>0) radius=max(0.289*k,1.58*r*k);
        float pen=max(0.81,0.011*k);
        float edge=ramp(pen+1,pen-0.43,abs(range-radius));
        float rim=ramp(pen+1,pen-0.43,abs(range-radius-2.27*pen));
        float alpha=u.mark.z>0 ? 0.921:0.931*pulse;
        base=mix(base,float3(1,1,0.927),rim*alpha);
        base=mix(base,float3(0.348,0.593,0.136),edge*alpha);
    }
    if (u.mark.w>0) {
        float fade=u.mark.w;
        float2 origin=projectXY(float3(ball.x,max(r,ball.y),ball.z),u);
        float sz=max(r*k,5.f);
        float2 d=(xy-origin)/sz;
        float strength=0;
        for (int j=-1;j<=1;j++) {
            float angle=0.697*j;
            float2 ray=float2(sin(angle),-cos(angle));
            float t=clamp(dot(d,ray),1.31+0.675*(1-fade),2.001+0.245*(1-fade));
            strength=max(strength,ramp(0.083+1/sz,0.083-1/sz,length(d-ray*t)));
        }
        base=mix(base,float3(0.436,0.682,0.097),strength*fade);
    }
    return base;
}

vertex float4 backdrop(uint v [[vertex_id]]) {
    return float4(2.0*float2((v<<1)&2,v&2)-1,0.9999,1);
}
constant float2 cursorShape[7] = {float2(0,0),float2(0.773,0.519),float2(0.444,0.565),
                                    float2(0.619,0.886),float2(0.43,0.982),float2(0.252,0.658),
                                    float2(0.018,0.905)};
float pointer(float2 p) {
    float d=3,sign=1;
    for(int i=0,j=6;i<7;j=i++) {
        float2 edge=cursorShape[j]-cursorShape[i],v=p-cursorShape[i];
        float2 w=v-edge*saturate(dot(v,edge)/norm2(edge));
        d=min(d,norm2(w));
        bool3 flip=bool3(p.y>=cursorShape[i].y,p.y<cursorShape[j].y,edge.x*v.y>edge.y*v.x);
        if (all(flip)||!any(flip)) sign=-sign;
    }
    return sign*sqrt(d)-0.028;
}
float2 screen(float3 p,constant Camera& u) {
    float4 projected = project(world(p,u),u);
    return (float2(1,-1)*projected.xy/projected.w + 1.0)*u.lens.xy*0.5;
}
fragment float4 stage(float4 coord [[position]],constant Camera& u [[buffer(1)]]) {
    float2 xy = coord.xy;
    if (u.cursorPass.x>0) return cursorArt(xy,u);
    float2 size = u.lens.xy;
    float2 uv = xy/size;
    float3 color = mix(float3(0.867,0.832,0.785),float3(0.989,0.973,0.945),
                       0.90*exp(-norm2((uv-float2(0.421,0.331))*float2(1.37,1.42))));
    color += float3(0.043,0.041,0.036)*ramp(0.491,0.947,uv.y);
    if (u.focus.w>0.5) {
        float2 edge = abs(uv-0.5)-0.289;
        float alpha = ramp(0.211,0.209,length(max(0.0f,edge)));
        color = mix(float3(1,0.839,0.608),float3(0.904,0.404,0.213),uv.y);
        return float4(color*alpha,alpha);
    }
    float k = u.lens.z;
    float2 ground = (xy-screen(float3(0),u))/k;
    // Subtle floor marks provide a world-locked reference while the stage
    // tracks the moving dog. Keep them away from the close portrait.
    if (u.path.z>0.5 && u.facing.w<0.5 && u.lens.w>12) {
        float2 cell=(ground/float2(1,u.anchor.z) + u.path.xy)/float2(1.42,1.87);
        float2 noise=float2(hash(floor(cell)),hash(floor(cell)+13.8));
        float2 offset=fract(cell)-0.25-0.5*noise;
        offset.x -= clamp(offset.x,-0.066f*noise.y,0.066f*noise.y);
        float amount = ramp(0.015+0.51/k,0.015-0.51/k,length(offset*float2(1,0.338)));
        float fade = ramp(-1.5,0.08,ground.y)*ramp(2.63,0.47,ground.y)*ramp(12,33,u.lens.w);
        color -= float3(0.074,0.086,0.089)*amount*fade;
    }
    if (u.root.w>0.5 || all(abs(ground)<float2(4.15,1.55))) {
        float2 q = rotate(ground/float2(1,max(0.119f,u.anchor.z)),u.facing.xy*float2(1,-1));
        float amount = 0.20*exp(-norm2((q-float2(0.11,0))/float2(1.38,0.612)));
        amount += 0.092*exp(-norm2((ground-float2(0.176,-0.065))/float2(1.56,0.256)));
        amount *= exp(-1.9*max(u.root.y-1.501,0.0f));
        if (u.root.w>0.5) {
            // Short lenses need a true ray / floor intersection for contact
            // shadows. A linear approximation lifts the hips and folded paws.
            float2 d = (xy-u.anchor.xy)/k;
            float3 camera = world(u.focus.xyz,u) + float3(0,u.anchor.zw)*u.lens.w;
            float3 ray = float3(d.x,-d.y*u.anchor.w,d.y*u.anchor.z) - float3(0,u.anchor.zw)*u.lens.w;
            float3 point = camera - ray*camera.y/min(-0.001f,ray.y);
            q = rotate(point.xz,u.facing.xy*float2(1,-1));
            if (u.root.w > 1.5) {
                float seated = saturate(3-u.root.w);
                amount += seated*0.545*exp(-norm2((q-float2(-0.559,0.014))/float2(0.623,0.679)));
                amount += seated*0.313*exp(-norm2((q-float2(-0.947,0.921))/float2(0.433,0.489)));
                amount += seated*0.342*exp(-norm2((q-float2(-0.475,1.134))/float2(0.62,0.276)));
            } else {
                amount += 0.427*exp(-norm2((q-float2(-0.037,0.103))/float2(1.46,0.599)));
                amount += 0.403*exp(-norm2((q-float2(-1.587,0.497))/float2(0.444,0.629)));
                amount += 0.354*exp(-norm2((q-float2(0.743,0.732))/float2(0.184,0.719)));
            }
        }
        for (int i=0;i<4;i++) {
            float2 d = (xy-screen(float3(u.paws[i].x,0,u.paws[i].z),u))/k;
            float2 r = rotate(d/float2(1,max(0.30f,u.anchor.z)),u.facing.xy*float2(1,-1));
            amount += (0.41*exp(-norm2(r/float2(0.214,0.14))) +
                       0.17*exp(-norm2(d/float2(0.268,0.077))))*exp(-u.paws[i].y*11);
        }
        if (u.cursorPass.w>0) {
            // Premultiplied contact shadows. Leave the actual desktop intact.
            float alpha = min(amount*0.71,0.51f);
            return float4(float3(0.099,0.064,0.042)*alpha,alpha);
        }
        color *= 1-min(amount,0.814f)*float3(0.642,0.699,0.732);
    }
    if (u.cursorPass.w>0) return float4(0);
    if (u.ball.w>0) color=courtMarks(color,xy,u);
    if (u.cursor.z>0) {
        float3 under = color;
        float scale = u.facing.w>0.5 ? k*1.23 : size.y*0.043;
        float2 p = (xy-u.cursor.xy)/scale;
        if (all(abs(p)<1.73)) {
            float pulse = u.cursor.w;
            float aa = 0.76/scale;
            float halo = ramp(0.04+aa,0.04-aa,abs(length(p)-(1.50-1.31*pulse)))*pulse;
            color=mix(color,float3(0.53,0.226,0.173),0.64*halo);
            float d=pointer(p);
            color=mix(color,float3(0.22,0.139,0.113),0.34*ramp(0.233,0.03,pointer(p-float2(0.017,0.073))));
            color=mix(color,float3(1),ramp(0.071+aa,0.071-aa,d));
            color=mix(color,mix(float3(0.933,0.22,0.148),float3(0.68,0.092,0.109),saturate(p.y)),ramp(aa,-aa,d));
            color=mix(under,color,u.cursor.z);
        }
    }
    return float4(color,1);
}


fragment float4 downsample(float4 point [[position]],texture2d<float> film [[texture(0)]]) {
    uint2 xy = uint2(point.xy)*2;
    return 0.25*(film.read(xy)+film.read(xy+uint2(0,1))+film.read(xy+uint2(1,0))+film.read(xy+1));
}
