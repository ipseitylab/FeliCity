#include <memory>
#include <new>
#include "CivicCore.h"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace {
inline float noise_at(int32_t x, int32_t y) noexcept {
    uint32_t v = uint32_t(x) + uint32_t(y) * 1973u + 0x734bf389u;
    v = (v ^ (v >> 16)) * 0x7feb352du;
    v = (v ^ (v >> 15)) * 0x846ca68bu;
    return float((v ^ (v >> 16)) & 0xffffffu) * (1.f/16777216.f);
}
inline float hermite(float t) noexcept {
    t = std::clamp(t, 0.f, 1.f);
    return t*t*(3.f-2.f*t);
}
inline float lerp(float a, float b, float t) noexcept { return a+(b-a)*t; }
inline float value(float x,float y,float span) noexcept {
    x /= span; y /= span;
    const int32_t i = int32_t(std::floor(x)), j=int32_t(std::floor(y));
    const float u=hermite(x-float(i)), v=hermite(y-float(j));
    return lerp(lerp(noise_at(i,j),noise_at(i+1,j),u),
                lerp(noise_at(i,j+1),noise_at(i+1,j+1),u),v);
}
}
extern "C" void fel_elevation_rows(float *dest, int32_t width, int32_t begin, int32_t end) {
    if (!dest || width<2 || begin<0 || end>width || end<begin) return;
    const float step=32768.f/float(width-1);
    for(int32_t y=begin;y<end;y++){
        const float z=float(y)*step-16384.f;
        const float source=55.f+std::sin(z*.006f)*63.f+std::sin(z*.014f+.8f)*18.f;
        const float river=source+hermite((std::abs(z)-1050.f)/2400.f)*(std::sin(z*.00108f)*380.f+std::sin(z*.00042f)*690.f);
        const float delta=hermite((z-6900.f)/3900.f);
        const float tidal=hermite((z-9330.f)/5440.f);
        const float ocean=12900.f+std::sin(z/1850.f)*1300.f+std::sin(z/485.f)*380.f;
        const float channel=river+delta*ocean*.81f;
        const float widthR=59.f+13.f*std::cos(z*.011f)+delta*120.f+tidal*450.f;
        const float lakeX=-8650.f+std::sin(z*.002f)*98.f;
        for(int32_t i=0;i<width;++i){
            const float x=float(i)*step-16384.f;
            const float coast=ocean-x;
            const float riverBank=std::abs(x-channel)-widthR;
            const float lake=std::hypot((x-lakeX)*.79f,(z-4970.f)*1.3f)-1480.f;
            const float tributary=std::abs(z-4210.f+std::sin(x/310.f)*150.f)-44.f;
            float shore=std::min(coast,std::min(riverBank,lake));
            if(x>-8600.f && x<channel) shore=std::min(shore,tributary);
            const float small=value(x,z,92.f);
            shore+=(small-.45f)*27.f;
            const float plain=std::max(std::abs(x+3650.f),std::abs(z+3400.f));
            const float basin=hermite((plain-2480.f)/960.f);
            const float folds=value(x,z,1950.f);
            const float relief=hermite((folds-.28f)/.61f)*basin*hermite((shore-40.f)/650.f);
            const float ridges=1.f-std::abs(value(x,z,780.f)*2.f-1.f);
            const float terrain=6.f+value(x,z,328.f)*7.f+small*1.5f+relief*(40.f+124.f*ridges+19.f*small);
            const float shelf=lerp(-8.f,0.52f,hermite((shore+32.f)/37.f));
            const float seabed=std::min(shelf,-7.f+std::max(-26.f,coast*.012f));
            const float h=lerp(coast< -32.f ? seabed:shelf,terrain,hermite((shore-6.f)/135.f));
            dest[size_t(y)*width+i]=h;
        }
    }
}
extern "C" void fel_grade(float *height,int32_t w,float x,float z,float pitch,
                           const FelGrade *r,int32_t count,const float *wet){
    // Validate the entire batch before touching a single terrain sample.
    // This range also bounds the floor/ceil results before conversion to int.
    if(!height || !r || w<2 || w>129 || !(pitch>=0.01f && pitch<=100000.f) ||
       !(std::abs(x)<=1000000.f && std::abs(z)<=1000000.f) || count<1)return;
    for(int i=0;i<count;i++){
        const auto& s=r[i];
        for(float v:{s.ax,s.az,s.ay,s.bx,s.bz,s.by,s.radius,s.falloff})
            if(!(std::abs(v)<=1000000.f))return;
        if(s.radius<0 || s.falloff<=0)return;
    }
    // The calling worker may already be restoring a city and its traffic.
    // Keep the two terrain tiles off its limited stack.
    std::unique_ptr<float[]> scratch(new(std::nothrow) float[2*w*w]());
    if(!scratch)return; // Keep the original terrain intact on allocation failure.
    auto priority=scratch.get(),original=priority+w*w;
    std::copy(height,height+w*w,original);
    for(int i=0;i<count;i++){
        const auto &s=r[i];
        const float d=s.radius+s.falloff+2.1f;
        int a=std::max(0,int(std::floor((std::min(s.ax,s.bx)-x-d)/pitch)));
        int b=std::max(0,int(std::floor((std::min(s.az,s.bz)-z-d)/pitch)));
        int c=std::min(w-1,int(std::ceil((std::max(s.ax,s.bx)-x+d)/pitch)));
        int e=std::min(w-1,int(std::ceil((std::max(s.az,s.bz)-z+d)/pitch)));
        float dx=s.bx-s.ax,dz=s.bz-s.az,inv=1.f/std::max(1.e-8f,dx*dx+dz*dz);
        for(int row=b;row<=e;row++){
            float oz=z+row*pitch-s.az;
            for(int col=a;col<=c;col++){
                int k=row*w+col;
                if(s.keepWet && (wet?wet[k]>.01f:original[k]<-.01f))continue;
                float ox=x+col*pitch-s.ax;
                float t=std::clamp((ox*dx+oz*dz)*inv,0.f,1.f);
                float u=ox-t*dx,v=oz-t*dz;
                float dist=std::sqrt(u*u+v*v)-s.radius;
                float f=1-hermite((dist-2)/s.falloff);
                if(f<=0)continue;
                // Prefer the most recent close fit only if it removes a high point.
                // Distant heels of neighbouring intervals may never raise the crown.
                float target=lerp(s.ay,s.by,t)-.65f;
                if(f>priority[k] || (f==1 && target<height[k])){
                    height[k]=lerp(original[k],target,f);priority[k]=f;
                }
            }
        }
    }
}
// The generators project a distance-to-shore field onto a bathymetric shelf,
// lowland swales, then a ridged watershed. No address or settlement is reserved.
extern "C" float fel_survey_phase(uint32_t seed){ return noise_at(int(seed),-7)*6.2831853f; }
extern "C" void fel_map_rows(float *dest,int32_t width,int32_t begin,int32_t end,int32_t form,
                      uint32_t seed,float relief,float datum,const uint16_t *raster,
                      int32_t side,float low,float high) {
    if (!dest || width<2 || begin<0 || end>width || end<begin || form<0 || form>8)return;
    if (form==0)fel_elevation_rows(dest,width,begin,end);
    if (form==6 && (!raster || side<2 || side>4097))return;
    const float step=32768.f/float(width-1),offX=31000.f*noise_at(int(seed),217),
        offZ=28000.f*noise_at(int(seed),887),phase=fel_survey_phase(seed);
    for(int j=begin;j<end;j++){
        const float z=float(j)*step-16384.f;
        const float tide=std::sin(z*.00056f+phase),bend=sin(z*.00138f+phase*.75f);
        const float line=740*tide+161*bend;
        for(int i=0;i<width;i++){
            float &out=dest[size_t(j)*width+i];
            if(form==0){out=std::clamp(out*relief-datum,-60.f,220.f);continue;}
            if(form==6){
                float u=i*float(side-1)/float(width-1),v=j*float(side-1)/float(width-1);
                const int a=std::min(int(u),side-2),b=std::min(int(v),side-2);
                u-=a;v-=b;
                const uint16_t *p=raster+size_t(b)*side+a;
                float h=lerp(lerp(p[0],p[1],u),lerp(p[side],p[side+1],u),v);
                out=std::clamp(lerp(low,high,h/65535.f)*relief-datum,-60.f,220.f);continue;
            }
            const float x=float(i)*step-16384.f;
            const float u=x+offX,v=z+offZ;
            const float coarse=value(u,v,2703.f),medium=value(u,v,814.f);
            const float spur=value(u,v,357.f),scree=value(u,v,108.f),pebble=value(u,v,34.f);
            const float ripple=(spur-.5f)*137+(scree-.5f)*31+(pebble-.5f)*7;
            const float ridge=1.f-std::abs(2.f*medium-1.f);
            float shore=0,foothills=0,wetland=0,bluff=0;
            if(form==1) {
                const float widening=hermite((z-2200.f)/10500);
                float dx=x-line;
                float estuary=std::abs(dx)-106-530*widening-95*tide;
                float fork=std::abs(dx-(z-1090)*.57f-320*bend)-115-121*widening;
                const float sea=12640-z+(coarse-.5f)*3640+216*std::sin(x*.0022f);
                shore=std::min(sea,z>1080?std::min(fork,estuary):estuary);
                float hill=std::max(std::abs(x),std::abs(z+1000)*.77f);
                foothills=hermite((hill-7810)/3380);
                wetland=hermite((z-4100.f)/4970)*.8f;
            }else if(form==2) {
                const float gulf=std::abs(x-2.5f*line)-890-735*std::cos(z*.00062f);
                const float basin=std::hypot((x-3200)*.76f,z+6640)-2060;
                const float arm=std::abs(z+4230+.43f*x+(medium-.5f)*205)-80;
                shore=std::min(gulf,basin);
                if(x>0 && x<3080)shore=std::min(shore,arm);
                foothills=.88f*hermite((shore-114)/1350)+.12f;
                bluff=27*hermite((shore-185)/260);
            }else if(form==3) {
                const float coast=4910.f-std::hypot(x*.94f,z*1.09f);
                const float arch=(coarse-.575f)*4300+(medium-.5f)*1080;
                shore=std::max(coast+(medium-.5f)*1550,arch);
                foothills=.3f+.62f*coarse;
                wetland=.35f;
            }else if(form==4) {
                const float dam=std::hypot(x-line*1.3f,(z-7930)*.81f)-1930;
                const float valley=std::abs(x-line*1.49f)-48-43*hermite((z+250)/2550);
                shore=std::min(dam,valley);
                const float terrace=hermite((coarse-.51f)*11);
                bluff=terrace*67+21*hermite((coarse-.34f)*15);
                foothills=.32f*coarse+.34f*terrace;
            }else if(form==5) {
                const float reach=std::abs(z-.24f*x+1320*std::sin(x*.00039f+phase))-740;
                const float island=2260-std::hypot(x+430,z*.77f);
                const float coast=11700-std::abs(x)+2000*tide;
                shore=std::max(island,std::min(coast,reach));
                foothills=.64f*hermite((std::abs(z)-3400)/6400);
            }else if(form==7) {
                // A sheltered inner harbour with a deep eastern entrance,
                // and a broken reef on the seaward side of the barrier.
                const float radius=std::hypot((x-1390)*.83f,z+480);
                const float inner=radius-3420+370*tide;
                const float outer=7910-radius+(coarse-.5f)*2800;
                const float inlet=std::abs(z-850-.19f*x+330*bend)-445;
                const float ring=std::min(inner,std::min(outer,x>1390?inlet:outer));
                const float reef=390-std::abs(radius-9460+460*tide);
                shore=std::max(ring,std::min(reef,(medium-.58f)*2300));
                foothills=.39f*hermite((shore-270)/1500);
            }else if(form==8) {
                // A lake below a volcanic rim. Low saddles to the west
                // and south leave two practical routes through the range.
                const float radius=std::hypot(x+1260,(z-600)*.93f);
                shore=radius-2690+235*tide+(medium-.5f)*420;
                const float rim=hermite(1-std::abs(radius-6410+410*bend)/2370);
                const float pass=std::min(std::abs(z-910),std::abs(x+970));
                bluff=119*rim*hermite((pass-390)/1180);
                foothills=.24f*rim+.72f*hermite((radius-7600)/5100);
            }
            shore+=ripple;
            const float carpet=5+6*spur+2*scree+.44f*pebble+3*medium;
            const float mountain=foothills*hermite((coarse-.205f)*1.62f)*(49+76*ridge+21*spur+11*scree);
            const float beach=lerp(-9,1.58f,hermite((shore+50)/71));
            float shelf=beach-std::min(41.f,std::max(0.f,-shore-50)*.023f);
            const float dry=bluff+mountain+carpet*(1-wetland*.73f);
            float height=lerp(shelf,dry,hermite((shore-12)/(123+wetland*93)));
            out=std::clamp(height*relief-datum,-60.f,220.f);
        }
    }
}
