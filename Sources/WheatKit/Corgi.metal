#include <metal_stdlib>
using namespace metal;

typedef constant float4* Rig;

vertex float4 studioQuad(uint id [[vertex_id]]) {
    return float4(float2((id << 1) & 2, id & 2)*2.0-1.0, 0, 1);
}

float sq(float x) { return x*x; }
float len2(float2 v) { return dot(v,v); }
float len2(float3 v) { return dot(v,v); }
float ss(float x, float a, float b) { float t = saturate((x-a)/(b-a)); return t*t*(3-2*t); }
float2 turn(float2 q, float2 cs) { return float2(dot(q,cs),dot(q, float2(-cs.y,cs.x))); }
float smin(float a, float b, float k) { float h = max(k-abs(a-b),0.0f); return min(a,b)-h*h*(0.25/k); }
float2 nearHit(float2 a, float b, float m) { return b<a.x ? float2(b,m) : a; }
float2 smoothHit(float2 a, float b, float m, float k) { return float2(smin(a.x,b,k), a.x<b?a.y:m); }
float egg(float3 p, float3 r) {
    float3 v = p/r;
    float k = length(v);
    return k*(k-1.0)/max(length(v/r),0.0001f);
}
float bone(float3 p,float3 a,float3 b,float r1,float r2) {
    float3 d = b-a;
    float l = saturate(dot(p-a,d)/dot(d,d));
    return length(p-a-l*d)-mix(r1,r2,l);
}
float cone(float3 p,float r0,float r1,float h) {
    float2 q = float2(length(p.xz),p.y);
    float b = (r0-r1)/h, a = sqrt(1.0-b*b);
    float k = dot(q,float2(-b,a));
    return k<0.0 ? length(q)-r0 : k>a*h ? length(q-float2(0,h))-r1 : dot(q,float2(a,b))-r0;
}
float3 headSpace(float3 p, Rig u) {
    p -= u[5].xyz;
    return float3(dot(p,u[6].xyz),dot(p,u[7].xyz),dot(p,u[8].xyz))/1.056;
}
float3 chestSpace(float3 p, Rig u) {
    p -= u[3].xyz;
    p.xy = turn(p.xy,u[4].xy);
    p.x /= u[4].z;
    p.y *= 1.0-u[3].w;
    return p;
}
float3 earSpace(float3 h, Rig u) {
    float2 motion = h.z>0 ? u[9].xy : u[9].zw;
    float3 e = float3(h.x+0.094,h.y-0.388,abs(h.z)-0.485);
    e.z -= (0.49+motion.y)*e.y;
    e.x += (0.162+motion.x)*e.y + 0.218*e.z;
    return e;
}
float3 tailSpace(float3 b, Rig u) {
    float3 t = float3(-b.x-1.265,b.y-0.205,b.z);
    t.xz = turn(t.xz,float2(cos(u[10].x),sin(u[10].x)));
    t.xy = turn(t.xy,float2(cos(u[10].y),sin(u[10].y)));
    t.y -= 0.39*t.x*t.x;
    return t;
}
float3 eyeSpace(float3 h, Rig u) {
    float3 q = float3(h.x-0.56,h.y-0.037,abs(h.z)-0.354);
    q.xz = turn(q.xz,float2(0.908,0.419));
    q.y -= 0.012*u[7].w;
    q.z -= (h.z>0?1.0:-1.0)*0.023*u[8].w;
    return q;
}
float3 pawSpace(float3 p, Rig u, int i) {
    int j = 13+4*i;
    float3 q = p-u[j+3].xyz-float3(0,0.128,0);
    q.xz = turn(q.xz,float2(u[j].w,u[j+1].w));
    q.xy = turn(q.xy,float2(u[j+2].w,u[j+3].w));
    return q;
}
float3 bibSpace(float3 b, Rig u) {
    float3 v = b-float3(0.802,0.21,0);
    v.xy = turn(v.xy,float2(0.858,-0.514));
    v.x -= 0.075;
    v.y += 0.016+0.11*ss(v.x,0.08,0.5)*ss(abs(v.z),0.39,0.03);
    return v;
}

enum Part {
    Coat, Face, Ear, Eye, Nose, Lip, Tongue, Tail, Scarf, Tag, Foot, Sock, Tuft
};

// Articulated implicit surfaces. The field is evaluated in moving bone spaces,
// so the same geometry works at every yaw, even looking directly at the rump.
float2 model(float3 p, Rig u) {
    float3 b = chestSpace(p,u);
    float3 q = b;
    q.x -= clamp(q.x,-0.745f,0.553f);
    q.y -= 0.017 - 0.05*sq(b.x);
    float width = 0.604+0.061*ss(b.x,-0.03,-0.875);
    float body = egg(q,float3(0.67,0.546,width));
    body = smin(body,egg(b+float3(0.795,-0.048,0),float3(0.693,0.591,0.665)),0.165);
    body = smin(body,egg(b-float3(0.672,0.067,0),float3(0.575,0.566,0.605)),0.195);
    float2 hit = float2(body,Coat);

    if (p.y<u[3].y+0.675) {
        for (int i=0;i<4;i++) {
            float4 bound = u[29+i];
            if (len2(p-bound.xyz)>sq(bound.w+0.135+max(0.0f,hit.x))) continue;
            int j = 13+4*i;
            bool front = i<2;
            float3 hip = u[j].xyz, joint = u[j+1].xyz, hock = u[j+2].xyz;
            float3 ankle = u[j+3].xyz+float3(-0.04,0.16,0);
            float leg = bone(p,hip,joint,front ? 0.239 : 0.309,front ? 0.185 : 0.24);
            leg = smin(leg,bone(p,joint,hock,front ? 0.178 : 0.218,0.148),0.07);
            leg = smin(leg,bone(p,hock,ankle,0.15,0.14),0.05);
            float3 t = pawSpace(p,u,i);
            float foot = egg(t-float3(0.03,0,0),float3(0.214,0.131,0.169));
            foot = max(foot, -p.y);
            leg = smin(leg,foot,0.061);
            hit = smoothHit(hit,leg,Foot,front ? 0.082 : 0.118);
        }
    }
    if (b.x < -0.68) {
        float3 t = tailSpace(b,u);
        float plume = bone(t,float3(-0.03,0,0),float3(0.41,0,0),0.13,0.199);
        plume = smin(plume,egg(t-float3(0.485,0,0),float3(0.219,0.168,0.173)),0.052);
        hit = smoothHit(hit,plume,Tail,0.052);
    }
    if (b.x>0.01 && b.y>-0.67) {
        float3 v = bibSpace(b,u);
        float2 ring = float2(length(v.xz*float2(1.10,1.0))-0.565, v.y*0.72);
        hit = nearHit(hit,length(ring)-0.082,Scarf);
        float3 tag = v - float3(0.598,-0.085,0.085*u[10].z);
        hit = nearHit(hit,egg(tag,float3(0.051,0.128,0.128)),Tag);
    }

    float3 h = headSpace(p,u);
    if (len2(h)<3.2) {
        float3 a = float3(h.xy,abs(h.z));
        float head = egg(h,float3(0.644,0.674,0.767));
        float cheek = egg(a-float3(0.154,-0.174,0.405),float3(0.472,0.386,0.411));
        head = smin(head,cheek,0.145);
        head = smin(head,egg(h-float3(0.335,-0.344,0),float3(0.408,0.308,0.515)),0.135);
        float jowl = egg(a-float3(0.565,-0.153,0.145),float3(0.294,0.179,0.235));
        head = smin(head,jowl,0.11);
        head = smin(head,egg(h-float3(0.707,-0.101,0),float3(0.172,0.142,0.189)),0.071);
        hit = nearHit(hit,head,Face);

        if (h.y>0.10) {
            float3 e = earSpace(h,u);
            float outer = cone(e*float3(1.78,1,1),0.363,0.113,0.639)*0.56;
            float inner = cone((e-float3(0.163,0.01,0))*float3(1.58,1,1),0.274,0.079,0.525)*0.63;
            outer = -smin(-outer,inner,0.045);
            hit = smoothHit(hit,outer,Ear,0.045);
        }
        if (a.x>0.1 && h.y<0.46) {
            float3 eye = eyeSpace(h,u);
            float k = u[5].w;
            eye.x -= 0.012*(1.0-k)+0.009;
            eye.y -= k*(0.65-60.0*eye.z*eye.z)*0.028;
            eye.yz /= 1.0+0.102*u[2].w;
            float eyeD = egg(eye,float3(mix(0.091f,0.079f,k),mix(0.132f,0.019f,k),0.116));
            hit = nearHit(hit,eyeD,Eye);
            float3 n = h-float3(0.849,-0.083,0);
            n.y -= 0.023*ss(abs(n.z),0.029,0.142);
            float nose = egg(n,float3(0.115,0.098,0.148)*(1+0.114*u[2].w));
            hit = nearHit(hit,nose,Nose);
            float smile = u[6].w;
            float3 mouth = h-float3(0.667,-0.293,0);
            mouth.y -= 0.112*sq(h.z/0.31);
            mouth.x += 0.081*sq(h.z/0.33);
            float lip = egg(mouth,float3(0.097+0.029*smile,0.052+0.133*smile,0.337));
            hit = nearHit(hit,lip,Lip);
            if (smile>0.08) {
                float3 tongue = h-float3(0.732+0.052*smile,-0.339-0.103*smile,0);
                tongue.xy = turn(tongue.xy,float2(0.941,0.338));
                tongue.x += 0.012*ss(abs(h.z),0.115,0.0)*ss(tongue.y,-0.11,0.06);
                float pink = egg(tongue,float3(0.074,0.047+0.084*smile,0.126));
                hit = nearHit(hit,pink,Tongue);
            }
        }
    }

    return hit;
}

float3 normAt(float3 p, Rig u) {
    const float2 e = float2(1,-1)*0.0018;
    return normalize(e.xyy*model(p+e.xyy,u).x + e.yyx*model(p+e.yyx,u).x +
                     e.yxy*model(p+e.yxy,u).x + e.xxx*model(p+e.xxx,u).x);
}
float3 localDir(float3 v, Rig u) { v.xz=turn(v.xz,u[1].zw); return v; }
float3 worldDir(float3 v, Rig u) { v.xz=turn(v.xz,u[1].zw*float2(1,-1)); return v; }

constant float3 butter = float3(1.0,0.977,0.91);
constant float3 caramel = float3(0.997,0.6,0.242);
constant float3 cinnamon = float3(0.824,0.307,0.079);
constant float3 cocoa = float3(0.164,0.085,0.084);
constant float3 ink = float3(0.142,0.094,0.102);
constant float3 mint = float3(0.061,0.688,0.639);

float3 paint(float3 p,float3 n,float3 view,int part,Rig u) {
    float3 b = chestSpace(p,u);
    float3 h = headSpace(p,u);
    float3 a = float3(h.xy,abs(h.z));
    float3 key = localDir(normalize(float3(-0.54,0.90,0.50)),u);
    float3 halfVector = normalize(key+view);
    float3 nw = worldDir(n,u);
    float facing = saturate(dot(n,view));
    float3 pigment = caramel;
    float gloss = 0.0;
    float blush = 0.0;
    float mirror = 0.0;
    float pupil = 0.0;
    float wink = u[5].w;
    float aa = max(0.003,0.74/u[0].z);
    switch (part) {
        case Coat: case Foot: {
            float d = b.y+0.352-0.023*sin(b.x*5.1)+0.017*sin(9.0*b.x)+0.18*ss(abs(b.z),0.38,0.62);
            float rump = length(float2((b.y+0.236)/0.393,(abs(b.z)-0.232)/0.322))-1.0;
            float peach = max(0.37*rump,b.x+1.036);
            float bib = 0.422-b.x+0.055*cos(5*b.z)+0.13*b.y + 0.019*sin(14*b.y);
            float white = smin(min(d,bib),peach,0.16);
            pigment = mix(caramel,cinnamon,0.75*ss(b.y,0.31,-0.47));
            pigment = mix(pigment,butter,ss(white,aa,-aa));
            if (part == Foot || p.y<0.64) {
                float nearest = 99.0;
                float3 toe = float3(0);
                float sock = 0.0;
                for(int i=0;i<4;i++) {
                    float3 r = pawSpace(p,u,i);
                    if (len2(r)<nearest) { nearest=len2(r); toe=r; sock=i<2?0.382:0.173; }
                }
                float base = toe.y-sock+0.022*sin(17*toe.z+3*toe.x);
                float footWhite = ss(base,aa,-aa);
                if (part==Foot && b.x<0.43) {
                    float3 pawBase = mix(caramel,cinnamon,0.737);
                    pigment = mix(pigment, mix(pawBase,butter,footWhite),ss(toe.y,0.445,0.267)*ss(b.y,-0.34,-0.545));
                }
                pigment = mix(pigment,butter,footWhite*ss(nearest,0.34,0.11));
                float nail = ss(abs(abs(toe.z)-0.055),0.016,0.001)*ss(toe.x,0.125,0.225)*ss(toe.y,-0.035,0.078)*ss(nearest,0.079,0.055);
                pigment *= 1.0-float3(0.11,0.18,0.24)*nail;
            }
            break;
        }
        case Face: {
            float blaze = 0.086 + 0.035*ss(h.y,0.31,0.50) + 0.124*ss(h.y,0.22,-0.144) -
                           0.207*ss(h.x,0.37,0.079);
            float side = a.y+0.183+0.019*cos(a.z*16.5)-0.079*ss(a.z,0.38,0.77);
            side += 0.395*ss(h.x,0.21,-0.31);
            float mask = smin(a.z-blaze,side,0.19);
            mask = smin(mask,0.692-a.x+0.07*a.z,0.086);
            float boundary = ss(mask,aa,-aa)*ss(h.x,-0.18,0.034);
            pigment = mix(caramel,cinnamon,0.47*ss(a.z,0.32,0.79)+0.12*ss(a.y,0.03,-0.165));
            pigment = mix(pigment,butter,boundary);
            float2 brow = float2((a.z-0.373)/0.103,(a.y-0.241+0.20*(a.z-0.373))/0.051);
            pigment = mix(pigment,float3(1.0,0.817,0.49),ss(length(brow),1.05,0.71)*ss(a.x,0.22,0.43));
            float2 cheek = float2((a.z-0.529)/0.125,(a.y+0.118)/0.073);
            blush = ss(dot(cheek,cheek),1.7,0.25)*ss(a.x,0.215,0.44);
            pigment = mix(pigment,float3(1.0,0.41,0.29),0.52*blush);
            float2 speck = float2(a.z-0.234,a.y+0.183);
            float dots = min(length(speck),min(length(speck+float2(0.041,0.03)),length(speck+float2(-0.039,0.034))));
            pigment = mix(pigment,float3(0.62,0.35,0.194),0.59*ss(dots,0.017,0.009)*ss(a.x,0.672,0.752));
            float smileLine = abs(a.y+0.296+0.027*sin((a.z-0.054)*15.5)-0.095*powr(a.z/0.34,3.2));
            float crease = ss(smileLine,0.021+aa,0.007)*ss(a.x,0.513,0.603)*ss(a.z,0.395,0.351);
            pigment = mix(pigment,cocoa,crease);
            break;
        }
        case Ear: {
            float3 e = earSpace(h,u);
            float inner = cone((e-float3(0.163,0.01,0))*float3(1.58,1,1),0.274,0.079,0.525)*0.63;
            float3 rose = mix(float3(0.99,0.367,0.369),float3(1,0.776,0.657),ss(e.y,-0.01,0.50));
            pigment = mix(caramel,cinnamon,0.71*ss(e.y,0.25,0.697));
            pigment = mix(pigment,rose,ss(inner,0.022,-0.004)*ss(e.x,-0.14,-0.051));
            break;
        }
        case Eye: {
            float3 d = eyeSpace(h,u);
            float ring = ss(d.y,0.02,-0.135)*(1-wink);
            pigment = mix(float3(0.094,0.056,0.068),float3(0.386,0.18,0.074),ring);
            mirror = (1.0-wink)*ss(nw.y,0.09,0.79)*0.15;
            float3 eye = float3(0.592,0.041,copysign(0.364,h.z));
            float3 offset = (h-eye);
            float3 screen = worldDir(offset.x*u[6].xyz+offset.y*u[7].xyz+offset.z*u[8].xyz,u);
            float2 xy = float2(screen.x,screen.y*u[2].y-screen.z*u[2].x);
            float white = ss(length(xy-float2(-0.028,0.037)),0.038+aa,0.034-aa);
            float glint = ss(length(xy-float2(0.043,-0.036)),0.017+aa,0.013-aa);
            pupil = max(white,glint*0.96)*ss(wink,0.68,0.10);
            break;
        }
        case Nose: {
            pigment = ink;
            float2 nostril = float2((a.z-0.078)/0.031,(a.y+0.107)/0.018);
            pigment *= 1-0.62*ss(length(nostril),1.16,0.47)*ss(a.x,0.881,0.935);
            gloss = 0.145;
            break;
        }
        case Lip: pigment = float3(0.249,0.086,0.104); break;
        case Tongue:
            pigment = mix(float3(0.842,0.192,0.24),float3(1.0,0.466,0.526),ss(h.y,-0.31,-0.578));
            pigment *= 1-0.166*ss(a.z,0.014,0.0)*ss(a.y,-0.531,-0.412);
            gloss = 0.061;
            break;
        case Tail: {
            float3 t = tailSpace(b,u);
            float edge = t.x-0.398+0.018*sin(t.z*29+t.y*15)+0.025*sin(23*t.y);
            pigment = mix(caramel,butter,ss(edge,-aa,aa));
            break;
        }
        case Scarf: {
            float3 v = bibSpace(b,u);
            pigment = mix(mint,mint*0.70,ss(v.y,0.067,0.104));
            break;
        }
        case Tag: {
            float3 v = bibSpace(b,u)-float3(0.598,-0.085,0.085*u[10].z);
            float2 q = v.yz;
            float2 digits = float2(q.x,abs(q.y));
            float paw = min(length(float2(q.x+0.024,q.y*0.85))-0.031,
                            min(length(digits-float2(0.019,0.048))-0.015,length(digits-float2(0.047,0.018))-0.016));
            float stamp = max(ss(paw,aa,-aa),ss(abs(length(q)-0.096),0.008,0.002));
            pigment = mix(float3(1,0.755,0.196),float3(0.778,0.366,0.075),stamp);
            gloss=0.235; break;
        }
        default: break;
    }

    // Soft contact occlusion, warm bounce light and a narrow peach velvet rim.
    float ao = 0;
    for (int i=0;i<3;i++) {
        float dist = i==0 ? 0.041 : i==1 ? 0.134 : 0.325;
        ao += saturate(1.0-model(p+n*dist,u).x / dist) * (i==0 ? 0.22 : i==1 ? 0.17 : 0.135);
    }
    float diffuse = saturate(0.52+0.48*dot(n,key));
    float contact = ss(p.y,0.28,0.0);
    float3 lit = float3(0.719,0.641,0.645) + float3(0.335,0.39,0.37)*diffuse;
    lit += float3(0.068,0.034,0.012)*ss(n.y,-0.36,-0.96);
    lit *= (1.0-float3(0.633,0.74,0.74)*ao)*(1.0-0.185*contact);
    float visibility = 1.0;
    for (int j = 1; j <= 4; j++) {
        float range = 0.07*j*j;
        float d = model(p + n*0.034 + range*key,u).x;
        visibility = min(visibility,ss(d/range,-0.31,0.52));
    }
    lit *= 1.0-float3(0.10,0.145,0.135)*(1-visibility)*ss(diffuse,0.20,0.58);
    float3 color = pigment * lit;
    float coatSoftness = ss(facing,0.62,0.02)*ss(n.y,0.81,-0.41);
    if (part==Coat || part==Foot || part==Face || part==Ear || part==Tail) {
        color *= 1.0 - float3(0.094,0.132,0.165)*coatSoftness;
    }
    float fluff = powr(1.0-facing,2.7)*ss(n.y,-0.64,0.28)*0.18;
    float rim = ss(dot(nw,normalize(float3(0.63,0.86,-0.57))),0.20,0.94)*0.172;
    if (part!=Eye && part!=Nose && part!=Lip) color += float3(1,0.80,0.49)*(fluff+rim);
    color += gloss*powr(saturate(dot(n,halfVector)),18.0);
    color += mirror;
    color *= 1.0-u[2].w*ss(facing,0.58,0.07)*float3(0.26,0.30,0.34);
    color = mix(color,float3(1),pupil);
    return saturate(color);
}

float floorOcclusion(float2 g,Rig u) {
    float2 q = turn(g,u[1].zw);
    float blur = 0.137*exp(-len2((q-float2(0.05,0))/float2(1.54,0.625)));
    float shape = 0.116*exp(-len2((q-float2(-0.23,0))/float2(1.01,0.378)));
    float paws=0;
    for (int i=0;i<4;i++) {
        float3 f = u[16+4*i].xyz;
        float2 d=q-f.xz;
        paws += (0.30*exp(-len2(d/float2(0.242,0.151)))+
                 0.23*exp(-len2(d/float2(0.368,0.268))))*exp(-f.y*14.0);
    }
    return min(0.725f,(blur+shape)*exp(-max(0.0f,u[3].y-1.146)*1.92)+paws);
}

// Small, widely spaced marks live in world space. They give locked paws a
// reference even while the demonstration camera follows the dog.
float2 hashCell(float2 q) {
    float3 r = fract(q.xyx*float3(0.1031,0.1117,0.11369));
    r += dot(r,r.zyx+32.37);
    return fract((r.xx+r.yz)*r.zy);
}
float3 studioFloor(float3 bg,float2 g,float2 uv,Rig u) {
    if (u[2].w>0.5 || u[4].w>0.5) return bg;
    float2 cell = (g+u[12].xy)/float2(1.34,1.49);
    float2 noise = hashCell(floor(cell)+float2(21.2,44.97));
    float2 q = fract(cell)-0.24-0.52*noise;
    float len = 0.023+noise.x*0.081;
    float2 offset = float2(q.x-clamp(q.x,-len,len),q.y*0.335);
    float aa = 0.48/u[0].z;
    float shape = ss(length(offset),0.010+aa,0.010-aa);
    float dotMark = ss(length((q+float2(len+0.055,0.0))*float2(1,0.335)),0.011+aa,0.011-aa);
    float fade = ss(uv.y,0.41,0.74)*ss(uv.y,1.1,0.82);
    float amount = max(shape,dotMark*ss(noise.y,0.53,0.74))*fade*(0.16+0.16*noise.y);
    return mix(bg,float3(0.765,0.632,0.465),amount);
}
constant float2 cursorPoints[7] = {float2(0,0),float2(0.773,0.519),float2(0.444,0.565),
                                    float2(0.619,0.886),float2(0.43,0.982),float2(0.252,0.658),
                                    float2(0.018,0.905)};
float arrowSDF(float2 p) {
    float d=3,sign=1;
    for(int i=0,j=6;i<7;j=i++) {
        float2 edge=cursorPoints[j]-cursorPoints[i],v=p-cursorPoints[i];
        float2 w=v-edge*saturate(dot(v,edge)/len2(edge));
        d=min(d,len2(w));
        bool3 flip=bool3(p.y>=cursorPoints[i].y,p.y<cursorPoints[j].y,edge.x*v.y>edge.y*v.x);
        if (all(flip)||!any(flip)) sign=-sign;
    }
    return sign*sqrt(d)-0.028;
}
float3 demoCursor(float3 color,float2 pixel,Rig u) {
    if (u[11].z<0.5) return color;
    float scale = u[2].w>0.5 ? 1.1*u[0].z : u[0].y*0.046;
    float2 xy = (pixel-u[11].xy)/scale;
    if (any(abs(xy)>1.65)) return color;
    float pulse = u[11].w;
    float aa = 0.69/scale;
    float halo = ss(abs(length(xy)-(1.46-1.22*pulse)),0.032+aa,0.032-aa)*pulse;
    color=mix(color,mint,0.77*halo);
    float d = arrowSDF(xy);
    float shadow = arrowSDF(xy-float2(0.02,0.065));
    color=mix(color,float3(0.15,0.16,0.145),0.24*ss(shadow,0.202,0.017));
    color=mix(color,float3(1),ss(d,0.077+aa,0.077-aa));
    color=mix(color,mix(float3(0.043,0.625,0.595),float3(0.064,0.41,0.412),saturate(xy.y)),ss(d,aa,-aa));
    return color;
}

float3 scene(float2 pixel,Rig u) {
    float2 uv = pixel/u[0].xy;
    float2 st = (pixel-u[1].xy)/u[0].z;
    float se = u[2].x, ce = u[2].y;
    float2 ground = float2(st.x,st.y/se);
    float3 bg = mix(float3(0.939,0.922,0.888),float3(1.0,0.991,0.963),0.68*exp(-len2((uv-float2(0.47,0.32))*1.8)));
    if (u[4].w>0.5) bg=mix(float3(0.87,0.975,0.897),float3(0.45,0.83,0.80),uv.y);
    bg = studioFloor(bg,ground,uv,u);
    bg = demoCursor(bg,pixel,u);
    if (abs(st.x)>3.94 || st.y>0.95 || st.y < -u[3].y-3.12) return bg;
    if (abs(st.y)<0.95) bg *= 1.0-floorOcclusion(ground,u)*float3(0.625,0.743,0.817);

    float3 view = localDir(float3(0,se,ce),u);
    float3 origin = localDir(float3(st.x,-st.y*ce,st.y*se),u);
    float t=-9.0, far=9.0;
    for (int i=29;i<40;i++) {
        float3 centre=u[i].xyz-origin;
        float projected=dot(centre,view);
        float overlap=sq(u[i].w)-len2(centre-view*projected);
        if (overlap>0.0) {
            float r=sqrt(overlap);
            t=max(t,projected+r);
            far=min(far,projected-r);
        }
    }
    if (t<far) return bg;
    float eps = clamp(0.28/u[0].z,0.00058f,0.006f);
    float best = 100;
    float closest = t;
    for (int i=0;i<112 && t>far;i++) {
        float3 p = origin+view*t;
        float2 hit = model(p,u);
        float bound = length(headSpace(p,u))-1.55;
        if (bound>0.234) hit.x=min(hit.x,bound);
        if (hit.x<eps) {
            float3 n=normAt(p,u);
            return paint(p,n,view,int(hit.y),u);
        }
        if (hit.x<best) { best=hit.x; closest=t; }
        t -= hit.x*0.781;
    }
    if (t>far && best < eps*4) {
        float3 p = origin+view*closest;
        return paint(p,normAt(p,u),view,int(model(p,u).y),u);
    }
    return bg;
}

fragment float4 stage(float4 pos [[position]], Rig u [[buffer(0)]]) {
    int quality = int(u[0].w);
    float3 result = float3(0);
    float2 uv = pos.xy/u[0].xy;
    float2 coord = (pos.xy-u[1].xy)/u[0].z;
    if (u[2].w>0.5 && (abs(coord.x)>4 || coord.y>1 || coord.y< -u[3].y-3.12) &&
        (u[11].z<0.5 || any(abs(pos.xy-u[11].xy)>u[0].z*1.86))) {
        return float4(mix(float3(0.939,0.922,0.888),float3(1.0,0.991,0.963),
                        0.68*exp(-len2((uv-float2(0.47,0.32))*1.8))),1);
    }
    if (quality<=1) result = scene(pos.xy,u);
    else {
        for (int y=0;y<quality;y++) for (int x=0;x<quality;x++) {
            float2 samplePoint = pos.xy+(float2(x,y)+0.5)/float(quality)-0.5;
            result += scene(samplePoint,u);
        }
        result /= float(quality*quality);
    }
    if (u[4].w>0.5) {
        float2 q=abs(pos.xy/u[0].xy-0.5)-0.31;
        float cover=ss(length(max(q,0.0)),0.20,0.196);
        return float4(result*cover,cover);
    }
    return float4(result,1);
}

// Follow the local luminance contour at native display scale. A second,
// inexpensive pass softens staircase edges without blurring the whole pup.
fragment float4 edgeResolve(float4 pos [[position]],texture2d<float> frame [[texture(0)]]) {
    constexpr sampler linearSampler(coord::pixel,address::clamp_to_edge,filter::linear);
    float2 p=pos.xy;
    float4 m=frame.sample(linearSampler,p);
    float3 luma=float3(0.28,0.59,0.13);
    float a=dot(frame.sample(linearSampler,p+float2(-1,-1)).rgb,luma);
    float b=dot(frame.sample(linearSampler,p+float2(1,-1)).rgb,luma);
    float c=dot(frame.sample(linearSampler,p+float2(-1,1)).rgb,luma);
    float d=dot(frame.sample(linearSampler,p+float2(1,1)).rgb,luma);
    float2 normal=float2((b+d)-(a+c),(c+d)-(a+b));
    float gradient=length(normal);
    if (gradient<0.065) return m;
    float2 tangent=float2(-normal.y,normal.x)/gradient;
    float reach=0.77-0.14*abs(tangent.x*tangent.y);
    float4 left=frame.sample(linearSampler,p+tangent*reach);
    float4 right=frame.sample(linearSampler,p-tangent*reach);
    float4 average=0.5*(left+right);
    float weight = 0.77*ss(gradient,0.065,0.36);
    return mix(m,average,weight);
}
