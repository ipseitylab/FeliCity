#if !defined(__METAL_VERSION__) || __METAL_VERSION__ != 410 || __cplusplus != 201703L
#error Felicity requires MSL 4.1 and its C++17 dialect.
#endif
#include <metal_stdlib>
#include <metal_command_buffer>
using namespace metal;
constant uint side=513;
constant float cell=4.0f;
constant float g=9.81f;
struct Stroke {float4 ends,params,heights;};
inline float ease(float x){x=saturate(x);return x*x*(3-2*x);}
template<typename T>
__attribute__((always_inline)) inline T faststep(T a,T b,T x){T t=saturate((x-a)*(T(1)/(b-a)));return t*t*(T(3)-T(2)*t);}
kernel void sculpt(device const float* src [[buffer(0)]],device float* dst [[buffer(1)]],
 constant Stroke& brush [[buffer(2)]],uint2 p [[thread_position_in_grid]]) {
  uint k=p.y*side+p.x;
  float2 a=brush.ends.xy,b=brush.ends.zw,v=b-a,q=float2(p)*cell-1024;
  float t=saturate(dot(q-a,v)/max(dot(v,v),0.001f));
  float d=distance(q,mix(a,b,t))/brush.params.x;
  float f=ease((1-d)*1.5f),h=src[k];
  if(f>0) switch(uint(brush.params.z)){
    case 0:h=min(220.0f,h+brush.params.y*f);break;
    case 1:h=max(-60.0f,h-brush.params.y*f);break;
    case 2:h=mix(h,brush.heights.x,f);break;
    case 3:h=mix(h,mix(brush.heights.x,brush.heights.y,t),f);break;
    case 4:if(all(p>0u)&&all(p<side-1)) h=mix(h,(src[k-1]+src[k+1]+src[k-side]+src[k+side])*0.25f,f);break;
  }
  dst[k]=h;
}
// Hydrostatic reconstruction, local Lax-Friedrichs flux, reflecting boundary.
// Write momentum in the outward normal basis, but store discharge in world axes.
inline float4 face(float4 a,float4 b,float za,float zb,float2 n) {
  float2 u=a.yz/max(0.001f,a.x),v=b.yz/max(0.001f,b.x);
  float h=max(0.0f,a.x+za-max(za,zb)),k=max(0.0f,b.x+zb-max(za,zb));
  float x=dot(u,n),y=dot(v,n);
  float speed=max(abs(x)+sqrt(g*h),abs(y)+sqrt(g*k));
  float volume=(h*x+k*y-speed*(k-h))*0.5f;
  float2 mom=0.5f*(h*x*u+k*y*v-speed*(k*v-h*u));
  // Subtract cell pressure on each face. Opposite faces cancel exactly at rest.
  mom+=n*(0.25f*g*(k*k-h*h));
  float4 donor=volume>=0 ? a:b;
  return float4(volume,mom,volume*donor.w/max(1e-6f,donor.x));
}
constant int2 kCardinalAxes[4]={int2(1,0),int2(-1,0),int2(0,1),int2(0,-1)};
kernel void shallowWater(device const float* bed [[buffer(0)]],device const float4* src [[buffer(1)]],
                         device float4* dst [[buffer(2)]],constant float& dt [[buffer(3)]],
                         uint2 p [[thread_position_in_grid]]) {
  uint i=p.y*side+p.x;
  float4 a=src[i],net=0;
  for(int j=0;j<4;j++){
    int2 q=int2(p)+kCardinalAxes[j];float2 n=float2(kCardinalAxes[j]);
    bool wall=any(q<0)||any(q>=int(side));
    uint other=wall?i:uint(q.y)*side+uint(q.x);
    float4 b=src[other];
    if(wall) b.yz-=2*dot(b.yz,n)*n;
    if(a.x>0||b.x>0) net+=face(a,b,bed[i],bed[other],n);
  }
  float4 out=a-net*(dt/cell);
  out.xw=max(out.xw,0.0f);
  if(out.x<0.001f) out.yz=0;
  else {
    float v=length(out.yz)/out.x;
    out.yz*=min(1.0f,12.0f/max(v,0.001f))/(1+dt*0.025f*v/max(out.x,0.1f));
  }
  dst[i]=out;
}
kernel void regionalHydro(device const float *bed [[buffer(0)]], device const float4* src [[buffer(1)]],
                          device float4* dst [[buffer(2)]],device const int4* neighbors [[buffer(3)]],
                          constant float& dt [[buffer(4)]],uint i [[thread_position_in_grid]]) {
  uint page=i>>10, index=i&1023;
  int2 p=int2(index%32,index/32);
  float4 a=src[i],net=0;
  for(int j=0;j<4;j++){
    int2 q=p+kCardinalAxes[j];
    int target=(any(q<0)||any(q>31)) ? neighbors[page][j]:int(page);
    bool closed=target<0;
    uint other=closed?i:uint(target)*1024+uint(q.y&31)*32+uint(q.x&31);
    float2 n=float2(kCardinalAxes[j]);
    float4 b=src[other];
    if(closed)b.yz-=2*dot(b.yz,n)*n;
    if(a.x>0||b.x>0)net+=face(a,b,bed[i],bed[other],n);
  }
  float4 out=a-net*(dt*.125f);
  out.xw=max(out.xw,0.f);
  if(out.x<.001f)out.yz=0;
  else{
    float v=length(out.yz)/out.x;
    out.yz*=min(1.f,12.f/max(v,.001f))/(1+dt*.025f*v/max(out.x,.1f));
  }
  dst[i]=out;
}
// Extrapolate water level, not depth, through the last wet/dry cell.
// Signed depths put the intersection with the bank inside the triangle.
// The simulation retains its full-precision conservative state untouched.
inline half4 shorelineSample(uint2 p,device const float* bed,device const float4* water) {
  uint i=p.y*side+p.x;
  float4 w=water[i];
  float h=w.x;
  float4 sum=0;
  float level=0.f,weight=0.f;
  for(int z=-1;z<=1;z++)for(int x=-1;x<=1;x++){
    uint2 q=uint2(clamp(int2(p)+int2(x,z),int2(0),int2(side-1)));
    uint k=q.y*side+q.x;
    float4 f=water[k];
    if(f.x>.012f){
      float scale=(x==0 && z==0 ? 9.f:(x*z!=0?.42f:1.f));
      sum+=f*scale;weight+=scale;
      level+=(bed[k]+f.x)*scale;
    }
  }
  if(h<=.012f)h=weight>.01f ? min(-.03f,level/weight-bed[i]):-64.f;
  float3 velocity=sum.yzw/max(.02f,sum.x);
  if(w.x>.045f)velocity.z=w.w/w.x;
  return half4(float4(max(-512.f,h),clamp(velocity,float3(-8),float3(8))));
}
kernel void shorelineField(device const float* bed [[buffer(0)]],
 device const float4* source [[buffer(1)]],device half4* output [[buffer(2)]],
 device uint* wet [[buffer(3)]],uint2 group [[threadgroup_position_in_grid]],
 uint2 threadID [[thread_position_in_threadgroup]],uint lane [[thread_index_in_threadgroup]]) {
  threadgroup atomic_uint active;
  if(lane==0)atomic_store_explicit(&active,0,memory_order_relaxed);
  threadgroup_barrier(mem_flags::mem_threadgroup);
  uint2 p=group*16+threadID;
  uint k=p.y*side+p.x;
  // Every vertex has one writer, including the last row and column.
  output[k]=shorelineSample(p,bed,source);
  if(p.x==511)output[k+1]=shorelineSample(p+uint2(1,0),bed,source);
  if(p.y==511)output[k+side]=shorelineSample(p+uint2(0,1),bed,source);
  if(all(p==uint2(511)))output[k+side+1]=shorelineSample(p+uint2(1,1),bed,source);
  float peak=max(max(source[k].x,source[k+1].x),max(source[k+side].x,source[k+side+1].x));
  if(simd_any(peak>.012f) && simd_is_first())atomic_store_explicit(&active,1,memory_order_relaxed);
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if(lane==0)wet[group.y*32+group.x]=atomic_load_explicit(&active,memory_order_relaxed);
}

struct Frame {
  float4x4 vp, previous,light,localLight;
  float4 eyeTime,sun,size,flags,season,focalPoint,current,weather,windSnow,foliage,district;
  float trafficDelta,englishSigns;
  float4 atmosphere,groundScale;
  float4x4 blockLight,streetLight;
  float4 shadowStep,shadowBlend;
};
struct Batch {float4 sphere;uint4 args;};
__attribute__((always_inline)) inline bool visibleLight(float3 center,float radius,constant Frame &f){
  float2 q=(f.light*float4(center,1.f)).xy;
  float2 s=float2(length(float3(f.light[0].x,f.light[1].x,f.light[2].x)),length(float3(f.light[0].y,f.light[1].y,f.light[2].y)));
  return all(abs(q)<=1.f+radius*s);
}
__attribute__((always_inline)) inline bool visible(float3 center,float radius,constant Frame &f){
  float4 c=f.vp*float4(center,1);
  float2 s=float2(length(float3(f.vp[0].x,f.vp[1].x,f.vp[2].x)),length(float3(f.vp[0].y,f.vp[1].y,f.vp[2].y)));
  return c.w+radius>0 && all(abs(c.xy)<c.w+radius*(1+s));
}
__attribute__((always_inline)) inline bool keepBatch(Batch batch,constant Frame& frame,device const uint* wetTiles,
                      texture2d<float,access::read> hierarchy) {
  if(batch.args.w==1u && wetTiles[batch.args.z-1025u]==0u)return false;
  float r=batch.sphere.w;
  float4 q=frame.vp*float4(batch.sphere.xyz,1);
  float2 s=float2(length(float3(frame.vp[0].x,frame.vp[1].x,frame.vp[2].x)),length(float3(frame.vp[0].y,frame.vp[1].y,frame.vp[2].y)));
  if(!(q.w+r>0 && all(abs(q.xy)<q.w+r*(1+s)))) return false;
  if(frame.flags.z>0 && batch.args.z==0 && q.w>r*5){
    float2 uv=q.xy/q.w*float2(0.5,-0.5)+0.5f;
    float margin=(max(s.x,s.y)+1)*r/(q.w-r)+0.002f;
    if(all(uv>margin)&&all(uv<1-margin)){
      uint2 a=uint2((uv-margin)*frame.size.xy)/16u,b=uint2((uv+margin)*frame.size.xy)/16u;
      if(all(b-a<6u)){
        float z=1;
        for(uint y=a.y;y<=b.y;y++)for(uint x=a.x;x<=b.x;x++)z=min(z,hierarchy.read(uint2(x,y)).r);
        if(z>0.18f/(q.w-r)+0.00001f) return false;
      }
    }
  }
  return true;
}
// One reservation per nonempty SIMD group. The caller distinguishes mesh,
// ground and water lanes before reserving space in the corresponding list.
inline uint reserveDraw(device atomic_uint* counter) {
  uint count=simd_sum(1u);
  uint base=0;
  if(simd_is_first())base=atomic_fetch_add_explicit(counter,count,memory_order_relaxed);
  return simd_broadcast_first(base)+simd_prefix_exclusive_sum(1u);
}
kernel void compactSplit(constant Frame& frame [[buffer(0)]],device const Batch* batches [[buffer(1)]],
 device uint2* instances [[buffer(2)]],device atomic_uint* range [[buffer(3)]],
 device const uint* wetTiles [[buffer(4)]],
 texture2d<float,access::read> hierarchy [[texture(0)]],uint index [[thread_position_in_grid]]) {
  Batch batch=batches[index];
  if(!keepBatch(batch,frame,wetTiles,hierarchy))return;
  if(batch.args.z==0u){
    instances[2048u+reserveDraw(range+1)]=batch.args.xy;
  }else if(batch.args.w==1u){
    // MTLDrawIndexedPrimitivesIndirectArguments at byte offsets 48 and 16.
    instances[1024u+reserveDraw(range+13)]=uint2(batch.args.z-1025u,0u);
  }else{
    instances[reserveDraw(range+5)]=uint2(batch.args.z-1u,0u);
  }
}
// One ICB per flight. Rebuild all three slots after the SIMD reservations
// have finished. Empty lists must also clear the previous frame's command.
struct LandscapeTable { command_buffer draws [[id(0)]]; };
kernel void emitLandscape(constant LandscapeTable& table [[buffer(0)]],
                          device const uint* ranges [[buffer(1)]],
                          device const ushort* grid [[buffer(2)]],
                          uint id [[thread_position_in_grid]]) {
  render_command command(table.draws,id);
  command.reset();
  if(id==0u) {
    if(ranges[1]) command.draw_primitives(primitive_type::triangle,ranges[2],ranges[0],ranges[1],ranges[3]);
  }else{
    device const uint* a=ranges+(id==1u?4u:12u);
    if(a[1]) command.draw_indexed_primitives(primitive_type::triangle,a[0],grid+a[2],a[1],int(a[3]),a[4]);
  }
}
kernel void minDepth(depth2d<float,access::read> src [[texture(0)]],texture2d<float,access::write> dst [[texture(1)]],
 uint2 gid [[threadgroup_position_in_grid]],uint2 tid [[thread_position_in_threadgroup]],
 uint index [[simdgroup_index_in_threadgroup]],uint lane [[thread_index_in_simdgroup]],
 uint width [[threads_per_simdgroup]],uint count [[simdgroups_per_threadgroup]]) {
  // One partial per SIMD group. Edge texels are far (0 in reversed Z).
  // The 16 x 16 tile now needs a single cross-group synchronisation.
  threadgroup float minima[32];
  uint2 p=gid*16+tid;
  float z=(p.x<src.get_width() && p.y<src.get_height()) ? src.read(p):0.f;
  z=simd_min(z);
  if(lane==0) minima[index]=z;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if(index==0){
    float combined=1.f;
    for(uint i=lane;i<count;i+=width)combined=min(combined,minima[i]);
    float nearest=simd_min(combined);
    if(lane==0)dst.write(nearest,gid);
  }
}
struct Surface {
  float4 pos [[position]];
  float3 world;
  float2 tex;
  half3 tint;
  half3 normal;
  float depth;
  float3 travel;
  uint type [[flat]];
};
__attribute__((always_inline)) inline float2 clipMotion(float4 q,float4 l,float2 size){
  if(!(q.w>0.001f && l.w>0.001f))return float2(0.f);
  float2 m=(l.xy/l.w-q.xy/q.w)*float2(.5f,-.5f)*size;
  return all(isfinite(m))?clamp(m,-size*2.f,size*2.f):float2(0.f);
}
// A failed channel must never become a saturated complementary colour.
// Preserve the brightness of finite channels when no other sample exists.
inline float3 finiteRGB(float3 c){
  bool3 valid=isfinite(c);
  if(all(valid))return c;
  float3 values=select(float3(0.f),clamp(c,0.f,65000.f),valid);
  float n=dot(select(float3(0.f),float3(1.f),valid),float3(1.f));
  return float3(dot(values,float3(1.f))/max(n,1.f));
}
__attribute__((always_inline)) inline half3 safeColor(float3 c){
  return half3(clamp(finiteRGB(c),float3(0.f),float3(65000.f)));
}
__attribute__((always_inline)) inline half4 safeRGBA(float3 c,float a){
  float sa=isfinite(a)?saturate(a):0.f;
  return half4(safeColor(c),half(sa));
}
// Subtract the eye before projection and interpolation. In outlying districts
// a matrix translation can otherwise lose centimetres on nearby surfaces.
inline float4 cameraClip(float3 relative,constant Frame& f) {
  float4 q=f.vp*float4(relative,0.f);
  q.z=f.vp[3].z; // infinite reversed Z
  return q;
}
// Static meshes can subtract the eye from their instance origin *before*
// adding millimetre-scale trim, keeping local detail at the survey limits.
inline float3 renderOrigin(float3 origin,constant Frame& f) {
  return f.flags.x>0 ? origin:origin-f.eyeTime.xyz;
}
inline void projectRelative(thread Surface& v,constant Frame& f) {
  if(f.flags.x>0) {v.pos=f.light*float4(v.world,1.f);return;}
  float4 q=cameraClip(v.world,f);
  q.xy+=f.size.zw*float2(2,-2)*q.w/f.size.xy;
  v.pos=q;
}
inline void projectMoving(thread Surface& v,constant Frame& f,float3 travel) {
  v.travel=travel;
  v.world=renderOrigin(v.world,f);
  projectRelative(v,f);
}
inline void project(thread Surface& v,constant Frame& f) {
  projectMoving(v,f,float3(0.f));
}
// Interpolate the physical displacement before the perspective divide.
// Interpolating screen velocities distorts long triangles at grazing angles.
inline half2 surfaceMotion(float3 relative,float3 travel,constant Frame& f) {
  float4 old=f.previous*float4(relative-travel,1.f);
  return half2(clipMotion(cameraClip(relative,f),old,f.size.xy));
}
__attribute__((always_inline)) inline float3 packedColor(uint v) {return float3((v>>16)&255,(v>>8)&255,v&255)/255.0f;}
vertex Surface signalVertex(constant Frame& f [[buffer(0)]],device const float4* verts [[buffer(1)]],
 device const float4* placements [[buffer(2)]],uint id [[vertex_id]],uint i [[instance_id]]){
  Surface v={};
  float4 a=verts[id],p=placements[i*2],d=placements[i*2+1];
  // Station flights meet surveyed terrain, links span the lower road,
  // shelters follow platform grade. Other groups keep the cantilever hinge.
  if(a.w==-36.f){
    v.type=247u;
    v.tex=float2(a.x*(d.y+.095f),a.z*d.w);
    v.normal=half3(half(d.y),half(d.w),half(d.z==-36.f ? 1.f:0.f));
    v.world=p.xyz+float3(-d.x*v.tex.x+p.w*v.tex.y,0,p.w*v.tex.x+d.x*v.tex.y);
    v.tint=half3(.915h,.903h,.855h);
    project(v,f);return v;
  }
  if(d.z==-31.f && a.y<0.f) a.y*=d.w;
  else if(d.z==-32.f) a.x*=d.w;
  else if(d.z==-33.f){ a.y+=a.x*d.w; a.z*=d.y; }
  else if(d.z!=-31.f && d.w>0.f && a.x>0.27f) a.x*=d.w;
  v.world=p.xyz+float3(-d.x*a.x+p.w*a.z,a.y,p.w*a.x+d.x*a.z);
  if(a.w==-34.f || a.w==-35.f){
    v.type=248;
    v.depth=a.w==-35.f ? 1.f:0.f;
    v.tint=half3(.31h,.46h,.52h);
  }else if(a.w==-25.f){
    v.type=253;
    v.tex=float2((.883f-a.x)/.626f,(5.117f-a.y)/.365f);
    v.normal=half3(8,half(d.y),0);
    v.depth=d.z;
    v.tint=d.y<.5f ? half3(1,.015,.001):d.y<1.5f?half3(1,.334,.002):half3(.003,1,.048);
  }else if(a.w<=-20.f) {
    bool walk=a.w<-20.5f;
    v.type=253;
    v.tex=float2(-a.x,(a.y-(walk?2.24f:2.61f)))/.165f;
    v.normal=half3(walk ? 7.h:6.h, half(d.y),0.h);
    v.tint=walk?half3(.002,1,.054):half3(1,.012,.001);
    v.depth=walk==(uint(d.y)==2u)?1.f:0.f;
  }else if(a.w<=-11.f) {
    v.type=252u;
    v.tex=a.w==-11.f ? float2((a.z<0.f?a.x:-a.x)/.447f,(a.y-3.118f)/.188f):float2(-a.x/.401f,a.y/.166f);
    v.tint=a.w==-11.f ? half3(.023h,.328h,.368h):half3(packedColor(uint(max(1.f,-d.w))));
    v.normal=half3(half(d.z),0.h,half(-a.w-5.f));
  }else if(a.w<=-5.f){
    v.type=252u;
    v.tex=float2(-a.x,a.y)/(a.w==-10.f?float2(.976f,.528f):float2(.6f));
    v.normal=half3(half(d.z),half(d.y),half(-a.w-5.f));
  } else if(a.w<0) {
    uint bulb=uint(-a.w)-1;
    v.type=253;
    bool panel=bulb==3;
    v.tex=panel?float2(-a.x/.548f,(a.y-5.82f)/.47f):float2(.57f-a.x,a.y-3.85f+float(bulb)*.395f)/.162f;
    v.normal=half3(half(d.z),half(d.y),0);
    if(panel)bulb=uint(d.y);
    v.tint=bulb==0?half3(1,.015,.001):bulb==1?half3(1,.334,.002):half3(.003,1,.048);
    v.depth=bulb==uint(d.y)?1.f:0.f;
  } else {
    v.type=255;v.tint=half3(packedColor(uint(a.w)));
  }
  project(v,f);return v;
}
struct WalkVertex {float4 p,n;};
inline float3 poseVector(device const float4* m,float3 v){
    return m[0].xyz*v.x+m[1].xyz*v.y+m[2].xyz*v.z;
}
inline float3 posePoint(device const float4* m,float3 v){
    return poseVector(m,v)+float3(m[0].w,m[1].w,m[2].w);
}
vertex Surface pedestrianVertex(constant Frame& f [[buffer(0)]],device const WalkVertex* vertices [[buffer(1)]],
     device const float4* joints [[buffer(2)]],uint id [[vertex_id]],uint instance [[instance_id]]){
    Surface v={};
    WalkVertex bodyVertex=vertices[id];
    device const float4* pose=joints+instance*50u;
    uint code=uint(bodyVertex.n.w);
    float t=float((code>>10u)&255u)*(1.f/255.f);
    device const float4* root=pose+(code&31u)*3u;
    float3 world=posePoint(root,bodyVertex.p.xyz),n=poseVector(root,bodyVertex.n.xyz);
    if(t>0.f){
        device const float4* target=pose+((code>>5u)&31u)*3u;
        world=mix(world,posePoint(target,bodyVertex.p.xyz),t);
        n=mix(n,poseVector(target,bodyVertex.n.xyz),t);
    }
    float4 palette=pose[48];
    int cloth=int(bodyVertex.p.w);
    float3 color=packedColor(uint(max(0.f,bodyVertex.p.w)));
    if(cloth<0 && cloth>=-4)color=packedColor(uint(palette[-cloth-1]));
    else if(cloth==-5)color=packedColor(uint(palette.x))*.697f;
    else if(cloth==-6)color=packedColor(uint(palette.z))*float3(.78f,.56f,.57f);
    else if(cloth==-7)color=packedColor(uint(palette.x))*.844f;
    else if(cloth==-8)color=packedColor(uint(palette.x))*.916f;
    else if(cloth==-9)color=packedColor(uint(palette.w))*1.16f;
    else if(cloth==-10)color=packedColor(uint(palette.w))*.715f;
    else if(cloth<=-11 && cloth>=-14)color=packedColor(uint(palette[-cloth-11]));
    else if(cloth==-15)color=float3(.015f,.017f,.019f);
    else if(cloth==-16)color=float3(.94f,.96f,.92f);
    else if(cloth==-17)color=float3(.67f,.023f,.011f);
    else if(cloth==-18)color=float3(.36f,.387f,.399f);
    else if(cloth==-19)color=float3(.069f,.108f,.139f);
    else if(cloth==-20)color=float3(.854f,.24f,.021f);
    else if(cloth==-21)color=float3(.46f,.496f,.51f);
    else if(cloth==-22)color=float3(.024f,.025f,.027f);
    else if(cloth==-23)color=float3(.49f,.32f,.131f);
    else if(cloth==-24)color=packedColor(uint(palette.z))*float3(.78f,.552f,.59f);
    else if(cloth==-25)color=packedColor(uint(palette.z))*float3(.897f,.68f,.727f);
    color*=1.f-float(code>>18u)*(1.f/126.f);
    v.type=232;v.depth=float(cloth);
    v.tex=float2(bodyVertex.p.x+bodyVertex.p.z*.47f,bodyVertex.p.y);
    v.world=world;v.tint=half3(color);v.normal=half3(normalize(n));
    projectMoving(v,f,pose[49].xyz*f.trafficDelta);
    return v;
}
vertex Surface vehicleVertex(constant Frame& f [[buffer(0)]],device const float4* verts [[buffer(1)]],
 device const float4* placements [[buffer(2)]],uint id [[vertex_id]],uint instance [[instance_id]]){
  Surface v={};
  float4 a=verts[id],p=placements[instance*2],d=placements[instance*2+1];
  float2 dir=float2(p.w,d.x);
  v.world=p.xyz+float3(d.x*a.x+p.w*a.z,a.y+clamp(d.z,-.28f,.28f)*a.z,-p.w*a.x+d.x*a.z);
  v.tint=half3(packedColor(uint(a.w==0?d.y:a.w)));v.type=255;
  if(d.y<=-8192.f){
    float2 radial=float2(d.x*a.x+p.w*a.z,-p.w*a.x+d.x*a.z);
    v.world=p.xyz+float3(radial.x,a.y,radial.y)*d.z;
    v.normal=half3(radial.x,0.f,radial.y);
    v.depth=a.y;v.tex=a.xz;
    const uint paint=uint(a.w);
    v.type=paint==0xb5c3cau?256u:paint==0x232932u?257u:paint==0xe8edeeu?258u:255u;
  }
  projectMoving(v,f,float3(dir.x,0,dir.y)*d.w*f.trafficDelta);
  return v;
}
inline float elevation8(device const float* heights,uint width,float2 uv){
  float2 xy=clamp(uv,float2(0),float2(width-1));
  uint2 q=min(uint2(xy),uint2(width-2));
  float2 t=xy-float2(q);
  uint base=q.y*width+q.x;
  return mix(mix(heights[base],heights[base+1],t.x),
             mix(heights[base+width],heights[base+width+1],t.x),t.y);
}
// Every overlaid vertex, even the last surveyed row, has a unique address.
// Most lookups use the immutable shared buffer with no secondary load.
inline float surveyPoint(device const float* terrain,device const uint* changes,uint2 q) {
  const uint offset=changes[1u+(q.y>>5)*129u+(q.x>>5)];
  if(offset==0u)return terrain[q.y*4097u+q.x];
  return as_type<float>(changes[offset+((q.y&31u)<<5)+(q.x&31u)]);
}
inline float surveyed(device const float* terrain,device const uint* changes,float2 position){
  if(!changes[0])return elevation8(terrain,4097,position);
  const float2 xy=clamp(position,0.0f,4096.0f);
  const uint2 q=min(uint2(xy),uint2(4095));
  const float2 t=xy-float2(q);
  const float h=surveyPoint(terrain,changes,q);
  if(all(t==0.f))return h;
  return mix(mix(h,surveyPoint(terrain,changes,q+uint2(1,0)),t.x),
             mix(surveyPoint(terrain,changes,q+uint2(0,1)),surveyPoint(terrain,changes,q+1u),t.x),t.y);
}
inline float regionalElevation(float2 p,float2 origin,int chunk,device const float* terrain,
          device const float* valley,device const float* detail,device const uint* changes) {
  if(chunk>=0)return elevation8(detail+uint(chunk)*16641u,129,(p-origin)*.5f);
  float d=max(abs(p.x),abs(p.y));
  float h=surveyed(terrain,changes,(p+16384.f)*.125f);
  if(d<1164.f){
    float e=elevation8(valley,513,(p+1024.f)*.25f);
    h=mix(e,h,smoothstep(1024.f,1164.f,d));
  }
  return h;
}
vertex Surface regionalVertex(constant Frame& f [[buffer(0)]],
       device const float* terrain [[buffer(1)]],device const float* valley [[buffer(2)]],
       device const float* detail [[buffer(3)]],device const float4* flow [[buffer(4)]],
       device const int4* pages [[buffer(5)]],device const uint* changes [[buffer(6)]],
       uint id [[vertex_id]],uint instance [[instance_id]]) {
  Surface v={};
  int4 desc=pages[instance];
  bool wet=(desc.x&16384)!=0;
  bool2 extend=(int2(desc.x)&int2(32768,65536))!=0;
  uint key=uint(desc.x)&16383u,n=uint(desc.y);
  // TerrainGrid stores a shared (n+1)² lattice. Bit 15 marks a lowered
  // edge vertex. Water never references an edge skirt.
  bool drop=(id&0x8000u)!=0;
  uint atGrid=id&0x7fffu;
  uint2 grid=uint2(atGrid%(n+1u),atGrid/(n+1u));
  float2 origin=float2(key%128,key/128)*256.f-16384.f;
  float pitch=256.f/n;
  // Reverse the source lattice without reversing the output winding. Keep
  // water and edits in survey coordinates, including at two-axis corners.
  float2 lattice=float2(grid)*pitch;
  float2 local=select(lattice,256.f-lattice,extend),p=origin+local;
  float2 outward=select(float2(-1),float2(1),origin>=0.f);
  float2 t=select(256.f-lattice,lattice,outward>0.f)/256.f;
  float height=regionalElevation(p,origin,desc.z,terrain,valley,detail,changes);
  if(wet){
    float4 w=float4(max(0.f,-height),0,0,0);
    if(desc.w>=0) {
      float2 sample=clamp((local-4.f)*.125f,float2(0),float2(31));
      uint2 s=min(uint2(sample),uint2(30));
      float2 frac=sample-float2(s);
      uint at=uint(desc.w)*1024+s.y*32+s.x;
      float4 weights=float4((1-frac.x)*(1-frac.y),frac.x*(1-frac.y),(1-frac.x)*frac.y,frac.x*frac.y);
      float4 f00=flow[at],f10=flow[at+1],f01=flow[at+32],f11=flow[at+33];
      w=f00*weights.x+f10*weights.y+f01*weights.z+f11*weights.w;
      // Regional water lives at cell centres. Interpolating depth directly
      // would drape a liquid sheet up and down the slopes of each 8-m cell.
      float4 waterDepth=float4(f00.x,f10.x,f01.x,f11.x);
      if(any(waterDepth>.012f)){
        float2 xy=origin+float2(s)*8.f+4.f;
        float4 plane=waterDepth+float4(regionalElevation(xy,origin,desc.z,terrain,valley,detail,changes),
                  regionalElevation(xy+float2(8,0),origin,desc.z,terrain,valley,detail,changes),
                  regionalElevation(xy+float2(0,8),origin,desc.z,terrain,valley,detail,changes),
                  regionalElevation(xy+8.f,origin,desc.z,terrain,valley,detail,changes));
        float4 active=step(float4(.012f),waterDepth);
        float4 mask=active*(weights+.0001f);
        v.depth=dot(plane,mask)/max(.00001f,dot(mask,float4(1)))-height;
        if(w.x<.012f)v.depth=min(-.04f,v.depth);
      }else{v.depth=-1.f;}
    }else{v.depth=-height;}
    height+=v.depth+.021f;
    v.tint=half3(clamp(w.yzw/max(w.x,.01f),float3(-8),float3(8)));v.type=1;
  }else {
    if(f.flags.x==0.f){
      float dy=regionalElevation(p+float2(0,pitch),origin,desc.z,terrain,valley,detail,changes)-height;
      float dx=regionalElevation(p+float2(pitch,0),origin,desc.z,terrain,valley,detail,changes)-height;
      float2 slope=float2(dx,dy);
      if(any(extend))slope*=select(float2(1),mix(float2(1),-1.f/(1.f+30.f*t),smoothstep(0.f,.08f,t)),extend);
      v.normal=half3(normalize(float3(-slope.x,pitch,-slope.y)));
    }
    v.type=0;v.depth=-height;
  }
  // Match the boundary exactly, then stretch the last 256 m into 4 km.
  if(any(extend))p=select(p,outward*(16384.f+t*(256.f+3840.f*t)),extend);
  if(drop)height-=max(5.f,pitch*.8f);
  v.world=float3(p.x,height,p.y);project(v,f);return v;
}
// Mirrors PavementFinish.swift. Legacy meshes still submit direct RGB.
// Only the typed base course carries transverse metres in its interpolant.
inline void paved(thread Surface& v,float encoded,float lateral) {
    uint word=as_type<uint>(encoded),tag=word>>24u;
    if(tag>=76u && tag<=79u){
        v.normal=half3(half(tag-75u),0,0);
        if(tag==79u){
            v.tint=half3(packedColor(0x474e53u));
            v.tex=float2((float(word&16383u)-8192.f)/128.f+lateral,float((word>>16u)&255u)/16.f);
            v.normal.yz=half2(half((word>>14u)&1u),half((word>>15u)&1u));
        }else{v.tint=half3(packedColor(word));}
    }else{v.tint=half3(packedColor(uint(encoded)));}
}
vertex Surface cityVertex(constant Frame& f [[buffer(0)]],device const float4* verts [[buffer(1)]],
 device const float* bed [[buffer(2)]],device const half4* water [[buffer(3)]],
 device const uint2* instances [[buffer(4)]],uint id [[vertex_id]],uint draw [[instance_id]]) {
  Surface v={};
  if(draw==0 || draw>=2050u){
    // Direct shadow and preview draws use instance zero. The indirect mesh
    // draw starts after land, water and sky. Clip its partial final batch.
    if(draw!=0){
      uint2 span=instances[draw-2u];
      if(id>=span.y){v.pos=float4(0,0,-1,1);return v;}
      id+=span.x;
    }
    float4 a=verts[id];v.world=a.xyz;
    if(a.w<0){
      uint code=uint(-a.w);v.type=8+code%128;
      v.depth=a.y-(float(code/128)*.1f-128);
      if(draw!=0u) {
        // Civic shells use the triangle-list stream rather than the model
        // atlas. Construct one common face for all three corners so motion
        // cannot rotate the facade's UV axis via screen-space derivatives.
        uint base=id-id%3u;
        float3 origin=verts[base].xyz;
        float3 face=cross(verts[base+1u].xyz-origin,verts[base+2u].xyz-origin);
        float area=dot(face,face);
        float3 n=area>1.e-20f ? face*rsqrt(max(area,1.e-20f)):float3(0,1,0);
        v.normal=half3(n);
        v.tex=abs(n.y)>.7f ? a.xz:float2(dot(normalize(float2(-n.z,n.x)),a.xz),v.depth);
      }
    }else{paved(v,a.w,0);v.type=a.w==float(0x658256u)?216u:2u;}
  }else if(draw==2049){
    float2 uv=float2((id<<1)&2,id&2);
    v.pos=float4(uv*2-1,0,1);
    v.world=normalize(float3(f.vp[0].w,f.vp[1].w,f.vp[2].w));
    v.type=4;return v;
  }else{
    uint tile=f.flags.x>0 ? draw-1u:instances[draw-1u].x;
    uint2 xy=uint2(tile%32,tile/32)*16+uint2(id%17u,id/17u);
    uint i=xy.y*side+xy.x;
    float2 p=float2(xy)*cell-1024.0f;
    float y=bed[i];
    float4 w=float4(water[i]);v.depth=w.x;
    if(draw>1024) {
      y+=w.x+0.021f;v.type=1;v.tint=half3(w.yzw);
    }else {
      float dx=bed[i+(xy.x+1<side)]-bed[i-(xy.x>0)];
      float dz=bed[i+(xy.y+1<side?side:0)]-bed[i-(xy.y>0?side:0)];
      v.normal=half3(normalize(float3(-dx,2*cell,-dz)));
    }
    v.world=float3(p.x,y,p.y);
  }
  project(v,f);return v;
}

struct LightAtlas {depth2d<float> shadow [[id(0)]];array<texture2d<float>,47> maps [[id(1)]];depth2d<float> traffic [[id(48)]];texture2d<float> waves [[id(49)]];texture2d<float> lettering [[id(50)]];texture2d<half> survey [[id(51)]];texture2d<float> murals [[id(52)]];
  depth2d<float> block [[id(53)]],street [[id(54)]];
};

// Separable [1 2 1] PCF, with the sub-texel phase included in both
// weights and offsets. Four hardware comparisons integrate a sliding
// tent over sixteen depth texels without rotating noise between frames.
inline float filteredShadow(depth2d<float> map,float2 uv,float z,float2 slope) {
  constexpr sampler compare(coord::normalized,filter::linear,address::clamp_to_edge,compare_func::greater_equal);
  float size=float(map.get_width());
  float2 phase=fract(uv*size-.5f);
  float2 w=3.f-2.f*phase,h=4.f-w;
  float2 a=(2.f-phase)/w-1.f-phase,b=1.f+phase/h-phase;
  float2 ab=float2(a.x,b.y),ba=float2(b.x,a.y);
  float aaDepth=map.sample_compare(compare,uv+a/size,z+dot(a,slope));
  float abDepth=map.sample_compare(compare,uv+ab/size,z+dot(ab,slope));
  float baDepth=map.sample_compare(compare,uv+ba/size,z+dot(ba,slope));
  float bbDepth=map.sample_compare(compare,uv+b/size,z+dot(b,slope));
  return (w.x*(w.y*aaDepth+h.y*abDepth)+h.x*(w.y*baDepth+h.y*bbDepth))*.0625f;
}

// Tilt each comparison plane with the geometric surface. Bump map
// detail affects lighting, not the location of the shadow's edge.
inline float2 shadowSlope(float3 n,constant float4x4& light,float width,float depth) {
  float3 q=(light*float4(n,0.f)).xyz;
  float incident=q.z*depth;
  float2 slope=q.xy*float2(-width,width)/copysign(max(.18f,abs(incident)),incident);
  return clamp(slope,-4.f,4.f);
}
inline float directionalShade(depth2d<float> map,constant float4x4& light,float3 p,float3 n,float metres,bool outer) {
  float3 q=(light*float4(p+n*min(.14f,.36f*metres),1.f)).xyz;
  float2 uv=q.xy*float2(.5f,-.5f)+.5f;
  float2 border=min(uv,1.f-uv);
  float edge=min(min(border.x,border.y),min(q.z,1.f-q.z));
  if(edge<=0.f)return 1.f;
  float stepZ=metres/3600.f;
  if(outer) {
    // At valley scale a 2x2 grid of bilinear samples covers a full
    // texel in each direction. The view-independent offset keeps
    // the penumbra stable while zooming through the blend region.
    constexpr sampler compare(coord::normalized,filter::linear,address::clamp_to_edge,compare_func::greater_equal);
    float cosine=max(.16f,abs((light*float4(n,0.f)).z*3600.f));
    float slope=sqrt(saturate(1.f-cosine*cosine))/cosine;
    float z=q.z+clamp(.64f+1.44f*slope,1.24f,5.5f)*stepZ;
    float2 shift=float2(.5f,-.5f)/float(map.get_width());
    float value=(map.sample_compare(compare,uv+shift.xx,z)+map.sample_compare(compare,uv+shift.xy,z)+
                 map.sample_compare(compare,uv+shift.yx,z)+map.sample_compare(compare,uv+shift.yy,z))*.25f;
    return mix(1.f,value,smoothstep(.002f,.108f,edge));
  }
  float2 slope=shadowSlope(n,light,.5f*metres*float(map.get_width()),3600.f);
  float bias=.42f+min(4.9f,abs(slope.x)+abs(slope.y));
  return filteredShadow(map,uv,q.z+bias*stepZ,slope*stepZ);
}
inline float staticShade(constant LightAtlas& atlas,constant Frame& f,float3 p,float3 n) {
  // The blend follows the focus continuously, even while the cached
  // light-space projections move in discrete, texel-aligned steps.
  if(f.shadowBlend.y<=0.f)
    return directionalShade(atlas.shadow,f.light,p,n,f.shadowStep.x,true);
  float d=length(p-f.focalPoint.xyz);
  float2 weights=(1.f-smoothstep(.48f,.75f,d*f.shadowBlend.xz))*f.shadowBlend.yw;
  if(weights.y>=1.f)
    return directionalShade(atlas.street,f.streetLight,p,n,f.shadowStep.z,false);
  float shade=directionalShade(atlas.block,f.blockLight,p,n,f.shadowStep.y,false);
  if(weights.x<1.f)
    shade=mix(directionalShade(atlas.shadow,f.light,p,n,f.shadowStep.x,true),shade,weights.x);
  else if(weights.y>0.f)
    shade=mix(shade,directionalShade(atlas.street,f.streetLight,p,n,f.shadowStep.z,false),weights.y);
  return shade;
}
constexpr sampler tile(filter::linear,mip_filter::linear,address::repeat,max_anisotropy(4));
constexpr sampler foliage(filter::linear,mip_filter::linear,address::clamp_to_edge);
__attribute__((always_inline)) inline float seed2(float2 p){
  float3 p3=fract(p.xyx*float3(.1031f,.1030f,.0973f));
  p3+=dot(p3,p3.yzx+33.33f);return fract((p3.x+p3.y)*p3.z);
}
__attribute__((always_inline)) inline float fb(float2 p) {
  float2 i=floor(p),a=fract(p);a=a*a*(3.f-2.f*a);
  float2 ix=float2(i.x,i.x+1.f),iy=float2(i.y,i.y+1.f);
  float2 px=fract(ix*.1031f),py=fract(iy*.1030f),pz=fract(ix*.0973f);
  float4 x=px.xyxy,y=py.xxyy,z=pz.xyxy;
  float4 d=fma(z,x+33.33f,fma(y,z+33.33f,x*(y+33.33f)));
  float4 h=fract(((x+d)+(y+d))*(z+d));
  float2 m=mix(h.xz,h.yw,a.x);
  return mix(m.x,m.y,a.y);
}
// The camera can occupy the canopy on zoom-in or follow. Fade a blocking
// tree as one object. Shadow casters, construction previews and outcrops
// are unaffected, as are trees behind the point under inspection.
inline float treeCoverage(float4 tree,constant Frame& f){
  float r=f.focalPoint.w;
  if(f.flags.x>0 || tree.w<=0 || r>90.f || r<.7f)return 1.f;
  float3 eye=f.eyeTime.xyz;
  float3 sight=f.focalPoint.xyz-eye;
  float3 mid=tree.xyz+float3(0,.61f*tree.w,0);
  float along=dot(mid-eye,sight)/max(r,.001f);
  float at=clamp(along,0.f,r*.906f);
  float3 ray=eye+sight*(at/r);
  float2 sep=float2(length(ray.xz-tree.xz),max(0.f,abs(mid.y-ray.y)-tree.w*.237f));
  float spread=tree.w*.364f+min(4.f,at*.291f);
  float front=1.f-smoothstep(.817f*r,.971f*r,along);
  float density=1.f-smoothstep(.91f*spread,spread*1.27f+.447f,length(sep));
  return 1.f-smoothstep(.118f,1.f,density*front*(1.f-smoothstep(52.f,90.f,r)));
}
inline float3 fireDose(float2 p,device const uint *map,float height=-1.e5f) {
  int2 xy=clamp(int2(floor(p/256.f))+64,0,127);
  uint start=map[xy.x+xy.y*128];
  if(!start)return 0;
  uint count=map[start++];
  float3 result=0;
  float edge=.92f+.26f*(fb(p*.111f)-.4f)+.13f*(fb(p*.847f)-.5f);
  for(uint i=0;i<count;++i,start+=11u){
    float2 d=(p-float2(as_type<float>(map[start]),as_type<float>(map[start+1])))*as_type<float>(map[start+2]);
    float weight=1.f-smoothstep(.28f,edge,length(d));
    float heat=as_type<float>(map[start+4]);
    result.xy=max(result.xy,float2(as_type<float>(map[start+3]),heat)*weight);
    if(heat>.01f && height>-1.e4f && weight>0.f) {
        float glow=0;
        for(uint h=5;h<=8;h+=3){
            float3 delta=float3(p.x,height,p.y)-float3(as_type<float>(map[start+h]),as_type<float>(map[start+h+1]),as_type<float>(map[start+h+2]));
            delta.y-=2.3f;
            float intensity=26.f/(26.f+dot(delta,delta));
            glow+=intensity*intensity;
        }
        result.z+=min(1.f,glow)*heat*weight;
    }
  }
  return result;
}
// SURF pages are shared by the central mesh and the regional clipmap. The
// sentinel avoids a table lookup for unpainted maps, even in the day pass.
inline uint surveyInk(device const uint* pages,float2 pos){
  if(!pages[0] || any(abs(pos)>=16384.f))return 0;
  uint2 cell=min(uint2((pos+16384.f)*.5f),uint2(16383u));
  uint offset=pages[1+(cell.x>>7)+128*(cell.y>>7)];
  return offset ? pages[offset+(cell.x&127u)+128*(cell.y&127u)]:0;
}
inline bool pavedGround(device const uint* pages,float2 point) {
  uint cover=surveyInk(pages,point)&15u;
  return cover!=0u && cover!=6u;
}
struct TreePayload {
  float4 base[32];
  float4 params[32]; // x=seed, y=coverage, z=leafSpan, w=damage
  half2 lod[32];     // growth of detail groups, projected tree height
  ushort flags[32];  // bits 0..7=retained groups, bit 8=compactBark
  ushort entry[800]; // bits 8..12=item index, bits 0..7=local mesh group
};
// Project a conservative height in internal pixels. Small trees retain all
// their foliage; subpixel bark and boughs share the first crown mesh group.
__attribute__((always_inline)) inline float treePixels(float4 tree,constant Frame& f){
  if(tree.w<=0.f || f.flags.x>0.f)return 1024.f;
  float distance=cameraClip(tree.xyz-f.eyeTime.xyz,f).w-tree.w;
  float focal=length(float3(f.vp[0].y,f.vp[1].y,f.vp[2].y))*(.5f*f.size.y);
  return min(1024.f,tree.w*focal/max(distance,.001f));
}
// Each level retains a prefix of the next finer crown. New cards grow
// inside the existing dispatch distance, so no extra meshlets are needed.
struct CrownLOD {uint groups,retained;float growth;};
inline CrownLOD crownBand(float d2,float radius,uint groups,uint retained) {
  return {groups,retained,1.f-smoothstep(.44f*radius*radius,radius*radius,d2)};
}
inline CrownLOD crownLevel(float d2,bool regional,bool shadow) {
  if(regional) {
    if(shadow)return {2u,2u,1.f};
    if(d2<48.f*48.f)return crownBand(d2,48.f,22u,12u);
    if(d2<115.f*115.f)return crownBand(d2,115.f,12u,7u);
    if(d2<190.f*190.f)return crownBand(d2,190.f,7u,4u);
    if(d2<520.f*520.f)return crownBand(d2,520.f,4u,2u);
    if(d2<1040.f*1040.f)return crownBand(d2,1040.f,2u,1u);
    return {1u,1u,1.f};
  }
  if(shadow)return {3u,3u,1.f};
  if(d2<50.f*50.f)return crownBand(d2,50.f,24u,14u);
  if(d2<100.f*100.f)return crownBand(d2,100.f,14u,8u);
  if(d2<220.f*220.f)return crownBand(d2,220.f,8u,5u);
  if(d2<450.f*450.f)return crownBand(d2,450.f,5u,3u);
  if(d2<850.f*850.f)return crownBand(d2,850.f,3u,2u);
  return {2u,2u,1.f};
}
inline float sprigHeight(uint branch) {
  // Nearly one full vertical sweep per 16-card group. The small phase
  // shift interleaves subsequent sweeps without moving earlier branches.
  return fract((float(branch)+.5f)*.0616f);
}
constant float kBranchPow[25]={
  1.f,1.f,0.77378249f,0.66598606f,0.59873933f,0.55129123f,0.51532835f,0.48675871f,
  0.46329403f,0.44353741f,0.42657951f,0.41179845f,0.39875206f,0.38711587f,0.37664536f,0.36715227f,
  0.3584888f,0.35053703f,0.34320149f,0.33640403f,0.33007976f,0.32417449f,0.31864244f,0.31344453f,0.30854738f
};
__attribute__((always_inline)) inline float branchSpan(CrownLOD lod,float seed){
  // Keep the original density curve, weighted by the actual card area.
  float active=float(lod.retained)+float(lod.groups-lod.retained)*lod.growth*lod.growth;
  uint lo=uint(active);
  return (seed<.33f?.68f:.55f)*mix(kBranchPow[lo],kBranchPow[min(24u,lo+1u)],fract(active));
}
[[object,max_total_threads_per_threadgroup(32)]]
void treesObject(object_data TreePayload& data [[payload]],mesh_grid_properties grid,
 constant Frame& frame [[buffer(0)]],device const float4* forest [[buffer(1)]],
 constant uint4& countInfo [[buffer(2)]],device const float4* plantings [[buffer(3)]],device const uint* fires [[buffer(7)]],device const uint* cover [[buffer(8)]],
 uint lane [[thread_index_in_simdgroup]],uint3 id [[threadgroup_position_in_grid]]) {
  uint idx=id.x*32u+lane;
  bool keep=false;
  CrownLOD lod={};
  uint mg=0u;
  float pixels=0.f;
  bool compactBark=false;
  float4 tree=0.f;
  float seed=0.f,coverage=0.f,leafSpan=0.f,damage=0.f;
  if(idx<countInfo.x){
    tree=forest[idx];
    float4 planted=idx<countInfo.y ? plantings[idx]:float4(0,1,0,0);
    tree.w*=planted.y;
    float3 delta=frame.eyeTime.xyz-tree.xyz;
    float d2=dot(delta,delta);
    bool inView=frame.flags.x>0 ? visibleLight(tree.xyz,abs(tree.w)*1.5f,frame)
                                : (d2<=2200.f*2200.f && visible(tree.xyz,abs(tree.w)*1.5f,frame));
    if(inView && idx>=countInfo.y && !countInfo.z && pavedGround(cover,tree.xz))inView=false;
    if(inView){
      if(tree.w>0.f) {
        if(frame.flags.x==0.f)tree.w*=1.f-smoothstep(1940.f*1940.f,2200.f*2200.f,d2);
        lod=crownLevel(d2/(frame.atmosphere.x*frame.atmosphere.x),false,frame.flags.x>0.f);
      }
      coverage=treeCoverage(tree,frame);
      if(coverage>=.005f){
        seed=seed2(tree.xz);
        if(planted.x>0.f) seed=planted.x<1.5f ? seed*.329f:.331f+seed*.669f;
        damage=frame.foliage.w>0.f && tree.w>0.f ? fireDose(tree.xz,fires).x:0.f;
        damage=max(damage,planted.z);
        leafSpan=branchSpan(lod,seed);
        pixels=treePixels(tree,frame);
        compactBark=pixels<16.f;
        mg=lod.groups+(compactBark?0u:1u);
        keep=tree.w!=0.f;
      }
    }
  }
  uint slot=simd_prefix_exclusive_sum(keep?1u:0u);
  uint meshAdd=keep?mg:0u;
  uint meshOffset=simd_prefix_exclusive_sum(meshAdd);
  uint meshTotal=simd_sum(meshAdd);
  if(keep){
    data.base[slot]=tree;
    data.params[slot]=float4(seed,coverage,leafSpan,damage);
    data.lod[slot]=half2(lod.growth,pixels);
    data.flags[slot]=ushort(lod.retained|(compactBark?0x100u:0u));
    for(uint k=0u;k<mg;++k) data.entry[meshOffset+k]=ushort((slot<<8u)|k);
  }
  if(lane==0u) grid.set_threadgroups_per_grid(uint3(meshTotal,1,1));
}
[[object,max_total_threads_per_threadgroup(32)]]
void outlandTrees(object_data TreePayload& data [[payload]],mesh_grid_properties grid,
 constant Frame& f [[buffer(0)]],device const int4* pages [[buffer(1)]],
 device const float* atlas [[buffer(2)]],device const float* valley [[buffer(3)]],
 device const float* detail [[buffer(4)]],device const uint* mask [[buffer(5)]],
 device const uint* changes [[buffer(6)]],device const uint* fires [[buffer(7)]],device const uint* cover [[buffer(8)]],
 uint lane [[thread_index_in_simdgroup]],uint3 id [[threadgroup_position_in_grid]]) {
  int4 info=pages[id.y];
  if(info.x>=16384 || info.y<8) {
    if(lane==0u) grid.set_threadgroups_per_grid(uint3(0));
    return;
  }
  uint cellIdx=id.x*32u+lane;
  bool keep=false;
  CrownLOD lod={};
  uint mg=0u;
  float pixels=0.f;
  bool compactBark=false;
  float4 base=0.f;
  float seed=0.f,coverage=0.f,leafSpan=0.f,damage=0.f;
  if(cellIdx<484u){
    uint page=uint(info.x);
    float2 source=float2(page%128,page/128)*256.f-16384.f;
    float2 origin=source+(float2(info.w%9,info.w/9)-4.f)*256.f;
    float2 cell=float2(cellIdx%22u,cellIdx/22u);
    float2 jitter=float2(seed2(origin+cell),seed2(origin+cell.yx+19));
    float2 p=origin+(cell+.08+jitter*.84f)*(256.f/22.f);
    float2 dEye=p-f.eyeTime.xz;
    if(dot(dEye,dEye)<=1880.f*1880.f && jitter.x>=max(.02f,1.f-.78f*f.season.w)){
      uint2 coord=min(uint2((p+17408.f)*.125f),uint2(4351));
      uint occupancy=coord.y*4352+coord.x;
      if((mask[occupancy>>5]&(1u<<(occupancy&31)))==0 && !pavedGround(cover,p)){
        float slope=fb(p/106.f)*.76+fb(p/48.f)*.24;
        if(slope>=.55f+(.18f*(1-f.season.w))){
          float2 samplePoint=p;
          float density=1.f;
          if(info.w!=40){
            // Inverse of regionalVertex's skirt. Do not copy tree patterns
            // across the boundary or read past the last surveyed cell.
            float2 run=max(abs(p)-16384.f,0.f);
            float2 inset=2.f*run/(1.f+sqrt(1.f+(60.f/256.f)*run));
            samplePoint=select(p,sign(p)*(16384.f-inset),run>0.f);
            density=1.f-smoothstep(460.f,1020.f,length(run));
          }
          float h=regionalElevation(samplePoint,source,info.z,atlas,valley,detail,changes);
          if(h>=1.35f){
            float size=4.6f+seed2(p+13.f)*9.8f;
            float3 root=float3(p.x,h-.35f,p.y);
            float3 delta=root-f.eyeTime.xyz;
            float d2=dot(delta,delta);
            bool inView=d2<1880.f*1880.f && (f.flags.x>0 ? visibleLight(root,size*1.3f,f):visible(root,size*1.3f,f));
            if(inView){
              float fade=d2>1560.f*1560.f ? 1.f-smoothstep(1560.f,1880.f,sqrt(d2)):1.f;
              base=float4(root,size*fade*density);
              coverage=treeCoverage(base,f);
              if(coverage>=.005f){
                d2/=f.atmosphere.x*f.atmosphere.x;
                lod=crownLevel(d2,true,f.flags.x>0.f);
                seed=seed2(p);leafSpan=branchSpan(lod,seed);
                damage=f.foliage.w>0.f && info.w==40?fireDose(p,fires).x:0.f;
                pixels=treePixels(base,f);
                compactBark=pixels<16.f;
                mg=lod.groups+(compactBark?0u:1u);
                keep=base.w>0.f;
              }
            }
          }
        }
      }
    }
  }
  uint slot=simd_prefix_exclusive_sum(keep?1u:0u);
  uint meshAdd=keep?mg:0u;
  uint meshOffset=simd_prefix_exclusive_sum(meshAdd);
  uint meshTotal=simd_sum(meshAdd);
  if(keep){
    data.base[slot]=base;
    data.params[slot]=float4(seed,coverage,leafSpan,damage);
    data.lod[slot]=half2(lod.growth,pixels);
    data.flags[slot]=ushort(lod.retained|(compactBark?0x100u:0u));
    for(uint k=0u;k<mg;++k) data.entry[meshOffset+k]=ushort((slot<<8u)|k);
  }
  if(lane==0u) grid.set_threadgroups_per_grid(uint3(meshTotal,1,1));
}
using TreeMesh=metal::mesh<Surface,void,76,80,topology::triangle>;
using Quad16Mesh=metal::mesh<Surface,void,64,32,topology::triangle>;
using CivicMesh=metal::mesh<Surface,void,60,20,topology::triangle>;
template<typename Mesh>
inline void quadIndices(Mesh m,uint base,uint a,uint b,uint c,uint d){
  m.set_index(base,a);m.set_index(base+1,b);m.set_index(base+2,c);
  m.set_index(base+3,b);m.set_index(base+4,d);m.set_index(base+5,c);
}
[[mesh,max_total_threads_per_threadgroup(64)]]
void treesMesh(object_data const TreePayload& data [[payload]],TreeMesh out,
 constant Frame& f [[buffer(0)]],uint tid [[thread_index_in_threadgroup]],uint3 group [[threadgroup_position_in_grid]]) {
  ushort packed=data.entry[group.x];
  uint item=packed>>8u,localGroup=packed&0xFFu;
  float4 tree=data.base[item];
  float3 rootPosition=renderOrigin(tree.xyz,f);
  float4 params=data.params[item];
  uint flags=data.flags[item];
  uint retained=flags&0xFFu;
  float sprigGrowth=float(data.lod[item].x),pixels=float(data.lod[item].y);
  bool compactBark=(flags&0x100u)!=0u;
  float height=abs(tree.w),seed=params.x,treeCov=params.y,treeLeafSpan=params.z,treeDamage=params.w;
  Surface v={};v.tint=half3(1);
  bool evergreen=seed<.33;
  float2 lean=float2(seed-.5f,fract(seed*7)-.5f)*.13f;
  const bool fused=compactBark && localGroup==0u;
  if(fused && tid<12u) {
    // Three four-sided rings, with the same base, taper and lean as the
    // detailed trunk. In the far field a branch is <0.4 input pixels wide.
    uint ring=tid/4u,i=tid%4u;
    float2 normal=i==0u?float2(1,0):i==1u?float2(0,1):i==2u?float2(-1,0):float2(0,-1);
    float h=ring==0u?-.075f:ring==1u?.125f:.86f;
    float radius=ring==0u?.038f:ring==1u?.021f:.004f;
    float2 offset=normal*radius+lean*h;
    Surface bark={};bark.type=3;bark.tint=half3(1);bark.depth=treeCov;
    bark.world=rootPosition+height*float3(offset.x,h,offset.y);
    bark.normal=half3(normal.x,0,normal.y);bark.tex=float2(float(i)*.25f,h*4.f);
    projectRelative(bark,f);out.set_vertex(64+tid,bark);
    if(ring<2u){
      uint start=64u+tid,next=64u+ring*4u+((i+1u)&3u);
      quadIndices(out,96u+6u*tid,start,next,start+4u,next+4u);
    }
  }
  if(!compactBark && localGroup==0u){
    // Tapered trunk and branch whorls; rock outcrops share the meshlet dispatch.
    bool rock=tree.w<0;
    if(tid==0)out.set_primitive_count(rock?80u:52u);
    if(rock){
      if(tid>=48)return;
      uint ring=tid/8,i=tid%8;
      float a=6.2831853f*i/8+seed*7;
      float t=float(ring)/5;
      float3 normal=float3(cos(a)*sin(t*3.14159265),-cos(t*3.14159265),sin(a)*sin(t*3.14159265));
      v.world=rootPosition+height*normal*float3(.85,.61,.69)*(.83+.26*seed2(tree.xz+float2(i,ring)));
      v.normal=half3(normal);v.type=7;
      if(ring<5){uint j=ring*8+(i+1)%8;quadIndices(out,tid*6,tid,j,tid+8,j+8);}
    }else{
      if(tid<24){
        uint ring=tid/6,i=tid%6;
        float a=6.2831853f*i/6+seed*7;
        float t=ring==0?-.075f:ring==1?.125f:ring==2?.43f:.86f;
        float2 normal=float2(cos(a),sin(a));
        float rad=ring==0?.038f:ring==1?.021f:ring==2?.015f:.004f;
        float2 dx=normal*rad+lean*t;
        v.world=rootPosition+height*float3(dx.x,t,dx.y);v.normal=half3(normal.x,0,normal.y);v.type=3;
        v.tex=float2(float(i)/6,t*4);
        if(ring<3){uint j=ring*6+(i+1)%6;quadIndices(out,tid*6,tid,j,tid+6,j+6);}
      }else{
        if(tid>=56)return;
        uint limb=(tid-24)>>2,k=tid&3u;
        float2 dir=0;
        float3 root=0,end=0;
        if(k==0u){
          float h=.23f+.43f*limb*.125f;
          float a=2.399963f*limb+seed*11.f;
          dir=float2(cos(a),sin(a));
          root=float3(lean.x*h,h,lean.y*h);
          end=root+float3(dir.x*(evergreen?.19f:.24f),evergreen?.08f:.23f,dir.y*(evergreen?.19f:.24f));
        }
        dir=quad_broadcast(dir,0);
        root=quad_broadcast(root,0);
        end=quad_broadcast(end,0);
        float radius=(k<2u?.012f:.004f)*smoothstep(16.f,28.f,pixels);
        float s=((k&1u)==0u ? -1.f:1.f)*radius;
        v.world=rootPosition+height*((k<2u?root:end)+float3(-dir.y*s,0,dir.x*s));
        v.type=3;v.normal=half3(0,1,0);v.tex=float2(k&1u,k>>1u);
        if(k==0u){
          // A bark ribbon tapers towards the crown.
          uint b=108+limb*6;
          quadIndices(out,b,tid,tid+1,tid+2,tid+3);
        }
      }
    }
  }else{
    uint branch=(compactBark?localGroup:localGroup-1u)*16+(tid>>2),k=tid&3u;
    float t=sprigHeight(branch);
    float rand=seed2(tree.xz+float2(branch,.67f));
    float2 dir=0;
    float3 branchDir=0,wing=0,center=0;
    if(k==0u){
      float a=2.39996323f*branch+seed*11.f;
      dir=float2(cos(a),sin(a));
      float h=evergreen?.18f+.79f*t:.31f+.65f*t;
      float width=evergreen?.29f*pow(1.f-t,.72f):.375f*sqrt(max(.0f,1.f-(2.f*t-1.f)*(2.f*t-1.f)));
      width*=.63f+.48f*rand;
      branchDir=normalize(float3(dir.x,.26f+.6f*rand,dir.y));
      float3 lateral=float3(-dir.y,0,dir.x);
      float spin=fract(rand*17.93f)*3.14159265f;
      wing=cos(spin)*lateral+sin(spin)*cross(lateral,branchDir);
      center=float3(lean.x*h,h,lean.y*h)+float3(dir.x*width*.74f,0,dir.y*width*.74f);
    }
    dir=quad_broadcast(dir,0);
    branchDir=quad_broadcast(branchDir,0);
    wing=quad_broadcast(wing,0);
    center=quad_broadcast(center,0);
    // Fade occluders by thinning entire sprigs. Correlated screen-door
    // alpha across many overlapping cards left a conspicuous bright grid
    // on a dark canopy with a street light or glass lobby behind it.
    float weight=treeCov<.997f ? faststep(.0f,.223f,treeCov-
        .777f*fract(rand*97.47f+seed*7.477f)):1.f;
    if(branch>=retained*16u)weight*=sprigGrowth;
    float scale=treeLeafSpan*weight;
    float2 uv=float2(k&1u,k>>1u);
    // Leaf-off replaces each broadleaf card with a tapered fork attached
    // to one of the trunk whorls. The shadow and lit passes share geometry.
    float live=evergreen?1.f:saturate(1.12f*f.foliage.x+.18f*(seed-.64f));
    live*=1.f-smoothstep(.16f,.77f,treeDamage);
    bool twig=rand>.025f*(1.f-treeDamage)+.975f*live;
    float variation=rand;
    if(twig){
      float3 p0=0,p1=0,up=0;
      if(k==0u){
        uint limb=branch&7u;
        float root=.23f+.43f*limb*.125f;
        float a0=2.399963f*limb+seed*11.f;
        float2 ray=float2(cos(a0),sin(a0));
        float reach=.22f+.78f*fract(rand*6.65f);
        p0=float3(lean.x*root,root,lean.y*root)+float3(ray.x*.24f,.23f,ray.y*.24f)*reach;
        float2 growth=normalize(ray*.75f+dir*.86f);
        p1=p0+float3(growth.x,.24f+.96f*t,growth.y)*(.055f+rand*.087f);
        // Side shoots originate on the same secondary stave.
        if((branch&24u)!=0u) {
          uint parent=branch&~24u;
          float phase=2.39996323f*float(parent)+seed*11.f;
          float rand0=seed2(tree.xz+float2(parent,.67f));
          float part=.22f+.78f*fract(rand0*6.65f);
          float3 stem=float3(lean.x*root,root,lean.y*root)+float3(ray.x*.24f,.23f,ray.y*.24f)*part;
          float2 bias=normalize(ray*.75f+float2(cos(phase),sin(phase))*.86f);
          p0=stem+float3(bias.x,.24f+.96f*sprigHeight(parent),bias.y)*(.055f+rand0*.087f)*(.43f+rand*.56f);
          p1=p0+float3(dir.x,.28f+1.06f*t,dir.y)*(.038f+rand*.049f);
        }
        up=normalize(cross(normalize(p1-p0),float3(.836f,-.431f,.282f)));
      }
      p0=quad_broadcast(p0,0);p1=quad_broadcast(p1,0);up=quad_broadcast(up,0);
      float radius=weight*(.0023f-.00192f*uv.y)*(1.17f-.57f*rand)*((branch&24u)? .66f:1.1f);
      radius*=smoothstep(18.f,52.f,pixels);
      v.world=rootPosition+height*(mix(p0,p1,uv.y)+up*(2.f*uv.x-1.f)*radius);
      if(f.flags.x==0.f) v.normal=half3(normalize(cross(up,p1-p0)));
      v.tex=uv;v.type=3;
    }else{
      // The material contains several unconnected branches and padded
      // islands. Use a single sprig per card and keep the proportions of
      // the scanned leaves. Vary width and tilt across the crown.
      float width=evergreen?.489f:.525f;
      scale*=.886f+.249f*fract(rand*31.91f);
      float3 q=center+branchDir*(uv.y-.5f)*scale+wing*(uv.x-.5f)*scale*width;
      v.world=rootPosition+height*q;
      if(f.flags.x==0.f) {
        // As individual sprigs become unresolved, keep the crown's radial
        // lighting and reduce the random tilt, tint and leaf normal together.
        float detail=faststep(2.f,16.f,pixels*scale*width);
        v.depth=detail;
        variation=mix(.5f,rand,detail);
        v.normal=half3(normalize(float3(dir.x*.68f,.2f+t,dir.y*.68f)+(.3f*detail)*wing));
      }
      v.tex=evergreen?float2(.026f+uv.x*.199f,.431f-uv.y*.41f):
                      float2(.006f+uv.x*.405f,.984f-uv.y*.969f);
      v.type=evergreen?6:5;
    }
    if(f.flags.x==0.f){
      float gain=(.74f+.35f*variation)*(.65f+.45f*t);
      float3 tint=evergreen?float3(.845f,.987f,.891f):mix(float3(.686,.804,.671),float3(1.148f,1.026f,.994f),seed);
      v.tint=half3(tint*gain);
    }
    if(tid==0)out.set_primitive_count(fused?48u:32u);
    if(k==0)quadIndices(out,(tid>>2)*6,tid,tid+1,tid+2,tid+3);
  }
  if(v.type==3) v.depth=treeCov;
  projectRelative(v,f);out.set_vertex(tid,v);
}
inline void cutout(Surface in,constant LightAtlas& atlas){
  // Use the colour map's footprint for coverage as well. A sharper alpha
  // mip cuts moving pinholes into leaves once their veins are subpixel.
  float opacity=atlas.maps[in.type==6?30:27].sample(foliage,in.tex).r;
  if(opacity<(in.type==6?.145f:.29f))discard_fragment();
}
fragment void leafDepth(Surface in [[stage_in]],constant LightAtlas& atlas [[buffer(1)]]) {
  if(in.type==5||in.type==6)cutout(in,atlas);
}
struct Lit {half4 rgba [[color(0)]];half2 velocity [[color(1)]];};
// Integrate a repeating stripe across one pixel, including periods
// straddling a seam. The duty cycle is the far-field average.
inline float stripeCoverage(float phase,float footprint,float duty){
  if(footprint>=2.f)return duty;
  float width=max(footprint,.001f);
  float2 ends=fract(phase)+float2(-.5f,.5f)*width;
  float2 area=floor(ends)*duty+min(fract(ends),duty);
  return mix(saturate((area.y-area.x)/width),duty,faststep(.8f,2.f,width));
}
struct Sample {float3 rgb;float3 normal;float ao;float rough;};
inline Sample material(constant LightAtlas& atlas,int id,float2 uv){
  float3 albedo=atlas.maps[id].sample(tile,uv).rgb;
  float3 n=atlas.maps[id+1].sample(tile,uv).rgb*2-1;
  float3 orm=atlas.maps[id+2].sample(tile,uv).rgb;
  return {albedo,n,orm.r,orm.g};
}
inline Sample blendMat(Sample a,Sample b,float t){
  return {mix(a.rgb,b.rgb,t),normalize(mix(a.normal,b.normal,t)),mix(a.ao,b.ao,t),mix(a.rough,b.rough,t)};
}
inline float3 environment(constant LightAtlas& a,float3 d){
  if(d.y<=0.f)return float3(.58f,.67f,.74f);
  float2 uv=float2(atan2(d.z,d.x)*.15915494+.18,acos(clamp(d.y,.005f,1.0f))*.31830989);
  float3 hdr=a.maps[31].sample(tile,uv,level(0.7f)).rgb;
  hdr=max(finiteRGB(hdr),float3(0.f));
  hdr=hdr*1.35f/(hdr+1.12f);
  return mix(float3(.58f,.67f,.74f),saturate(hdr),faststep(0.0f,.31f,d.y));
}
__attribute__((always_inline)) inline float3 surfaceNormal(float3 N,float3 localN,float gain){
  float3 rawT=abs(N.z)<.91f ? float3(-N.y,N.x,0.f):float3(N.z,0.f,-N.x);
  float3 T=rawT*rsqrt(max(1e-12f,dot(rawT,rawT)));
  return normalize(N+gain*(T*localN.x+cross(N,T)*localN.y));
}
inline float3 shadeBRDF(float3 albedo,float3 N,float3 L,float3 V,float rough,float ao,float shadow,float spec){
  float3 diffuse=albedo*albedo;
  // Sky irradiance plus a warmer ground bounce on shaded verticals.
  float dome=.54f+.46f*clamp(N.y,-.74f,1.f);
  float3 sky=(float3(.39,.458,.55)*dome+float3(.121,.099,.076)*(1.f-saturate(N.y)))*ao;
  float nl=saturate(dot(N,L));
  float vis=shadow*nl;
  if(vis<=0.f)return sky*diffuse;
  float nv=max(.045f,dot(N,V));
  float3 H=normalize(L+V);
  float nh=saturate(dot(N,H)),vh=saturate(dot(V,H));
  float alpha=rough*rough;
  float a2=max(alpha*alpha,0.0015f);
  float x=nh*nh*(a2-1.f)+1.f;
  float k=(rough+1.f)*(rough+1.f)*.125f;
  float omk=1.f-k;
  float denom=(3.14159f*x*x)*((nl*omk+k)*(nv*omk+k));
  float grazing=1.f-vh,g2=grazing*grazing;
  float F=spec+(1.f-spec)*(g2*g2*grazing);
  float3 sun=float3(1.32f,1.19f,1.02f)*vis;
  return sky*diffuse+sun*((1.0f-F)*diffuse*ao+min(2.5f,(.25f*a2*F)/denom));
}

// Building and vehicle atlas. Surface coordinates remain local to a physical
// object in the world, the construction pass and the catalogue portrait.
struct Coating { float3 base; float3 normal; float3 glow; float ao; float rough; float spec; float3 indirect=float3(0); };

// Separate the model library from terrain, street lights (253) and
// other legacy moving agents (255).
constant uint vehicleSurface = 512u;
struct CoachVertex {float4 point,normal;};
struct AutoInstance {float4 origin,hue,motion;};
__attribute__((always_inline)) inline float2 rotate2(float2 v,float a){
    float c=cos(a),s=sin(a);
    return float2(c*v.x-s*v.y,s*v.x+c*v.y);
}
inline float3 insignia(uint id,bool alt) {
    switch(id){
        case 1:return alt?float3(.965,.959,.93):float3(.067,.096,.115);
        case 2:return alt?float3(.189,.598,.884):float3(.065,.164,.338);
        case 3:return alt?float3(.179,.595,.702):float3(.84,.106,.054);
        case 4:return alt?float3(.976,.954,.819):float3(.973,.783,.17);
        case 5:return alt?float3(.959,.767,.179):float3(.957,.941,.798);
        case 6:return alt?float3(.914,.349,.114):float3(.126,.258,.362);
        case 7:return alt?float3(.914,.954,.751):float3(.155,.162,.148);
        case 8:return alt?float3(.31,.83,.762):float3(.93,.954,.945);
        case 9:return alt?float3(.215,.187,.153):float3(.987,.929,.766);
        default:return alt?float3(.25,.33,.38):float3(.64,.69,.71);
    }
}
inline bool showKit(float joint,uint duty){
    if(joint>=0) return true;
    switch(uint(-joint)){
        case 1:return duty==2||duty==3||duty==4;
        case 2:return duty==1;
        case 3:return duty>0;
        case 4:return duty==2;
        case 5:return duty==3;
        case 6:return duty==5||duty==6||duty==7;
        case 7:return duty==0;
        default:return true;
    }
}
inline Surface roadVehicle(CoachVertex raw,AutoInstance placement,bool local){
    float4 info=placement.motion;
    float4 settings=placement.hue;
    uint duty=uint(info.x);
    float joint=raw.normal.w;
    float3 p=raw.point.xyz,n=raw.normal.xyz;
    float2 dir=float2(placement.origin.w,settings.x);
    float2 along=dir;
    bool carriageLeaf=joint>=1016.f && joint<1024.f;
    if(!local && ((joint>=18.f && joint<=21.f) || carriageLeaf)) {
        // Plug the door outward before sliding the two leaves apart.
        // Apply this before the bellows transform so the rear doors follow the car.
        uint bit=uint(max(0.f,joint-1016.f))>>1u;
        uint mask=uint(abs(info.w));
        bool enabled=(!carriageLeaf || (mask & (1u<<bit))) && info.z*p.x>0.f;
        float progress=enabled ? float((uint(abs(info.z))>>10u)&255u)/255.f:0.f;
        float width=carriageLeaf ? ((mask&16u)?.95f:1.291f):(joint<20.f?1.25f:1.08f);
        p.x+=sign(p.x)*.061f*smoothstep(0.f,.34f,progress);
        p.z+=((uint(joint)&1u) ? .493f:-.493f)*width*smoothstep(.17f,1.f,progress);
    }else if(!local && joint==11 && (settings.w>46.f || info.w>1023.f)) {
        const bool transport=info.w>1023.f;
        float retract=transport?saturate((fract(info.x)-.5f)/.386f):smoothstep(46.f,66.f,settings.w);
        p.y=mix(p.y,transport?3.84f:2.3f,retract);
        p.x*=mix(1.f,.158f,retract);
        p.z*=mix(1.f,.89f,retract);
    }else if(!local && joint==13.f){
        const float side=p.x<0.f?-1.f:1.f;
        const float2 center=float2(side*32.405f,6.35f);
        const float angle=side*1.529f*(1.f-smoothstep(3.f,12.4f,abs(settings.w)));
        p.xy=rotate2(p.xy-center,angle)+center;
        n.xy=rotate2(n.xy,angle);
    }else if(!local && (joint==14.f || joint==15.f)) {
        uint pivot=uint(joint==14.f?info.w:info.y);
        float2 center=float2(pivot>>11u,pivot&2047u)*(1.f/128.f);
        center.x*=sign(p.x);
        float angle=info.z*13.7f;
        p.xy=rotate2(p.xy-center,angle)+center;
        n.xy=rotate2(n.xy,angle);
    }else if(!local && joint>=100) {
        uint q=uint(joint)-100u;
        float2 center=float2(float(q&255u)*(1.f/256.f),float(q>>8)*(1.f/1024.f)-32.f);
        float phase=info.y/max(.08f,center.x);
        p.yz=rotate2(p.yz-center,phase)+center;
        n.yz=rotate2(n.yz,phase);
    }else if(!local && joint==10){
        float2 center=float2(3.005f,-7.281f);
        p.yz=rotate2(p.yz-center,info.z*68.f)+center;
        n.yz=rotate2(n.yz,info.z*68.f);
    }else if(!local && joint>=1 && joint<10){
        float2 center=0;
        if(joint>1){
            bool small=joint>=6;
            uint key=uint(joint)-(small?6u:2u);
            float size=small?info.w:1.f;
            center=float2((key&1)?1.f:-1.f,(key&2)?1.f:-1.f)*(small?float2(.376f)*size:float2(3.27f,2.41f));
        }
        float phase=info.z*(joint==1?31.f:((joint==3||joint==4||joint==7||joint==8)?-57.f:57.f));
        p.xz=rotate2(p.xz-center,phase)+center;n.xz=rotate2(n.xz,phase);
    }
    if(!local && (info.w < -3072.f || (duty==0u && info.w>0.f && fract(info.x)!=0.5f))){
        float angle=fract(info.x)*2.f-1.f;
        p.xy=rotate2(p.xy,angle);n.xy=rotate2(n.xy,angle);
    }else if(!local && info.w<0){
        bool semitrailer=info.w< -1024;
        float pivot=semitrailer?3.421f:-1.14f;
        float behind=1.f-smoothstep(-1.66f,-.61f,p.z);
        if(semitrailer){
            // Tractor wheels stay with the cab, including their wheel arches.
            // The bogie and trailer underframe rotate as a rigid second body.
            behind=joint==16.f?0.f:(joint==17.f?1.f:
                   (joint>=100.f?step(p.z,0.f):step(p.z,5.034f)));
        }
        // The rear frame yaws around a kingpin or the centre of the bellows.
        float theta=(fract(info.x)*2.f-1.f)*behind;
        float2 center=float2(0,pivot);
        p.xz=rotate2(p.xz-center,theta)+center;
        n.xz=rotate2(n.xz,theta);
        along=rotate2(dir,theta);
    }
    uint code=raw.point.w<0 ? uint(-raw.point.w):0u;
    float3 tint=packedColor(uint(max(0.f,raw.point.w)));
    if(code>=0x400000u && code<0x800000u) {
        tint=float3(float((code>>10)&1023u)/1023.f,float(code&1023u)/1023.f,float(duty));
        code=30u+((code>>20)&3u);
    }else if(code>=0x800000u) {
        tint=float3(float((code>>10)&1023u),float(code&1023u),0.f)/1023.f;
        code=27u+((code>>20)&3u);
    }
    if(code==1||code==34) tint=packedColor(uint(settings.y));
    if(code==13||code==14) tint=insignia(duty,code==14);
    if(code==35)tint=mix(float3(.895,.921,.927),packedColor(uint(settings.y)),.039f);
    if(code==36|| (duty==8u && code==14))tint=packedColor(uint(settings.y));
    if(code==12) tint=duty==2?float3(.086,.351,.924):duty==4?float3(1,.41,.02):float3(.925,.078,.064);
    if(code==16)tint=duty==1?float3(1,.75,.226):float3(.102,.128,.128);
    Surface out={};
    out.tint=half3(tint);out.type=vehicleSurface+code;
    out.tex=p.zy;out.depth=p.x;
    if(code>=37u && code<=39u){
        float occupancy=float(uint(abs(info.z))&1023u)/1023.f;
        out.tint=half3(half2(along),half(occupancy+(abs(info.z)>=262144.f?2.f:0.f)));
        out.tex=raw.point.zy;out.depth=raw.point.x;
    }
    if(code==16){
        // Text is anchored in the rigid sign housing, before articulation.
        // A rear-facing sign is read from the other side of the local X axis.
        float split=duty==1 ? -.134f:0.f;
        out.depth=raw.point.x*(raw.point.z<split ? -1.f:1.f);
        out.tex.x=info.w;
    }
    if(code==31||code==32)out.depth=settings.y;
    if(local){
        out.world=p;out.normal=half3(n);
    }else{
        float pitch=clamp(settings.z,-.245f,.245f);
        float3 axis=normalize(float3(dir.x,pitch,dir.y));
        float3 right=float3(dir.y,0,-dir.x),up=cross(axis,right);
        out.world=placement.origin.xyz+right*p.x+up*p.y+axis*p.z;
        out.normal=half3(right*n.x+up*n.y+axis*n.z);
    }
    return out;
}
inline CoachVertex unpackBody(uint4 q){
    float3 p=float3(int(q.x<<16)>>16,int(q.x)>>16,int(q.y<<16)>>16)*(1.f/2048.f);
    float finish=float((q.z>>16)|((q.w&255u)<<16))*(q.y>>31 ? -1.f:1.f);
    float2 f=float2((q.y>>16)&32767u,q.z&65535u)*float2(2.f/32767.f,2.f/65535.f)-1.f;
    float z=1-abs(f.x)-abs(f.y);
    if(z<0)f=(1.f-abs(f.yx))*select(float2(-1.f),float2(1.f),f>=0.f);
    uint joint=q.w>>8;
    if(joint>=64u && joint<1024u){
        joint-=64u;
        uint3 page=uint3(joint,joint/3u,joint/9u)%3u;
        p+=(float3(page)-1.f)*32.f;
        joint/=27u;
    }
    return {float4(p,finish),float4(normalize(float3(f,z)),float(joint)-8.f)};
}
vertex Surface autoVertex(constant Frame& f [[buffer(0)]],device const packed_uint4* vertices [[buffer(1)]],
                         device const AutoInstance* poses [[buffer(2)]],uint id [[vertex_id]],uint ix [[instance_id]]){
    AutoInstance instance=poses[ix];
    CoachVertex a=unpackBody(uint4(vertices[id]));
    if(!showKit(a.normal.w,uint(instance.motion.x)) || (a.normal.w==12.f && instance.motion.w>1023.f)){
        Surface culled={};
        culled.pos=float4(0,0,-1,1);
        return culled;
    }
    Surface v=roadVehicle(a,instance,false);
    float3 step=float3(instance.origin.w,0,instance.hue.x)*instance.hue.w*f.trafficDelta;
    projectMoving(v,f,step);
    return v;
}


// Five-by-six fleet lettering is encoded procedurally. The per-instance
// service code drives markings on curved doors, aircraft and flat panels.
constant uint routeGlyphs[38]={0x1d18c62eu,0x8c2108eu,0x1d10991fu,0x3c13063eu,0x4654be2u,0x3f0f043eu,0x1d0f462eu,0x3e111108u,0x1d17462eu,0x1d18bc2eu,0x1d18fe31u,0x3d1f463eu,0x1f08420fu,0x3d18c63eu,0x3f0f421fu,0x3f0f4210u,0x1f085e2fu,0x231fc631u,0x1c42108eu,0x210862eu,0x232a6291u,0x2108421fu,0x23bac631u,0x239ace31u,0x1d18c62eu,0x3d18fa10u,0x1d18d64du,0x3d18fa51u,0x1f07043eu,0x3e421084u,0x2318c62eu,0x2318c544u,0x2318d6aau,0x22a21151u,0x23151084u,0x3e11111fu,0x0u,0xf8000u};
constant ushort kVehicleWords[80]={
    36,36,36,36,36,36,36,36,
    29,10,33,18,36,36,36,36,
    25,24,21,18,12,14,36,36,
    22,14,13,18,12,10,21,36,
    27,14,28,12,30,14,36,36,
    25,24,28,29,36,36,36,36,
    25,10,27,12,14,21,36,36,
    15,24,24,13,36,36,36,36,
    29,27,10,23,28,18,29,36,
    32,24,27,20,28,36,36,36};
constant ushort kVehicleWordCounts[10]={0,4,6,7,6,4,6,4,7,5};
constant uint kCabLetters[4]={0x842109fu,0x231fc62eu,0x22a22a31u,0x3e42109fu};
constant uint kLedDigits[10]={0x1d18c62eu,0x1c4210c4u,0x3e26422eu,0x1f083a0fu,0x11f4a988u,0x1d183c3fu,0x1d18bc2eu,0x422221fu,0x1d18ba2eu,0x1d0f462eu};
constant uint kSaltWaterColors[8]={0x1a3853u,0x9c4431u,0x315766u,0x1c4e70u,0x535b4cu,0x204f69u,0x15504du,0x323c46u};
constant uint kFreightPaints[24]={
    0x843c28u,0x913b2du,0x1e6470u,0x285462u,0x7e4937u,0x30516du,
    0x235c58u,0x883e33u,0x944f3fu,0xbd7b33u,0x405e73u,0x386c79u,
    0x928c7du,0x9ca6a2u,0xb3b4a5u,0x606d6fu,0xb35125u,0x724636u,
    0x355872u,0xbdc4bdu,0x416158u,0x436975u,0x9a4b34u,0x694531u};
constant uint kFreightMarks[18]={12,32,21,17,21,36,29,10,36,15,12,21,26,10,36,28,12,24};
constant uint kHullFinishes[5]={307u,303u,300u,306u,300u};
constant uint kBusWord[3]={11u,30u,28u};
constant uint kRapidWord[3]={11u,27u,29u};
constant uint kStopWord[4]={28u,29u,24u,25u};
constant uint kWaitWord[4]={32u,10u,18u,29u};
constant uint kEnterWord[5]={14u,23u,29u,14u,27u};
constant float2 kGroundCorners[6]={{-1,-1},{1,-1},{1,1},{-1,-1},{1,1},{-1,1}};
inline float vehicleWord(float2 uv,uint duty,uint type,float tag) {
    uint n=type==31 ? 7u:type==32 ? 5u:uint(kVehicleWordCounts[min(9u,duty)]);
    float2 scale=float2(float(n)*6.f-1.f,6.f);
    float2 sample=uv*scale;
    float2 pitch=max(fwidth(sample),float2(.01f));
    if(n==0)return 0;
    int i=clamp(int(sample.x/6.f),0,int(n)-1);
    uint letter=kVehicleWords[int(min(9u,duty))*8+i];
    if(type==31||type==32) {
        uint number=uint(tag)*907u+uint(tag*.091f)+duty*23u+2379u;
        uint mag=i==3 ? 1000u:i==4 ? 100u:i==5 ? 10u:1u;
        if(type==32){mag=i==2?100u:i==3?10u:1u;}
        letter=i==0 ? 15u:i==1 ? (type==31?12u:37u):i==2 && type==31?36u:(number/mag)%10u;
    }
    uint glyph=routeGlyphs[letter];
    int2 p=int2(floor(sample))-int2(i*6,0);
    if(p.x<0||p.x>=5||p.y<0||p.y>=6)return 0;
    uint shift=uint((5-p.y)*5+4-p.x);
    float value=float((glyph>>shift)&1u);
    float2 transition=(.47f-abs(fract(sample)-.5f))/pitch;
    return value*clamp(min(transition.x,transition.y)+.58f,0.f,1.f);
}

inline Coating vehicleCoat(Surface in,float3 V,constant LightAtlas& atlas,float clock,float dusk) {
    uint m=in.type-vehicleSurface;
    float3 N=float3(in.normal);
    N*=rsqrt(max(1e-12f,dot(N,N)));
    if(dot(N,V)<0)N=-N;
    float3 a=float3(in.tint),E=0,indirect=0;
    float omnv=1.f-saturate(dot(N,V)),omnv2=omnv*omnv;
    float f=omnv2*omnv2;
    float r=.39f,s=.056f,ao=.92f+.08f*N.y;
    float2 uv=in.tex;
    // The horizon of the reflection includes an irregular building line,
    // bright upper sky and the dark asphalt below the sill.
    float3 ray=reflect(-V,N);
    bool needsEnv=(m==1||m==13||m==14||m==35||m==36||(m>=27u&&m<=29u)||(m>=37u&&m<=40u)||
                   m==2||m==19||m==10||m==21||m==24||m==23||m==26||m==3||m==5);
    float profile=0.f;
    float3 env=0,highlight=0;
    if(simd_any(needsEnv)){
      float azimuth=atan2(ray.x,ray.z);
      float2 lookup=float2(azimuth*.15915494+.18,acos(clamp(ray.y,.005f,1.0f))*.31830989);
      float3 sky=atlas.maps[31].sample(tile,lookup,level(1.66f)).rgb;
      sky=sqrt(sky*1.72f/(sky+1.17f))*mix(float3(1),float3(.186f,.241f,.334f),dusk);
      float skyline=floor(azimuth*13.35f);
      float horizon=seed2(float2(skyline,6))*.137f;
      profile=smoothstep(horizon-.013f,horizon+.011f,ray.y);
      float3 low=mix(float3(.18,.209,.234),float3(.273,.338,.367),saturate(ray.y*3.f+.36f));
      float skylineDetail=1.f-faststep(.03f,.21f,fwidth(ray.y));
      float rise=faststep(-.057f,.01f,ray.y);
      float frontage=seed2(float2(skyline,17));
      float windows=faststep(.32f,.71f,fract(azimuth*69.45f))*faststep(.7f,.9f,fract(ray.y*74.3f));
      low*=.81f+.19f*faststep(-.48f,-.13f,ray.y);
      low=mix(low,float3(.134,.145,.164)+.17f*frontage+windows*.11f,rise*skylineDetail);
      env=mix(low,sky,profile);
      float horizonLine=exp2(-abs(ray.y-.237f)*47.f);
      float bridge=exp2(-abs(ray.y+.061f)*52.f)*faststep(-.37f,.92f,ray.x);
      env+=float3(.319,.342,.38)*(horizonLine+bridge)*skylineDetail*(1.f-.69f*dusk);
      env+=float3(1,.738,.432)*windows*frontage*dusk*rise*(1.f-profile)*skylineDetail;
      highlight=env*env*(.57f+.6f*f)*skylineDetail;
    }
    // Broad sky reflections, small high-intensity streaks along creases
    // and a separate metallic base layer. Fade microdetail below a pixel.
    float2 scale=fwidth(uv);
    float pixel=max(scale.x,scale.y);
    float close=1.f-faststep(.012f,.047f,pixel);
    if(m>=30u&&m<=33u){
        uint duty=min(uint(round(a.z)),9u);
        float2 q=a.xy;
        if(m==31u) {
            float glyph=vehicleWord((q-float2(.11,.139))/float2(.796,.72),duty,m,in.depth);
            float box=max(abs(q.x-.5f)*2.f,abs(q.y-.5f)*2.f);
            a=mix(float3(.067,.15,.205),float3(.885,.925,.936),glyph);
            if(q.x<.067f)a=float3(.154,.586,.636);
            if(box>.965f)a=float3(.537,.577,.617);
        }else if(m==33u){
            float2 p=q*2-1;
            float border=max(abs(p.x)*.989f+max(p.y-.176f,0.f)*.973f,max(abs(p.y),-.744f*p.y+.167f*abs(p.x)));
            if(border>.94f)discard_fragment();
            float3 brass=float3(.916,.741,.334);
            float angle=atan2(p.y+.075f,p.x);
            float star=.315f+.109f*cos((angle+1.571f)*5.f);
            a=border>.796f||length(p+float2(0,.075))<star?brass:float3(.037,.123,.243);
        }else{
            float letters=vehicleWord(q,duty,m,in.depth);
            if(letters<.41f)discard_fragment();
            a=insignia(duty,false);
            if(duty==3||duty==6||duty==8)a=float3(.04,.268,.386);
            if(duty==4)a=float3(1,.97,.758);
        }
        ao=.931f;s=.049f;r=.322f;
    }else if(m==1||m==13||m==14||m==35||m==36){
        float sp=saturate(dot(ray,normalize(float3(-.18,.68,.51))));
        float sp2=sp*sp,sp4=sp2*sp2,sp8=sp4*sp4,sp16=sp8*sp8;
        float spec=sp16*sp8*sp4*sp2*sp;
        float flake=seed2(floor(float2(uv.x+in.depth*.143f,uv.y+in.depth*.691f)*741.f))-.5f;
        float micro=flake*(1.f-faststep(.0008f,.006f,pixel));
        float shoulder=faststep(.115f,.271f,ray.y)*(1.f-faststep(.39f,.694f,ray.y));
        float reflectance=clamp(.042f+.454f*f+.139f*shoulder,.0f,.757f);
        float wp=saturate(dot(ray,normalize(float3(.34f,.763f,-.46f))));
        float wp2=wp*wp,wp4=wp2*wp2;
        float wrap=wp4*wp4;
        float3 metallic=mix(float3(1.f),float3(.82f,.867f,.949f),f);
        float3 color=a*metallic*(.756f+.223f*profile+.059f*micro+.096f*wrap);
        float accent=exp2(-abs(ray.y-.458f)*71.f)*faststep(-.823f,.484f,ray.z)*close;
        a=sqrt(mix(color*color,env*env,reflectance));
        a+=.037f*spec+.024f*accent;
        E=highlight*(.087f+.218f*shoulder)+.091f*spec+.087f*accent;
        s=.107f;r=.173f+.025f*micro;
        ao*=.648f+.352f*faststep(.031f,.591f,uv.y);
        if(m==35||m==36){r=.293f;s=.079f;a*=1.f-.13f*(1.f-faststep(.34f,1.15f,uv.y));}
    }else if(m>=27u && m<=29u){
        // Black ceramic frit, printed-dot border and a depth-shifted interior
        // silhouette on the pane. No interior mesh or second transparency pass.
        float2 st=a.rg;
        bool side=m==28u;
        float2 rim=abs(st-.5f)*2.f;
        float2 edge=side ? float2(.031f,.074f):float2(.076f,.119f);
        float border=min((1-rim.x)/edge.x,(1-rim.y)/edge.y);
        float df=max(.025f,fwidth(border));
        float glass=smoothstep(.51f-df,.92f+df,border);
        float parallax=dot(V,normalize(float3(.71f,.023f,.66f)));
        float x=side ? st.x:st.y, y=side ? st.y:m==29u ? st.x:1.f-st.x;
        float2 view=float2(x-parallax*.093f,y+V.y*.156f);
        float rear=side ? .594f+.354f*smoothstep(.49f,.58f,x):m==29u ? .696f:1.f;
        float cabin=smoothstep(.12f,.26f,view.y)*(1.f-smoothstep(.648f,.819f,view.y));
        float2 seat=float2((abs(view.x-.5f)-.23f)*7.13f,(view.y-.34f)*4.73f);
        float head=1.f-smoothstep(.081f,.246f,length(max(abs(seat)-float2(.288f,.238f),0.f)));
        float torso=(1.f-smoothstep(.63f,.868f,abs(seat.x)))*(1.f-smoothstep(.19f,.27f,view.y));
        float dash=smoothstep(.211f,.249f,view.y+.072f*(view.x-.5f)*(view.x-.5f));
        float pillar=1.f-smoothstep(.009f,.061f,abs(view.x-.39f+view.y*.061f));
        float3 inside=float3(.068,.088,.103)+float3(.16,.192,.191)*cabin*dash*(1.f-.71f*max(head,torso))*(1.f-.74f*pillar);
        float gleam=mix(.37f,.736f,f);
        float3 wind=mix(inside,env*float3(.822f,.91f,.959f),gleam)*rear;
        float stipple=smoothstep(.962f,1.77f,border);
        float2 dots=fract(st*(side?float2(276,52):float2(112,175)))-.5f;
        float pattern=1.f-smoothstep(.03f,.357f,length(dots));
        glass*=1.f-(1.f-stipple)*pattern*.458f*close;
        if(m==29u){
            float copper=1.f-smoothstep(.029f,.064f,abs(fract(y*18.f)-.5f));
            wind=mix(wind,float3(.48,.284,.16),copper*close*.246f);
        }
        if(m==27u){
            wind*=1.f-.246f*smoothstep(.78f,.956f,y);
            float2 mirror=float2(x-.5f,(y-.895f)*.49f);
            float shroud=smoothstep(.041f,.051f,abs(mirror.x)+.079f*max(0.f,.91f-y));
            wind*=mix(.76f,1.f,max(shroud,1.f-smoothstep(.779f,.831f,y)));
        }
        a=mix(float3(.032f,.041f,.046f)+env*.074f,wind,glass);
        float3 transmission=inside*rear;
        indirect=(transmission*transmission*.369f+env*env*(.079f+.108f*f))*(.12f+glass*.88f);
        E=highlight*(.068f+.153f*f)*(.359f+glass*.641f);
        s=.153f;r=.122f;ao=1.f;
    }else if(m>=37u && m<=39u){
        // Saloon glazing. Three local planes (inner wall, seats, handrails)
        // shift at different rates as the viewer walks past. No alpha sorting.
        bool train=a.b>1.5f;
        float occupied=saturate(a.b-(train?2.f:0.f));
        float2 tangent=a.xy;
        float foreshorten=1.f/(.38f+.62f*abs(dot(N,V)));
        float2 view=float2(dot(V.xz,tangent),V.y)*foreshorten;
        float2 local=uv-float2(0,train?.526f:0.f);
        float2 st=local-view*.367f;
        float2 far=local-view*.963f;
        float spacing=train?.956f:.827f;
        float fade=1.f-smoothstep(.021f,.145f,pixel);
        float edge=clamp(pixel,.005f,.181f);
        float run=st.x/spacing;
        float j=floor(run);
        float center=(fract(run)-.5f)*spacing;
        float dice=seed2(float2(j,sign(in.depth)*7.611f));
        float visor=smoothstep(1.28f,1.42f,far.y)*(1.f-smoothstep(2.018f,2.095f,far.y));
        float panel=1.f-smoothstep(.391f-edge,.428f+edge,abs(fract(far.x*.623f)-.5f));
        float3 wall=mix(float3(.19,.237,.252),float3(.476,.574,.598),visor*panel);
        wall=mix(wall,float3(.397,.424,.407),smoothstep(2.12f,2.32f,far.y));
        float reading=1.f-smoothstep(.038f,.066f+edge,abs(far.y-2.285f));
        float seat=length(max(abs(float2(center,st.y-1.102f))-float2(.181f,.257f),0.f));
        float back=1.f-smoothstep(.056f-edge,.072f+edge,seat);
        float headrest=1.f-smoothstep(.056f,.083f+edge,length(max(abs(float2(center,st.y-1.401f))-float2(.146f,.048f),0.f)));
        float3 cloth=mix(float3(.09,.17,.226),float3(.133,.259,.277),dice);
        wall=mix(wall,cloth,back*fade);
        wall=mix(wall,train?float3(.41,.437,.448):cloth*1.15,headrest*fade);
        float filled=step(dice+.0001f,occupied);
        float rise=(!train && occupied>.61f && dice>.4f)?.384f:0.f;
        float wardrobe=seed2(float2(j-12.63f,sign(in.depth)*3.19f));
        float turn=wardrobe>.58f?1.f:-1.f;
        float2 head=float2(center+.046f*(dice-.46f),st.y-1.542f-.149f*(dice-.42f)-rise);
        head.x+=head.y*(wardrobe-.57f)*.31f;
        float face=length((head+float2(.011f*turn,.016f))*float2(1.f,.781f))-.103f;
        float hairline=head.y-.054f+smoothstep(-.02f,.083f,head.x*turn)*.126f;
        float hair=max(length((head-float2(.012f*turn,.021f))*float2(.994f,.82f))-.115f,-hairline);
        if(wardrobe>.731f)hair=min(hair,length((head-float2(.084f*turn,-.071f))*float2(1.f,.391f))-.055f);
        float neck=max(abs(head.x)-.053f,abs(head.y+.121f)-.063f);
        float shoulder=length(max(abs(float2(head.x,head.y+.277f))-float2(.101f,.02f),0.f))-.097f;
        float body=max(abs(head.x)-.18f-.027f*wardrobe,head.y+.281f);
        float torso=min(shoulder,body);
        float silhouette=(1.f-smoothstep(-edge,edge,min(min(face,hair),min(neck,torso))))*fade*filled;
        float3 jacket=mix(float3(.126,.222,.237),float3(.552,.404,.326),wardrobe);
        if(dice>.601f)jacket=mix(float3(.117,.157,.236),float3(.47,.474,.425),wardrobe);
        jacket*=.69f+.31f*smoothstep(-.421f,-.178f,head.y);
        float3 skin=mix(float3(.271,.189,.146),float3(.447,.323,.24),dice);
        float3 rider=mix(jacket,skin,1.f-smoothstep(-edge,edge,min(face,neck)));
        rider=mix(rider,float3(.098,.093,.084)+.064f*wardrobe,1.f-smoothstep(-edge,edge,hair));
        wall=mix(wall,rider,silhouette);
        float2 near=local-view*.17f;
        float shaft=abs(fract(near.x*.476f+.14f)-.5f);
        float rail=1.f-smoothstep(.004f,.012f+edge*.43f,shaft);
        float grab=1.f-smoothstep(.008f,.023f+edge,abs(near.y-2.181f));
        float straps=length(float2((fract(near.x*2.21f)-.5f)*.45f,near.y-2.008f));
        float hoop=1.f-smoothstep(.005f,.015f+edge,abs(straps-.051f));
        float strap=(1.f-smoothstep(.008f,.017f+edge*.45f,abs((fract(near.x*2.21f)-.5f)*.45f)))*
                    smoothstep(2.041f,2.071f,near.y)*(1.f-smoothstep(2.178f,2.207f,near.y));
        float hardware=max(rail,train?0.f:max(grab,max(strap,hoop)*close));
        float3 tube=train?float3(.582,.605,.627):float3(.803,.591,.216);
        wall=mix(wall,tube,hardware*fade);
        if(m==38u){
            // Floor and threshold behind the retracting leaves.
            wall=mix(wall,float3(.271,.29,.305),1.f-smoothstep(.58f,.73f,local.y));
            wall=mix(wall,float3(.89,.693,.229),1.f-smoothstep(.042f,.083f,abs(local.y-.36f)));
        }
        float visibility=m==38u?.84f:m==39u?.45f:.54f;
        float fresnel=m==38u?.04f:.29f+.44f*f;
        float3 tint=env*float3(.888,.989,1.034);
        float3 transmitted=wall*wall*visibility*(1.f-fresnel);
        indirect=transmitted*.54f+tint*tint*fresnel*.837f;
        a=wall*.33f;
        float lit=reading*fade*(1.f-silhouette)*(1.f-hardware*.6f);
        E=highlight*.076f+float3(.963,.927,.817)*(.91f*transmitted+.31f*lit)*dusk;
        s=m==38u?.04f:.119f;r=m==38u?.71f:.163f;
    }else if(m==40u){
        float shade=seed2(float2(floor(uv.x*1.45f),sign(in.depth)));
        a=mix(float3(.106,.164,.203),env,.334f+.3f*f);
        indirect=env*env*.195f;
        E=float3(.64,.48,.319)*smoothstep(.213f,.8f,shade)*dusk;
        s=.112f;r=.162f;
    }else if(m==2||m==19||m==10||m==21||m==24){
        float3 glass=m==10?float3(.029,.036,.049):m==19?float3(.027,.045,.057):float3(.041,.087,.107);
        float light=m==10?.106f:m==19?.26f:m==21?.68f:m==24?.143f:.348f;
        a=mix(glass,env*float3(.897,.949,1.012),min(.867f,light+.391f*f));
        float transmission=saturate(1.f-abs(dot(N,V)));
        indirect=env*env*(m==10?.014f:m==19?.09f:.124f);
        E=highlight*(.064f+.234f*transmission);
        s=.154f;r=.115f;
    }else if(m==23 || m==26){
        float streak=seed2(floor(uv*float2(61.f,638.f)));
        float3 alloy=m==23 ? float3(.408,.443,.48):float3(.233,.222,.214);
        a=mix(alloy,env,m==23?.32f:.147f)*(.946f+streak*.079f*close);
        r=m==23?.278f:.479f;s=.106f;
    }else if(m==34u){
        float3 coord=float3(in.depth,uv);
        float stitch=sin((uv.x+in.depth)*562.f)*sin(uv.y*931.f);
        float creases=sin(uv.y*134.f+cos(uv.x*52.f)+sin(coord.x*44.f));
        float textile=.88f+.038f*stitch*close+.057f*creases*close;
        a*=textile;
        ao=.873f;r=.813f;s=.029f;
    }else if(m==25 || m==22){
        float rubber=seed2(floor(uv*133.f));
        float line=fract(in.depth*48.1f+abs(fract((uv.x+uv.y)*13.31f)-.5f)*.776f);
        float groove=1-smoothstep(.071f,.236f,abs(line-.5f));
        a=float3(.084f,.091f,.093f)*(.92f+.164f*rubber-.58f*groove*close);
        ao=.73f;r=.741f;s=.027f;
    }else if(m==3||m==5){
        float chrome=m==3?.874:.446;
        a=mix(float3(.795,.819,.836),env,chrome);
        E=.221f*highlight;
        s=m==3?.27f:.165f;r=m==3?.134f:.258f;
    }else if(m==4||m==6||m==11||m==18){
        float grain=atlas.maps[15].sample(tile,uv*6.f).r;
        float tone=m==11?.024f:m==6?.138f:m==4?.123f:.155f;
        a=float3(tone,tone*1.041f,tone*1.09f)*(.79f+grain*.5f+.32f*f);
        if(m==18)a*=.97f+.09f*sin((uv.x+uv.y)*1240);
        ao=.79f;r=m==18?.36f:.645f;s=.036f;
    }else if(m==7||m==8||m==9||m==12){
        a=m==7?float3(.821,.047,.047):m==8?float3(.886,.972,1):m==9?float3(1,.422,.016):a;
        float pulse=m==12?.41f+1.32f*smoothstep(.41f,.59f,sin(clock*23.f+step(0.f,in.depth)*3.1415f)):1;
        E=a*a*(m==7?1.47f:m==12?3.1f:2.44f)*pulse;
        a*=m==7?.81f:1.f;
        s=.197f;r=.177f;
    }else if(m==17){
        float slots=smoothstep(.19f,.47f,fract(uv.y*26));
        a=float3(.058,.063,.069)+slots*.097f;r=.411f;
    }else if(m==16){
        bool cab=a.r>.5f;
        float2 uvLabel=cab ? float2(in.depth*39.25f+11.5f,uv.y):float2(in.depth*26.6f+8.5f,(uv.y-2.557f)*29.f+3.5f);
        if(cab)uvLabel.y=(uv.y-uv.x)*74.f+3.5f;
        int2 led=int2(floor(uvLabel));
        uint glyph=0;
        if(cab){
            if(led.x>=0 && led.x<23)glyph=kCabLetters[led.x/6];
        }else{
            int num=clamp(int(abs(uv.x)),1,999);
            if(led.x>=0 && led.x<17)glyph=kLedDigits[(num/(led.x<6?100:led.x<12?10:1))%10];
        }
        int y=5-led.y;
        int x=led.x%6;
        float letter=x>=0 && x<5 && y>=0 && y<6 ? float((glyph>>uint(x+y*5))&1u):0.f;
        if(cab){a*=1.f-.92f*letter;E=a*.33f;}
        else{E=float3(2.36,1.09,.163)*letter;a+=.082f*letter;}
    }else if(m==15||m==20){
        a=float3(.922,.94,.921);s=.062f;
    }
    return {a,N,E,ao,r,s,indirect};
}

// RGB444 swatches indexed by SignPaint. Zero is unbacked lettering.
constant uint signEnamel[]={0,0xa21,0x064,0x157,0x149,0x835,0xeb5,0xfec,0x078,0x842,0x548,0x321};
inline float marineMark(float2 q,uint code,constant LightAtlas& atlas) {
    constexpr sampler ink(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear);
    const float2 corner=float2(code%32u,min(31u,code/32u));
    const float2 uv=(corner+float2(q.x,1-q.y))*.03125f;
    const float lod=clamp(log2(max(.5f,max(fwidth(q.x),fwidth(q.y))*64.f)),0.f,3.4f);
    if(any(q<0.f)||any(q>=1.f))return 0;
    return atlas.lettering.sample(ink,uv,level(lod)).r;
}
inline float hatchEdge(float x,float radius,float px) {
    return 1-smoothstep(max(.0001f,radius-px),radius+px+.0001f,abs(x));
}
inline Coating saltWaterCoat(Surface in,float3 V,constant LightAtlas& atlas) {
    uint m=min(7u,in.type-300u);
    float3 N=normalize(float3(in.normal));
    if(dot(N,V)<0)N=-N;
    float2 xy=float2(in.tex.x+in.tex.y*.315f,in.depth);
    float2 dx=max(fwidth(xy),float2(.0001f));
    float nearPaint=1.f-smoothstep(.04f,.45f,max(dx.x,dx.y));
    float wash=atlas.maps[15].sample(tile,xy*float2(.27f,.042f)).r;
    float run=fb(xy*float2(1.18f,.064f))+.28f*fb(xy*float2(4.6f,.77f));
    float wear=fb(xy*float2(.055f,.27f));
    float rust=smoothstep(.751f,.94f,run)*(.16f+.49f*wash)*(.32f+.88f*wear);
    float boot=1.f-smoothstep(.08f,1.64f,in.depth+wash*.58f);
    float3 a=packedColor(kSaltWaterColors[m]);
    const float2 plate=xy/float2(8.2f,2.42f);
    float2 g=abs(fract(plate+.5f)-.5f);
    float outline=max(hatchEdge(g.x,.0026f,dx.x*.097f),hatchEdge(g.y,.006f,dx.y*.28f))*nearPaint;
    a*=.915f+.069f*wash+.055f*seed2(floor(plate))+.041f*run+.052f*wear-.09f*outline;
    a=mix(a,float3(.425f,.286f,.183f),rust*(.35f+.42f*boot));
    a=mix(a,float3(.13f,.184f,.164f),boot*.29f);
    float3 reflection=sqrt(max(float3(0),environment(atlas,reflect(-V,N))));
    float swg=1.f-saturate(dot(N,V)),swg2=swg*swg;
    a=mix(a,reflection*float3(.63f,.73f,.82f),.056f+.24f*(swg2*swg2));
    float occlusion=.92f-.19f*boot-.061f*outline;
    return {a,N,float3(0),occlusion,.433f+.095f*rust-.163f*boot,.064f};
}
inline Coating freightCoat(Surface in,float3 V,constant LightAtlas& atlas) {
    // Baked UV and an orientation-independent finish key keep paint fixed
    // to a door while the carrier turns, rather than projected from shore.
    const uint side=in.type-310u,key=uint(round(in.depth));
    const float2 q=in.tex;
    const float2 pixel=max(float2(.000001f),fwidth(q));
    float3 face=cross(dfdx(in.world),dfdy(in.world));
    float3 N=face*rsqrt(max(dot(face,face),1e-17f));
    if(dot(N,V)<0.f)N=-N;
    if(side==7u) {
        if(marineMark(q,key,atlas)<.5f)discard_fragment();
        return {float3(.832f,.845f,.803f),N,float3(0),.92f,.59f,.043f};
    }
    const bool top=side==1u||side==5u,door=side==2u,end=door||side==3u;
    const float metres=end ? 2.438f:(side>=4u ? 6.058f:12.19f);
    const float2 physical=float2(metres,top ? 2.438f:2.59f);
    const float2 uv=q*physical,texel=pixel*physical;
    const float2 edge=min(q,1.f-q)*physical;
    const float nearDetail=1.f-smoothstep(.063f,.283f,max(texel.x,texel.y));
    const float2 frame=1-smoothstep(float2(.051f,.063f),float2(.111f,.119f)+texel*.25f,edge);
    const float seam=max(frame.x,frame.y);
    float3 a=packedColor(kFreightPaints[(key^(key>>5u))%24u]);
    float3 tangent=dfdx(in.world)*dfdy(q.y)-dfdy(in.world)*dfdx(q.y);
    tangent*=rsqrt(max(1e-13f,dot(tangent,tangent)));
    tangent*=sign(dfdx(q.x)*dfdy(q.y)-dfdy(q.x)*dfdx(q.y));
    const float period=door ? .41f:(top?.352f:.282f);
    const float ridge=fract((uv.x-.081f)/period);
    const float rib=smoothstep(.06f,.19f,ridge)-smoothstep(.63f,.78f,ridge);
    const float mask=(1-seam)*nearDetail;
    const float slope=hatchEdge(ridge-.13f,.051f,.056f)-hatchEdge(ridge-.706f,.056f,.053f);
    N=normalize(N+tangent*mask*slope*(door?.215f:.459f));
    float ao=(.757f+.24f*smoothstep(.013f,.21f,min(edge.x,edge.y)))*(1-.119f*mask*(1-rib));
    const float shift=float(key&1023u)*.071f;
    float scaled=atlas.maps[15].sample(tile,uv*.82f+shift).r;
    float wash=fb(uv*float2(5.7f,.53f)+shift);
    a*=.849f+scaled*.16f+wash*.093f+.099f*mask*(rib-.5f);
    if(top) a=mix(a,float3(.714f,.685f,.636f),.125f+.147f*scaled);
    float wear=nearDetail*smoothstep(.616f,.84f,wash)*(frame.x+.72f*frame.y+.18f);
    a=mix(a,float3(.43f,.273f,.178f),wear);
    float hardware=0;
    if(door) {
        float x=abs(uv.x-1.219f);
        float rods=max(hatchEdge(x-.224f,.024f,texel.x),hatchEdge(x-.946f,.024f,texel.x));
        float seam=hatchEdge(x,.034f,texel.x);
        hardware=nearDetail*max(rods,hatchEdge(uv.y-1.06f,.043f,texel.y)*hatchEdge(x-.58f,.31f,texel.x));
        a*=1-.81f*seam*nearDetail;
        if(q.x>.55f && q.x<.84f && q.y>.615f && q.y<.69f) a=mix(a,float3(.78f,.793f,.74f),nearDetail);
        if(abs(q.x-.71f)+abs(q.y-.39f)<.061f) a=mix(a,float3(.897f,.677f,.204f),nearDetail);
    }else if(!top && !end) {
        float2 emblem=(uv-float2(.545f,.93f))/float2(.64f,.76f);
        uint company=3u*((key^(key>>5u))%6u);
        float badge=marineMark(emblem,kFreightMarks[company],atlas);
        badge=max(badge,marineMark(emblem-float2(1.046f,0),kFreightMarks[company+1],atlas));
        badge=max(badge,marineMark(emblem-float2(2.092f,0),kFreightMarks[company+2],atlas));
        if(key%8u==0u)badge=0;
        if(key%7u==0u)badge=max(badge,hatchEdge(emblem.x-1.33f,.44f,texel.x)*hatchEdge(emblem.y-.5f,.047f,texel.y));
        float2 stencil=(uv-float2(metres-1.72f,2.01f))/float2(.14f,.19f);
        uint digit=min(7u,uint(max(0.f,floor(stencil.x))));
        float code=marineMark(float2(fract(stencil.x),stencil.y),((key>>(digit*2u))+7u)%10u,atlas);
        float ink=max(.91f*badge,(stencil.x>=0&&stencil.x<8 ? code:0.f)*nearDetail);
        a=mix(a,a.b>.532f ? float3(.092f,.206f,.27f):float3(.831f,.823f,.761f),ink*(1-smoothstep(.153f,.442f,texel.x)));
    }
    a=mix(a,float3(.61f,.618f,.598f),hardware);
    return {a,N,float3(0),ao,mix(.57f+.134f*wear,.22f,hardware),.047f+.096f*hardware};
}
// Coverage of a repeating bar centred at each integer. Integrate the
// nearest bar and the one across the cell edge before the pattern reaches
// its average. Widening a full-brightness seam as it recedes changes its
// apparent area and creates moving bands on building skins.
template<typename T>
inline T facadeBar(T phase,T pixel,T radius) {
    T width=clamp(pixel,min(radius,T(.009f)),T(1.f));
    T d=abs(fract(phase+.5f)-.5f);
    T reach=radius+.5f*width;
    T nearest=clamp(reach-d,T(0.f),min(width,2.f*radius));
    T wrapped=max(reach+d-1.f,T(0.f));
    return mix((nearest+wrapped)/width,2.f*radius,faststep(T(.42f),T(.94f),width));
}
inline float facadeGrid(float2 bars) {return bars.x+(1.f-bars.x)*bars.y;}
inline float facadeDetail(float2 pixel) {
    return 1.f-faststep(.16f,.72f,max(pixel.x,pixel.y));
}
template<bool includeMaritime = true>
inline Coating libraryCoat(Surface in,float3 V,constant LightAtlas& atlas,bool english){
    if constexpr (includeMaritime) {
        if(in.type>=310u && in.type<=317u)return freightCoat(in,V,atlas);
        if(in.type>=300u && in.type<310u)return saltWaterCoat(in,V,atlas);
    }
    float3 p=in.world;
    // Static architecture supplies a model-space frame. Only articulated
    // surfaces (bridges, ship parts) can still need a screen-space fallback.
    float3 face=float3(in.normal);
    bool mapped=dot(face,face)>.25f;
    if constexpr (includeMaritime) {
        if(!mapped) face=cross(dfdx(p),dfdy(p));
    }
    float3 N=face*rsqrt(max(dot(face,face),1e-20f));
    if(dot(N,V)<0)N=-N;
    float3 a=float3(in.tint),E=0;
    float3 indirect=0;
    float ao=1,r=.69f,s=.033f;
    uint m=in.type-180u;
    float2 plan=in.tex;
    float3 inward=normalize(cross(abs(N.y)>.94f ? float3(0,0,1):float3(0,1,0),N));
    float2 uv=mapped || abs(N.y)>.77f ? plan:float2(dot(inward,p),in.depth);
    if(m==0){
        a*=.969f+.063f*atlas.maps[15].sample(tile,uv*.4f).r;
        r=.47f;
    } else if(m>=45u && m<=48u){
        // Blown sand, low scrub, weathered concrete and retention water.
        // Use lot coordinates so the patterns stay fixed when rotating a site.
        float grain=atlas.maps[15].sample(tile,uv*.27f).r;
        float stain=fb(uv*.078f);
        float wash=fb(uv*float2(.016f,.026f)+stain*.56f);
        if(m==45u) {
            Sample dust=material(atlas,9,uv*.051f);
            Sample scrub=material(atlas,3,float2(uv.x+uv.y,uv.y-uv.x)*.029f);
            float cover=smoothstep(.23f,.81f,wash*.36f+stain*.36f+.28f*fb(uv*.59f));
            a=mix(dust.rgb*float3(.83f,.96f,1.02f),scrub.rgb*float3(.88f,.96f,1.22f),cover);
            a=(a*.41f+float3(.164f,.152f,.141f))*(.71f+.53f*grain);
            N=surfaceNormal(N,dust.normal,.59f);
            r=.96f;
        }else if(m==48u){
            a=mix(float3(.049,.094,.089),float3(.176,.224,.192),wash);
            N=normalize(N+float3(grain-.5f,0,stain-.5f)*.29f);
            r=.22f;s=.08f;
        }else{
            float2 tileUV=uv/6.12f;
            float2 pixel=max(fwidth(tileUV),float2(.0008f));
            float lines=facadeGrid(facadeBar(tileUV,pixel,float2(.003f)));
            float fade=seed2(floor(tileUV));
            float surf=.78f+.29f*grain+.21f*stain+.13f*(fade-.5f);
            a=float3(.432,.418,.379)*surf*(1.f-.44f*lines);
            if(m==47u)a*=.35f+.66f*wash;
            r=.84f;
        }
    } else if(m==6||m==7||m==8||m==27||m==40||m==41||m==43||m==44){
        // Glazing on this pass has an opaque cavity and an outer pane.
        // Reflected radiance travels towards the camera even when the sun
        // is behind the building. Only the cavity receives diffuse light.
        bool coated=m==44u;
        bool store=m==40u;
        bool lobby=in.depth<3.66f && m!=41u;
        bool home=m==41u;
        bool arcade=(store||m==43u) && lobby;
        float pitch=home?3.13f:lobby ? 3.66f:3.28f;
        float2 panel=float2(arcade?1.492f:home?1.21f:lobby ? 1.77f:m==6 ? 1.42f:m==8 ? 1.76f:1.56f,pitch);
        float2 grid=(uv-float2(0,home?.53f:lobby ? 0.f:3.66f))/panel;
        float2 px=max(fwidth(uv)/panel,.0002f);
        float2 id=floor(grid),cell=fract(grid);
        float lod=facadeDetail(px);
        float address=-float(in.tint.y);
        float tint=seed2(id+4.f+address),block=seed2(float2(floor(id.x/3.f),id.y+address));
        float occ=mix(lobby?.69f:.232f,faststep(lobby?.19f:.634f,lobby?.26f:.723f,block),lod);
        tint=mix(.48f,tint,lod);block=mix(.52f,block,lod);
        float3 glass=m==27?float3(.208,.235,.255):m==8?float3(.181,.286,.277):
                     m==6?float3(.235,.264,.287):float3(.197,.255,.29);
        float3 lining=mix(float3(.625,.593,.521),float3(.59,.636,.649),block);
        float3 room=glass*(.61f+.49f*tint);
        float frame=facadeGrid(facadeBar(grid,px,float2(.0125f,.0095f)));
        float nv=saturate(dot(N,V));
        float sign=(in.tint.x<0.h) != (dot(face,N)<0.f) ? -1.f:1.f;
        float2 sight=float2(dot(V,inward)*sign,V.y);
        float blind=0,interior=0,strip=0;
        float3 shopLight=0;
        float3 suiteLight=0;
        if(lod>.01f && max(px.x,px.y)<.21f){
            // Trace one box per suite, not one per glass pane. Neighbouring
            // panes see the same ceiling, reveal, blinds and rear wall.
            float3 eye=float3(fract(grid.x/3.f),cell.y,.0f);
            float3 ray=float3(-sight*float2(.81f,1.026f)*(store?.695f:1.f),max(.027f,nv));
            float3 farSide=select(float3(0),float3(1),ray>=0);
            float3 t=abs(farSide-eye)/max(abs(ray),float3(.0001f));
            float3 q=eye+ray*min(t.x,min(t.y,t.z));
            float roof=faststep(.995f,.9999f,q.y);
            float rear=faststep(.996f,.9999f,q.z);
            float corners=1.f-faststep(.0f,.15f,min(q.x,1.f-q.x));
            float desk=(1.f-faststep(.20f,.242f,q.y))*faststep(.12f,.17f,q.x)*(1.f-faststep(.82f,.85f,q.x))*rear;
            float shade=(.61f+.26f*q.y-.24f*q.z-.14f*corners*rear)*(1.f-.53f*desk);
            float glowLine=abs(fract(q.x*2.f)-.5f);
            strip=roof*(1.f-faststep(.122f,.168f,glowLine))*(1.f-faststep(.033f,.058f,abs(q.z-.33f)));
            float hem=1.f-saturate((tint-.38f)*1.52f);
            float hemWidth=max(.015f,.55f*px.y);
            blind=faststep(hem-hemWidth,hem+hemWidth,cell.y)*step(.39f,tint)*(lobby?.13f:1.f);
            float folds=1.f-faststep(.008f,.033f,px.y);
            float slats=.92f+.08f*folds*sin(cell.y*156.f);
            float3 cavity=lining*(shade*(.54f+.38f*block)+.34f*strip);
            if(arcade) {
                // The display wall continues along the side of the shop.
                // A lower counter is seen in front of it on angled views.
                float side=max(0.f,1.f-roof-rear)*(q.y>.006f);
                float wall=saturate(rear+side);
                float x=mix(q.z,q.x,rear);
                float3 wood=mix(float3(.68,.477,.306),float3(.884,.791,.685),block);
                float timber=faststep(.714f,.96f,abs(2*fract(x*3.5f)-1));
                float floorShade=1.f-faststep(.0f,.016f,q.y);
                cavity=wood*(.657f+.285f*q.y-.138f*q.z-.086f*corners*rear-.062f*timber);
                cavity=mix(cavity,float3(.317,.267,.227),.63f*floorShade);
                float mat=faststep(.392f,.42f,abs(2*fract(x*2.f)-1));
                if(store) {
                    float u=x*24.f,v=(q.y-.083f)*8.18f;
                    float2 fig=fract(float2(u,v));
                    float paint=seed2(floor(float2(u,v))+block*31);
                    float3 product=paint<.287f?float3(.57,.338,.291):paint<.482f?
                        float3(.271,.319,.346):paint<.73f?float3(.693,.676,.598):float3(.749,.546,.336);
                    float shelf=wall*faststep(.069f,.139f,q.y)*(1-faststep(.613f,.679f,q.y));
                    float line=1-faststep(.077f,.162f,fig.y);
                    float partial=seed2(floor(float2(u*.335f,v))+block*13.f);
                    float label=1-faststep(.061f,.111f,abs(fig.y-.379f));
                    float item=(1-faststep(.334f,.476f,fig.y-.249f*paint-.266f*partial))*
                               (1-faststep(.226f,.412f,abs(fig.x-.5f)-.124f*partial));
                    product*=.676f+.317f*paint+.23f*label;
                    float keep=1-faststep(.017f,.081f,max(px.x,px.y));
                    float3 bay=mix(wood*.342f,product*.956f,item)*(1-.63f*line);
                    cavity=mix(cavity,mix(wood*.76f,bay,keep),shelf);
                    float2 counter=eye.xy+ray.xy*(.317f/max(.051f,ray.z));
                    float ledge=(1-faststep(.237f,.245f,counter.y))*faststep(.0f,.01f,counter.y)*
                      (1-faststep(.29f,.307f,abs(counter.x-.47f)));
                    cavity=mix(cavity,wood*(.447f+.345f*faststep(.218f,.24f,counter.y)),ledge);
                }else{
                    float jamb=wall*(1-faststep(.258f,.276f,abs(x-.498f)))*
                               (1-faststep(.651f,.667f,q.y));
                    float stripe=faststep(.975f,.999f,abs(x-.5f)*46.f);
                    cavity=mix(cavity,float3(.379,.377,.351)*(.735f+.177f*mat)*stripe,jamb);
                }
                strip=roof*(1-faststep(.024f,.046f,glowLine))+
                    wall*(1-faststep(.021f,.046f,abs(q.y-.743f)))*(1-.46f*mat);
                cavity+=float3(.9f,.79f,.62f)*(.18f*strip+.117f*roof);
                blind=0.f;
                shopLight=(cavity*cavity*(store?.159f:.132f)+float3(.163,.118,.079)*strip)*
                          (1.f-faststep(.034f,.111f,max(px.x,px.y)));
            }else if(home){
                float repeat=fract(grid.x/3.f);
                float pull=abs(repeat-.5f);
                float gather=.201f+.45f*(block-.387f);
                float pleat=max(.012f,px.x/6.f);
                float linen=faststep(gather-pleat,gather+pleat,pull);
                float folds=1.f-faststep(.012f,.076f,px.x);
                float weave=.873f+.096f*folds*sin(uv.x*35.f+block);
                float3 fabric=mix(float3(.88,.766,.667),float3(.621,.704,.731),tint);
                cavity=mix(cavity,fabric*weave,linen*.91f);
                blind=linen*.536f;
                suiteLight=cavity*cavity*.077f;
            }else{
                cavity=mix(cavity,lining*slats*(.57f+.29f*block),.82f*blind);
            }
            interior=1.f-faststep(.069f,.204f,max(px.x,px.y));
            room=mix(room,cavity*(arcade?.832f:.967f),interior);
        }
        float seal=facadeBar(grid.y,max(.03f,px.y),.033f);
        room*=1.f-.38f*seal;
        a=mix(room*float3(.78,.875,.91),m==27?float3(.185,.201,.214):float3(.368,.39,.399),frame);
        float3 lamp=mix(float3(1,.655,.354),float3(.806,.89,1),faststep(.66f,.86f,tint));
        E=lamp*(.015f+occ*(.062f+.24f*block+.43f*strip*interior))*
          (1-frame)*(1-.56f*seal)*(1-.47f*blind*interior);
        float3 ray=reflect(-V,N);
        float3 sky=environment(atlas,ray);
        // A broad skyline in the outer pane, anchored to world axes. A
        // small change in direction sweeps across a continuous elevation.
        float span=24.f/max(.28f,nv);
        float2 lot=float2(dot(inward,p),in.depth)+float2(dot(ray,inward),ray.y)*span;
        // At a grazing angle the reflected building can cross several
        // panes per pixel even while the actual window is fully resolved.
        float2 reflectionPixel=fwidth(lot);
        lot+=float2(tint-.5f,block-.5f)*.54f;
        float sector=floor(lot.x/14.f);
        float row=seed2(float2(sector,17.58f));
        float nearDetail=(1.f-faststep(.064f,.265f,max(px.x,px.y)))*
                         facadeDetail(reflectionPixel/float2(14.f,8.f));
        float height=5.f+row*row*24.f;
        float blend=max(.84f,.5f*reflectionPixel.y);
        float silhouette=1.f-smoothstep(height-blend,height+blend,lot.y);
        float2 pitchMeters=float2(2.02f,3.45f);
        float2 opening=facadeBar(lot/pitchMeters-.5f,max(.15f,reflectionPixel/pitchMeters),float2(.265f,.29f));
        float3 facade=mix(float3(.126,.14,.16),float3(.448,.405,.337),row);
        facade*=1.f-.45f*opening.x*opening.y;
        float3 street=mix(float3(.112,.108,.096),facade,faststep(-1.9f,1.7f,lot.y));
        float3 urban=mix(sky,street,silhouette);
        float above=faststep(-.18f,.37f,ray.y);
        float3 reflection=mix(mix(float3(.18,.19,.197),sky,above),urban,nearDetail);
        float grz=1.f-nv,g2=grz*grz;
        float reflectivity=(arcade?.102f:home?.084f:m==6?.084f:m==27?.126f:.155f)+.47f*g2*g2*grz;
        float3 filter=m==8 ? float3(.7,.96,.918):m==27 ? float3(.81,.871,.925):float3(.833,.936,1.02);
        if(coated){
            // Cool selective coating on the upper office curtain wall.
            // Keep a continuous reflected sky across adjoining panes.
            float horizon=faststep(-.31f,.32f,ray.y+.05f);
            reflection=mix(reflection,mix(float3(.112,.176,.24),sky,horizon),.42f);
            filter=float3(.59,.87,1.03);
            reflectivity=.394f+.39f*g2*g2*grz;
            a=mix(a*.68f,float3(.111,.218,.267),.38f*(1.f-frame));
        }
        float3 transmission=(shopLight+suiteLight)*interior*(1-.659f*g2);
        indirect=(reflection*filter*reflectivity*(.82f+.25f*block)+transmission)*(1.f-.88f*frame)*(1.f-.36f*seal);
        E+=shopLight*interior*(1-frame);
        ao=1.f-.145f*seal;
        r=.154f+frame*.21f;s=.071f;
    } else if(m==1||m==2||m==4||m==10||m==21||m==25||m==31){
        int layer=m==4?32:m==10?18:m==21?44:m==25?21:m==31?41:38;
        float2 q=uv/(m==4?2.44f:m==21?2.f:3.68f);
        Sample block=material(atlas,layer,q);
        float3 tone=m==1?float3(.799,.782,.738):m==2?float3(.906,.921,.91):m==25?float3(.70,.715,.71):float3(.856,.841,.80);
        if(m==4||m==10||m==21)a=block.rgb*(m==10 ? 1.09f:1.02f);
        else {
            a=tone*(.721f+.343f*block.rgb);
            float2 grid=uv/float2(1.89,1.09);
            float2 joint=facadeBar(grid-.5f,fwidth(grid),float2(.00375f));
            a*=1.f-.31f*facadeGrid(joint);
        }
        N=surfaceNormal(N,block.normal,m==4?.51f:.21f);
        ao=.67f+.33f*block.ao;r=m==31?.32f:.59f;
    }else if(m==5||m==12||m==13||m==18||m==19||m==26||m==35){
        bool crosswise=m==13||m==26;
        float q=(crosswise?uv.y:uv.x)/(m==26?.105f:m==13?.228f:m==5?.602f:.43f);
        float aa=fwidth(q);
        float joint=facadeBar(q-.5f,max(.024f,aa),.04f);
        float3 coat=m==18?float3(.73,.54,.321):m==5?float3(.282,.329,.346):m==26?float3(.353,.393,.414):
                    m==35?float3(.172,.21,.232):m==12?float3(.666,.705,.731):float3(.76,.774,.78);
        float3 reflection=environment(atlas,reflect(-V,N));
        a=coat*(.813f+.192f*sqrt(reflection))*(1-joint*.51f);
        if(m==26||m==13)a*=.87f+.165f*sin(6.2831853f*q)*(1.f-faststep(.20f,.68f,aa));
        r=m==18?.25f:.39f;s=m==19?.149f:.081f;
    }else if(m==11||m==24||m==33||m==32){
        bool panels=m==24;
        float2 q=uv/(panels?float2(.62,1.21):m==32?float2(.471,1.021):float2(.186,2.73));
        float2 pixel=fwidth(q);
        float2 grainScale=float2(1.713f,.55f);
        float grain=mix(.5f,fb(q*grainScale),facadeDetail(pixel*grainScale));
        float plank=seed2(floor(q));
        float seam=facadeBar(q.x-.5f,pixel.x,.019f);
        a=panels ? float3(.71,.391,.247):m==33?float3(.487,.289,.16):m==32?float3(.676,.665,.627):float3(.706,.532,.361);
        float fraction=facadeDetail(pixel);
        float detail=m==32?.29f:.497f;
        a*=((.804f+.24f*grain+.119f*mix(.5f,plank,fraction))*(1-detail*seam));r=.56f;
    }else if(m==14){
        float2 g=plan*5.2f;
        float2 lines=facadeBar(g-.5f,fwidth(g),float2(.022f));
        a=mix(float3(.075,.133,.2),float3(.47,.56,.65),.72f*facadeGrid(lines));
        r=.127f;s=.106f;
    }else if(m==36u) {
        // Smoke-grey laminated residential balustrades, with a continuous
        // stainless shoe. Mirror the sky only above the local horizon.
        float3 dir=reflect(-V,N);
        float3 env=sqrt(max(float3(0),environment(atlas,dir)));
        float3 surroundings=mix(float3(.34f,.325f,.31f),env,faststep(-.16f,.28f,dir.y));
        float f=1.f-saturate(dot(N,V));
        float part=uv.x/1.32f;
        float joint=facadeBar(part-.5f,fwidth(part),.016f);
        a=mix(float3(.34f,.349f,.362f),surroundings,.23f+.48f*f*f*f);
        a=mix(a,float3(.603f,.595f,.574f),joint);
        r=.195f+.16f*joint;s=.112f;
    }else if(m==37u) {
        float2 grid=plan/float2(1.62f,2.66f);
        float2 pixel=max(fwidth(grid),.0002f);
        float thin=facadeGrid(facadeBar(grid-.5f,pixel,float2(.0135f)));
        float3 sky=sqrt(max(float3(0),environment(atlas,reflect(-V,N))));
        float fr=1.f-saturate(dot(N,V));
        float fresnel=fr*fr*fr;
        float frost=.978f+.049f*mix(.5f,seed2(floor(grid)),facadeDetail(pixel));
        float3 base=mix(float3(.158,.28,.338),sky*float3(.73,.82,.88),.325f+.48f*fresnel);
        a=mix(base*frost,float3(.42,.48,.52),thin);
        E=float3(.32,.268,.189)*(1-thin)*(.78f+.22f*frost);
        r=.135f+thin*.27f;s=.114f;
    }else if(m==38u) {
        float2 uv=plan/float2(.548,3.6);
        float2 pixel=max(fwidth(uv),.0002f);
        float2 joints=facadeBar(uv-.5f,pixel,float2(.013f));
        float3 sky=environment(atlas,reflect(-V,N));
        a=float3(.755,.789,.795)*(.816f+.175f*sqrt(sky))*(1-.37f*facadeGrid(joints*float2(1.f,.62f)));
        float grain=atlas.maps[15].sample(tile,uv*.32f).r-.5f;
        a*=1+.052f*grain;r=.34f;s=.095f;
    }else if(m==39u) {
        // Buildings share the glyph mask with vehicles, but the fascia
        // and each glyph carry their own matching enamel in RGB444.
        uint label=uint(round(in.depth));
        // Bits 0-9 select the glyph, 10-13 the enamel and 14-15 the layout.
        uint layout=label>>14u;
        if(layout==3u) {
            // Monochrome panoramic plates, in four equally tall atlas rows.
            // Bound the filter footprint so neighbouring scenes never bleed.
            constexpr sampler relief(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear);
            float2 size=float2(atlas.murals.get_width(),atlas.murals.get_height()/4);
            float2 footprint=fwidth(plan)*size;
            float lod=clamp(log2(max(1.f,max(footprint.x,footprint.y))),0.f,5.f);
            float2 edge=exp2(ceil(lod))*.51f/size;
            float2 uv=clamp(plan,edge,1.f-edge);
            uv.y=(float((label&3u))+uv.y)*.25f;
            float value=atlas.murals.sample(relief,uv,level(lod)).r;
            a=mix(float3(.017f,.023f,.027f),float3(.92f,.946f,.934f),pow(value,2.05f));
            indirect=a*.091f;r=.69f;s=.019f;
        }else{
            if(layout && layout!=(english ? 2u:1u))discard_fragment();
            uint paint=signEnamel[min(11u,(label>>10u)&15u)];
            float3 board=paint ? float3(paint>>8u,(paint>>4u)&15u,paint&15u)/15.f:float3(.09,.31,.46);
            float ink=marineMark(float2(plan.x,1.f-plan.y),label&1023u,atlas);
            float detail=1-faststep(.134f,.86f,max(fwidth(plan.x),fwidth(plan.y)));
            float mask=(label&1023u)==36u ? 0.f:ink*detail;
            if(!paint && mask<.34f)discard_fragment();
            bool pale=dot(board,float3(.21,.72,.07))>.6f;
            float3 text=pale ? float3(.31,.115,.066):
                board.r>board.b ? float3(1,.838,.42):float3(.94,.98,.849);
            a=paint ? mix(board,text,mask):text;
            E=pale ? a*a*.57f:mix(board*board*.26f,text*text*1.03f,mask);
            indirect=E*.103f;r=.47f;
        }
    }else if(m==42u){
        // Undyed canvas. The weave resolves only up close.
        float2 grain=uv*43.f;
        float2 fade=1.f-faststep(float2(.184f),float2(.61f),fwidth(grain));
        float warp=dot(sin(grain*6.2831853f),fade);
        a=float3(.947,.884,.762)*(.967f+.027f*warp);
        ao=.939f;r=.853f;
    }else if(m==15||m==16||m==22){
        Sample lawn=material(atlas,6,uv/2.75);
        float patch=fb(p.xz*.247f);
        float cool=saturate(.317f+.34f*patch);
        float luma=dot(lawn.rgb,float3(.311,.597,.092));
        float3 moss=mix(float3(.866,.976,.596),float3(.661,.834,.528),cool);
        float3 clover=mix(luma,lawn.rgb,.81f);
        a=clover*moss*(m==15?.687f:m==22?.845f:1.f)*(.826f+.274f*patch);
        ao=(.447f+.553f*lawn.ao)*(m==15?.914f:1.f);r=.865f;s=.018f;
        N=surfaceNormal(N,lawn.normal,.57f);
    }else if(m==3||m==9||m==17||m==34){
        bool roof=m==9||m==34;
        Sample surf=material(atlas,m==17?15:m==3?38:21,uv/(m==17?4.16f:5.81f));
        float grit=dot(float3(.249f,.617f,.134f),surf.rgb);
        float2 grid=uv/(m==34?float2(.494,.281):m==9?float2(1.152,4.32):float2(1.86,1.377));
        // Measure the metric footprint before the staggered courses shift.
        // Differentiating floor(grid.y) manufactures a half-tile footprint.
        float2 aa=max(float2(.0003f),fwidth(grid));
        if(m==34)grid.x+=fract(floor(grid.y+.5f)*.5f);
        float2 joints=facadeBar(grid-.5f,aa,float2(.0055f));
        float tile=mix(.5f,seed2(floor(grid+.5f)),facadeDetail(aa));
        float mottling=fb(uv*.261f);
        float film=.761f+.219f*mottling+.237f*grit;
        float3 hue=m==3?float3(.216,.226,.234):m==17?float3(.278,.292,.306):
                   m==34?float3(.278,.311,.339):float3(.495,.50,.486);
        float patch=m==17?0.f:facadeGrid(joints);
        a=hue*film*(1.f-patch*(m==9?.247f:.489f))*(1.f+(tile-.5f)*(roof?.093f:.043f));
        if(m==17)a=mix(a,surf.rgb*.835f,.36f);
        ao=.684f+.316f*surf.ao;N=surfaceNormal(N,surf.normal,m==17?.59f:.267f);
        r=m==17?.767f:roof?.652f:.433f;s=m==3?.061f:.033f;
    }else if(m==20) {
        float2 d=atlas.maps[1].sample(tile,uv*.371f).xy-.5f;
        a=float3(.19,.428,.514)*(1+d.x*.27);
        N=normalize(N+float3(d.x,0,d.y)*.18f);
        r=.13f;s=.13f;
    }else if(m==29||m==30){
        a=float3(.95,.932,.839);if(m==29)E=float3(1.26,1.16,.893);
    }else {
        float grain=atlas.maps[15].sample(tile,uv/1.82f).r;
        a=(m==23?float3(.224,.356,.342):float3(.126,.124,.129))*(.75f+.651f*grain);
    }
    if(m!=0u && any(in.tint>half3(0))) {
        float3 colour=float3(in.tint);
        a=mix(a,colour*(.47f+dot(a,float3(.24f,.67f,.09f))),.79f);
    }
    return {a,N,E,ao,r,s,indirect};
}
inline Surface librarySurface(float4 raw,float3 p) {
    Surface v={};
    v.world=p;v.tex=raw.xz;v.depth=raw.y;
    v.type=raw.w<0 ? 180u+uint(-raw.w):180u;
    if(raw.w<=-8388608.f) {
        const uint bits=uint(-raw.w)-8388608u;
        v.tex=float2(bits&1u,(bits>>1)&1u);v.depth=float((bits>>2)&131071u);
        v.type=310u+(bits>>19);
    }else if(raw.w<=-4194304.f) {
        const uint bits=uint(-raw.w)-4194304u;
        const float2 n=float2((bits>>9u)&511u,bits&511u)/255.5f-1.f;
        v.normal=half3(float3(n,sqrt(saturate(1-dot(n,n)))*((bits&262144u)!=0u ? -1.f:1.f)));
        v.type=300u+(bits>>19u);
    }else if(raw.w<=-512.f){
        uint code=uint(-raw.w)-512u;
        v.type=219;v.tex=float2(code&1u,(code>>1u)&1u);v.depth=float(code>>2u);
    }
    if(raw.w>0)v.tint=half3(packedColor(uint(raw.w)));
    return v;
}

// Compute a common plane for the three corners before translation. A
// derivative of a world position rounded at the 16 km city boundary can
// vary from one fragment quad to the next. Multiplying that by the world
// position again used to make window frames and roof ribs crawl.
inline void architecture(thread Surface& v,device const float4* points,
                         uint base,float4 axis,float3 local,float2 origin) {
    if(v.type<180u || v.type>228u)return;
    float3 a=points[base].xyz;
    float3 f=cross(points[base+1u].xyz-a,points[base+2u].xyz-a);
    // The uniform footprint scale and the height scale can differ.
    f*=axis.wzw;
    float norm=dot(f,f);
    f=norm>1.e-24f ? f*rsqrt(max(norm,1.e-24f)):float3(0,1,0);
    float2 x=axis.xy*f.x+float2(-axis.y,axis.x)*f.z;
    v.normal=half3(x.x,f.y,x.y);
    if(v.type==219u || abs(f.y)>.77f)return; // glyphs and roof plans
    float2 tangent=normalize(float2(f.z,-f.x));
    // Oppositely wound triangles in an imported facade share a grid.
    const bool reverse=(abs(tangent.x)>.7071f ? tangent.x:tangent.y)<0.f;
    if(reverse)tangent=-tangent;
    if(v.type==186u || v.type==187u || v.type==188u || v.type==207u ||
       v.type==220u || v.type==221u || v.type==223u || v.type==224u){
        // The glass shader needs a signed tangent for interior parallax.
        // Store the sign and a stable per-building seed in unused channels.
        float2 site=floor(origin*.25f+.5f);
        v.tint=half3(reverse?-1.h:0.h,-half(seed2(site)*16.f),0.h);
    }
    v.tex=float2(dot(tangent,local.xz),local.y);
}

struct MarinePose {
    float4 root,axis,oldRoot,oldAxis;
};
inline float3 marinePosition(float3 v,float4 root,float4 axis,bool warning) {
    int mode=int(root.w);
    float radius=axis.w;
    if(mode==1 || mode==2) {
        float side=mode==1 ? 1.f:(v.x<0 ? 1.f:-1.f);
        float a=axis.z*(mode==1 ? 1.468f:1.369f);
        float x=radius+side*v.x;
        v.xy=float2(side*(cos(a)*x-sin(a)*v.y-radius),sin(a)*x+cos(a)*v.y);
    } else if(mode==3) {
        v.y+=24.8f*axis.z;
    } else if(mode==4) {
        float a=axis.z*1.57079632679f;
        float x=v.x+radius;
        v.xz=float2(cos(a)*x-sin(a)*v.z-radius,sin(a)*x+cos(a)*v.z);
    } else if(mode==6) {
        v.y*=axis.z;
    } else if(mode==5) {
        float angle=warning ? 0.f:(1.f-axis.z)*1.468f;
        float x=v.x*radius;
        v.xy=float2(x*cos(angle)-v.y*sin(angle),x*sin(angle)+v.y*cos(angle));
    }
    return root.xyz+float3(axis.x*v.x-axis.y*v.z,v.y,axis.y*v.x+axis.x*v.z);
}
vertex Surface marineVertex(constant Frame& f [[buffer(0)]],device const float4* mesh [[buffer(1)]],
    device const MarinePose* poses [[buffer(2)]],uint id [[vertex_id]],uint i [[instance_id]]) {
    const MarinePose b=poses[i];
    float4 v=mesh[id];
    bool warning=v.w==-60.f;
    float3 p=marinePosition(v.xyz,b.root,b.axis,warning);
    Surface out=librarySurface(v,p);
    if(out.type>=300 && out.type<310) {
        const float2 localN=float2(out.normal.xz);
        out.normal.xz=half2(b.axis.xy*localN.x+float2(-b.axis.y,b.axis.x)*localN.y);
    }
    if(out.type==317u && out.depth>=128.f){
        const uint fleet=b.root.w<0.f ? uint(b.axis.w):7u;
        out.depth=out.depth>180.f ? float(fleet%10u):float((fleet/10u)%10u);
    }
    if(b.root.w<0.f){
        const uint key=uint(b.axis.w);
        if(out.type==300u) {
            out.type=kHullFinishes[key%5u];
        }else if(out.type>=310u && out.type<317u)out.depth+=float(key*347u);
    }
    if(b.root.w>0.5f && b.root.w<4.5f) {
        out.type=2u;out.tint=half3(packedColor(uint(max(v.w,0.f))));
    } else if(warning){
        out.type=255u;
        out.tint=b.axis.z>.001f ? half3(1.h,.093h,.02h):half3(.09h,.87h,.46h);
    } else if(b.root.w<0.f && v.w>=0.f){
        out.type=234u;
    }
    if(f.flags.x==0 && (b.root.w!=0.f || any(b.oldRoot.xyz!=b.root.xyz))) {
        projectMoving(out,f,out.world-marinePosition(v.xyz,b.oldRoot,b.oldAxis,warning));
    } else {
        project(out,f);
    }
    return out;
}

// Packed by PavementLights. The table is immutable for the lifetime of this
// command buffer. Each fragment touches one bin, irrespective of city size.
struct MovingLight {float4 center,axis,wheels;};
struct RoadCell {ushort count;ushort indices[15];};
struct TrafficClusters {
    float4 base;
    RoadCell cells[4096];
    MovingLight cars[2048];
};
inline float4 pavementLight(device const TrafficClusters& lights,float3 p,float3 eye,float3 N,
                            float wet,float clock,float dist) {
    float4 origin=lights.base;
    if(origin.w<.5f)return float4(0,0,0,1);
    float2 cell=(p.xz-origin.xy)*origin.z;
    if(any(cell<0.f)||any(cell>=64.f))return float4(0,0,0,1);
    device const RoadCell& bin=lights.cells[uint(cell.y)*64u+uint(cell.x)];
    float coverage=0.f;
    float3 glow=0;
    for(ushort i=0;i<bin.count;i++){
        MovingLight v=lights.cars[bin.indices[i]];
        float2 delta=p.xz-v.center.xz;
        float2 dir=v.axis.xy;
        if(v.wheels.w==32.f){
            if(dist<82.f && N.y>.15f){
                float2 side=float2(dir.y,-dir.x);
                float2 scale=float2(10.2f,6.14f)/max(.52f,v.axis.z);
                float2 t=p.xz-v.wheels.xz;
                float2 a=float2(dot(delta,side),dot(delta,dir))*scale;
                float2 b=float2(dot(t,side),dot(t,dir))*scale;
                float2 gap=abs(p.y-float2(v.center.y,v.wheels.y));
                float2 contact=(1.f-smoothstep(.005f,.174f,gap))*exp2(-float2(dot(a,a),dot(b,b)));
                coverage=max(coverage,.671f*max(contact.x,contact.y)*saturate(N.y*1.41f)*(1.f-faststep(49.f,82.f,dist)));
            }
            continue;
        }
        float z=dot(delta,dir);
        float crossRoad=dot(delta,float2(dir.y,-dir.x));
        float x=abs(crossRoad);
        float height=abs(p.y-(v.center.y+z*v.axis.z));
        // A deck or tunnel at another elevation is not a receiver.
        if(height>1.49f)continue;
        float h=v.axis.w,w=v.center.w;
        float2 outside=float2(x-w,abs(z)-h);
        if(height<.66f && max(outside.x,outside.y)<.92f) {
            float roundness=min(.34f,w*.49f);
            float2 edge=outside+roundness;
            float sdf=length(max(edge,0.f))+min(0.f,max(edge.x,edge.y))-roundness;
            float inner=1.f-smoothstep(-.34f,.217f,sdf);
            float skirt=1.f-smoothstep(-.331f,.695f,sdf);
            float2 tyre=float2(x-v.wheels.z,min(abs(z-v.wheels.x),abs(z-v.wheels.y)));
            float patch=exp2(-dot(tyre*tyre,float2(47,16)));
            float a=(.29f*skirt+.546f*inner)*(1.f-.28f*smoothstep(.58f,1.f,abs(z)/h));
            a=mix(a,.97f,patch);
            coverage=max(coverage,a*(1.f-smoothstep(.141f,.66f,height)));
        }
        uint flags=uint(v.wheels.w);
        if(!flags) continue;
        float front=z-h,tail=-z-h;
        float strength=(1.f-faststep(.36f,1.49f,height))*saturate(N.y*1.57f);
        if((flags&1u) && front>-.12f && front<21.f && x<5.77f){
            // Paired low beams, two bright cores and a softer, wider spill.
            float width=.253f+.176f*front;
            float foot=w<.49f?0.f:w*.736f;
            float2 spread=float2(x-foot,x+foot)/width;
            float2 lobe=exp2(-spread*spread*1.18f);
            float side=(lobe.x+lobe.y)*(foot<.01f?.41f:1.f);
            float hotspot=exp2(-x*x/(3.f+.051f*front*front));
            float power=faststep(-.12f,1.65f,front)*(1.f-faststep(7.f,21.f,front));
            power*=strength*(.273f*hotspot+side)*(1.f-faststep(4.f,5.77f,x))*23.f/(20.f+front*front);
            float shine=max(0.f,-dot(dir,eye.xz));
            float pools=saturate(dot(N,normalize(float3(-dir.x,.176f,-dir.y)+eye+float3(0,.001,0))));
            float p2=pools*pools,p4=p2*p2,p8=p4*p4;
            glow+=float3(.863f,.947f,1.f)*power*(1.818f+wet*(5.42f*(p8*p4*pools)+shine*2.f));
        }
        if((flags&2u) && tail>-.13f && tail<4.f){
            float radius=x-w*.843f;
            float red=exp2(-radius*radius/(.167f+.211f*tail*tail));
            float rear=faststep(-.13f,.427f,tail)*(1.f-faststep(.516f,3.87f,tail));
            glow+=float3(1,.038,.013)*(red*.564f*strength*rear*(1.f+wet*1.89f));
        }
        if((flags&28u) && x<6.f){
            float pulse=.117f+faststep(.41f,.59f,sin(clock*23.f+step(0.f,crossRoad)*3.14159f));
            float3 beacon=(flags&4u)?float3(.037,.193,1.f):(flags&8u)?float3(1,.026,.008):float3(1,.237,.007);
            float2 arm=float2(x-w*.68f,z-h*.19f);
            float falloff=dot(arm,arm);
            glow+=beacon*(pulse*strength*(1.f-faststep(4.f,20.f,falloff))*1.28f/(1.f+.678f*falloff));
        }
    }
    float amount=(1.f-faststep(291.f,331.f,length(cell-32.f)/origin.z))*(1.f-faststep(317.f,489.f,dist));
    return float4(glow*amount,1.f-coverage*amount);
}

// Cross-fade two short advections to avoid stretching the small ripples
// into infinitely long stripes on curved flow fields. Suppress frequencies
// smaller than a pixel before computing specular reflection.
__attribute__((always_inline)) inline float filteredSlope(float phase,float scale,float footprint) {
  float fade=1.f-faststep(1.02f,3.07f,scale*footprint);
  return fade>0.f ? cos(phase)*fade:0.f;
}
kernel void riverSpectrum(constant float4* coefficients [[buffer(0)]],constant float2& clock [[buffer(1)]],
 texture2d<float,access::write> patch [[texture(0)]],uint2 cellXY [[thread_position_in_grid]]){
  float2 pos=(float2(cellXY)+.5f)/float(patch.get_width());
  float3 slope=0;
  for(uint i=0;i<uint(clock.y);i++){
    float4 f=coefficients[2*i],a=coefficients[2*i+1];
    float drift=fract(clock.x*f.z);
    float phase=(fract(dot(f.xy,pos)+f.w-drift)-.5f)*6.28318530718f;
    float cosine;
    float sine=fast::sincos(phase,cosine);
    slope+=float3(a.xy*cosine,a.z*sine);
  }
  patch.write(float4(slope,dot(slope.xy,slope.xy)),cellXY);
}
inline float2 eddy(float2 v){return float2(v.x*.635f+v.y*.773f,v.y*.635f-v.x*.773f);}
__attribute__((always_inline)) inline float4 surfaceCurrent(texture2d<float> waves,float2 x,float2 advection,gradient2d gMacro,gradient2d gMicro,float cycle) {
  float2 q=x-(cycle-.5f)*advection*6.4f;
  float2 z=q+float2(fb(q*.079f),fb(q*.091f+3.82f))*1.87f;
  float4 macro=waves.sample(tile,z*(1.f/24.f),gMacro);
  float4 micro=waves.sample(tile,eddy(q)*.146f+macro.xy*.026f,gMicro);
  float2 N=macro.xy*.93f+float2(micro.x*.635f-micro.y*.773f,micro.y*.635f+micro.x*.773f)*.62f;
  float noise=.5f+macro.z*1.11f+micro.z*.65f;
  return float4(N,noise,max(0.f,macro.w-dot(macro.xy,macro.xy))+.34f*max(0.f,micro.w-dot(micro.xy,micro.xy)));
}

inline bool insidePortal(float3 p,device const float4 *table){
  uint2 page=uint2(clamp((p.xz+16384.f)/256.f,0.f,127.f));
  float4 range=table[page.x+128*page.y];
  if(range.y==0.f || p.y<range.z || p.y>range.w)return false;
  for(uint j=uint(range.x)*2u;j<uint(range.x+range.y)*2u;j+=2){
    float4 a=table[j],ab=table[j+1];
    float t=dot(p.xz-a.xz,ab.xz)/max(.00001f,dot(ab.xz,ab.xz));
    float3 d=p-a.xyz-saturate(t)*ab.xyz;
    if(d.y < -.76f || d.y>ab.w+.31f) continue;
    float r=a.w-1.21f*smoothstep(ab.w-1.34f,ab.w+.31f,d.y);
    if(t<0.f || t>1.f){
      float overshoot=abs(t-saturate(t))*length(ab.xz);
      if(overshoot>1.16f)continue;
    }
    if(dot(d.xz,d.xz)<r*r)return true;
  }
  return false;
}
// Analytic near-field displacement, divergent crests and turbulent prop wash.
// Only wet pixels within the moving footprint evaluate the foam spectrum.
inline float3 vesselWash(float2 pos,float surface,float footprint,float seconds,float4 origin,float4 hull) {
    float2 delta=pos-origin.xy;
    float size=hull.x,beam=hull.y;
    if(dot(delta,delta)>5.4f*size*size || abs(hull.w-surface)>2.25f)return float3(0);
    float2 axis=origin.zw;
    float x=dot(delta,axis),y=dot(delta,float2(-axis.y,axis.x));
    float t=.477f*size-x;
    if(t<-.054f*size||t>2.6f*size||abs(y)>beam+.29f*t)return float3(0);
    float v=smoothstep(.22f,8.33f,hull.z);
    float halfW=.5f*beam;
    float bow=pow(saturate(1-saturate(t/(.285f*size))),2.04f);
    float stern=smoothstep(.854f,1.f,t/size);
    float width=halfW*pow(1-bow,1.12f)*(1.f-.31f*stern);
    float outside=abs(y)-width;
    float wall=(1-smoothstep(-.1f,1.84f+.18f*beam,outside))*(1-smoothstep(.952f,1.04f,t/size))*smoothstep(-.05f,0.f,t/size);
    if(v<.001f)return float3(0,wall,0);
    float fade=saturate(1-abs(t-size*.485f)/(size*2.35f))*smoothstep(-.05f,.024f,t/size);
    float flow=seconds*min(10.f,hull.z)*.46f;
    float2 uv=float2(t-flow,y)*float2(.139f,.293f);
    float noise=fb(uv)*.69f+fb(uv*3.8f)*.31f;
    float turbulence=noise-.48f;
    float wake=outside-.122f*max(0.f,t)+turbulence*.086f*beam;
    float crest=(1-smoothstep(0.f,.063f*beam+1.f+.018f*t,abs(wake)))*(1-smoothstep(.18f,1.34f,t/size));
    float front=exp(-max(0.f,outside)*2.68f/max(1.f,sqrt(beam)))*(.27f+.64f*bow)*(1-smoothstep(.91f,1.f,t/size));
    float prop=max(0.f,t-size*.952f);
    float fan=.158f*beam+prop*.109f;
    float screw=smoothstep(0.f,.135f*size,prop)*(1-smoothstep(.13f,1.58f,prop/size))*
        (1-smoothstep(.14f,.97f,abs(y+turbulence*fan*.66f)/max(.16f,fan)));
    float side=outside-.239f*t+turbulence*1.71f;
    float kelvin=saturate(sin((side-flow*.31f)*1.62f+sin(t*.27f)*.28f));
    float k2=kelvin*kelvin;
    float ridge=(k2*k2*kelvin)*(1-smoothstep(0.f,7.f+t*.045f,abs(side)));
    float spray=max(0.f,.09f+turbulence)*3.91f;
    float foam=saturate(front+crest*(.38f+spray)+screw*(.25f+spray)+.24f*ridge);
    float ripple=(screw*.58f+crest*.49f+.14f*ridge)*(.64f+noise);
    return float3(fade*v*foam,wall,ripple*fade*v*(1-smoothstep(.59f,3.42f,footprint)));
}
struct ServiceStroke {float4 segment, style;};
kernel void serviceField(constant uint4& request [[buffer(0)]],device const uint2* lists [[buffer(1)]],
                         device const uint* indices [[buffer(2)]],device const ServiceStroke* shapes [[buffer(3)]],
                         texture2d<half,access::write> result [[texture(0)]],uint2 pixel [[thread_position_in_grid]]) {
    const uint2 bin=pixel*request.x/result.get_width();
    const uint2 list=lists[bin.x+request.x*bin.y];
    const float2 p=float2(pixel)+.5f;
    float field=0.f,signal=0.f,weight=0.f,reach=0.f;
    float base=0.f,baseWeight=0.f;
    float resource=0.f,richness=0.f,layerRank=0.f;
    float2 deck=float2(-1,-1),score=float2(-1,-1);
    float2 altitude=float2(-500,-500);
    const bool cars=request.y==5 || request.y==26 || request.y==27;
    float2 flow=0.f;
    for(uint j=0;j<list.y;j++){
        const ServiceStroke item=shapes[indices[list.x+j]];
        const float2 a=item.segment.xy;
        const float2 axis=item.segment.zw-a;
        const float u=saturate(dot(axis,p-a)/max(dot(axis,axis),1e-5f));
        const float2 d=p-(a+u*axis);
        const float r=item.style.x,x=dot(d,d)/(r*r);
        if(x>1.f)continue;
        if(cars){
            // Keep the two strongest independent deck heights. Both
            // surfaces remain selectable through the ordinary depth pass.
            int k=abs(altitude.x-item.style.w)<3.3f?0:abs(altitude.y-item.style.w)<3.3f?1:(score.x<score.y?0:1);
            if(1.f-x>score[k]){
                deck[k]=item.style.y;score[k]=1.f-x;altitude[k]=item.style.w;
            }
        }else if(request.y==13){
            const bool painted=item.style.z>5.5f;
            const float q=item.style.y*(painted?1.f:1.f-smoothstep(.12f,1.f,x));
            const float rank=q+(painted?1.f:0.f);
            if(rank>layerRank) {resource=item.style.w;richness=q;layerRank=rank;}
        }else if(item.style.z>3.5f){
            const float w=1.f-smoothstep(.04f,1.f,x);
            base+=w*item.style.y;baseWeight+=w;
            if(request.y==21 && item.style.w> -4.f)flow+=w*float2(cos(item.style.w),sin(item.style.w));
        }else if(item.style.z>2.5f){
            float w=1.f-smoothstep(.44f,1.f,x);
            signal+=w*item.style.y;
            weight+=w;reach=max(reach,w);
        }else{
            const float pattern=request.y>=7&&request.y<=10?min(1.f,1.12f-1.09f*x):item.style.z>1.5f?(1.f-.78f*x):1.43f*exp(-2.92f*sqrt(x));
            field=max(field,pattern*item.style.y*(1.f-smoothstep(.85f,1.f,x)));
        }
    }
    if(cars){result.write(half4(deck.x,altitude.x,deck.y,altitude.y),pixel);}
    else if(request.y==13) {result.write(half4(resource,richness,0,0),pixel);}
    else if(request.y>=16) {
        const float local=baseWeight>0.f?base/baseWeight:1.f;
        const float2 vector=(request.y==16 || request.y==17) ? as_type<float2>(request.zw):flow/max(.0001f,baseWeight);
        result.write(half4(mix(local,signal/max(weight,.00001f),reach),max(reach,saturate(baseWeight)),vector.x,vector.y),pixel);
    }
    else if(request.y>=12){
        const float local=baseWeight>0.f?base/baseWeight:(request.y==12?.42f:.93f);
        result.write(half4(mix(local,signal/max(weight,.00001f),reach),reach,saturate(baseWeight),0),pixel);
    }else{
        const float measured=signal/max(.00001f,weight);
        const float local=request.y==6?measured:mix(saturate(field),measured,reach);
        result.write(half4(local,reach,0,0),pixel);
    }
}
inline float3 serviceInk(float3 scene,float3 position,float2 pixel,uint kind,constant Frame& f,texture2d<half> field){
    const float2 uv=(position.xz-f.district.xy)*f.district.z;
    if(any(uv<0.f)||any(uv>=1.f)||kind>=vehicleSurface)return scene;
    if(kind==1u && (f.district.w<15.5f || f.district.w>21.5f))return scene;
    constexpr sampler area(coord::normalized,filter::linear,address::clamp_to_edge);
    constexpr sampler spot(coord::normalized,filter::nearest,address::clamp_to_edge);
    const int map=int(f.district.w+.5f);
    const bool cars=map==5 || map==26 || map==27;
    const float4 cell=(cars||map==13)?float4(field.sample(spot,uv,level(0))):float4(field.sample(area,uv,level(0)));
    const float y=dot(scene,float3(.22f,.715f,.065f));
    const float3 context=min(float3(.62f),float3(.027f,.044f,.067f)+float3(.41f,.48f,.59f)*y);
    const float2 edge=min(uv,1.f-uv);
    const float border=smoothstep(.001f,.055f,min(edge.x,edge.y));
    const float3 muted=mix(scene,context,.92f);
    float quality=cell.x;
    float coverage=.41f+.43f*cell.y;
    const bool tree=kind==5u||kind==6u||kind==3u;
    if(cars){
        if(abs(cell.w-position.y)<abs(cell.y-position.y))quality=cell.z;
        const float dy=min(abs(cell.y-position.y),abs(cell.w-position.y));
        coverage=(quality>=0.f&&dy<max(2.8f,1.f/(f.district.z*680.f))&&!tree)?(kind==2?1.f:.69f):0.f;
    }else if(tree){coverage*=.36f;}
    else if(kind>=180u&&kind<=228u){coverage=.77f;}
    if(abs(f.district.w-6.f)<.5f)coverage*=smoothstep(.015f,.57f,cell.y);
    const float3 low=float3(.937f,.051f,.054f),mid=float3(1.0f,.625f,.049f),good=float3(.028f,.734f,.291f);
    float3 heat=mix(low,mid,smoothstep(.24f,.405f,quality));
    heat=mix(heat,good,smoothstep(.582f,.742f,quality));
    if(map==12){
        heat=mix(float3(.025f,.116f,.323f),float3(.026f,.681f,.622f),smoothstep(.04f,.48f,quality));
        heat=mix(heat,float3(1.0f,.749f,.182f),smoothstep(.42f,.89f,quality));
        const float contour=abs(fract(quality*8.f+.5f)-.5f);
        heat*=.83f+.17f*smoothstep(.012f,.045f,contour);
        coverage*=(.37f+.63f*max(cell.z,cell.y));
    }else if(map==13){
        constexpr float3 ores[7]={float3(.22f),float3(.97f,.70f,.075f),float3(.07f,.74f,.21f),
            float3(.95f,.175f,.041f),float3(.62f,.216f,.94f),float3(.91f,.86f,.78f),float3(.029f,.68f,.97f)};
        heat=ores[clamp(int(cell.x+.5f),0,6)];
        coverage=cell.y>.01f?(.26f+.62f*cell.y)*(tree?.7f:1.f):0.f;
    }else if(map==15){coverage*=smoothstep(.01f,.51f,cell.y);}
    if(map>=16) {
        if(!cars)coverage=(tree?.37f:.76f)*smoothstep(.016f,.71f,cell.y);
        if((map>=16 && map<=21) || map==36 || map==38){
            const float hazard=saturate((1.f-quality)*((map==16 || map==17)?2.1f:1.f));
            heat=mix(float3(.044,.432,.357),mid,smoothstep(.025f,.51f,hazard));
            heat=mix(heat,low,smoothstep(.48f,.88f,hazard));
            if(map==16)coverage*=.36f+.64f*smoothstep(.012f,.6f,hazard);
        }
        if(map==27 || map==22 || map==23 || map==43 || map==44 || map==49 || map==51 || (map>=53 && map<=56)){
            heat=mix(float3(.093,.269,.603),float3(.06,.854,.819),smoothstep(.06f,.59f,quality));
            heat=mix(heat,float3(1,.834,.259),smoothstep(.53f,.91f,quality));
        }
        if(map==24 || map==25) {
            heat=quality<.26f?float3(.78f,.29f,.91f):quality<.74f?float3(1,.59,.035):float3(.026,.87,.79);
        }
    }
    float3 painted=mix(muted,heat*(.55f+.75f*min(1.f,1.8f*y)),coverage);
    if(map==16 || map==17 || map==21){
        // Evaluate shafts and tips in world x/z so rotation and zoom cannot
        // reverse the downwind direction. Currents are local to each arrow.
        // Anchor symbols in screen space so a canopy or a tall roof cannot
        // tear an arrow in two. Project the world vector onto the compass.
        const float pitch=clamp(f.size.y*.132f,80.f,192.f);
        float2 q=fract((pixel-f.size.zw)/pitch)-.5f;
        float2 vec=cell.zw;
        float speed=length(vec);
        float2 right=normalize(float2(f.vp[0].x,f.vp[2].x));
        float2 down=float2(-right.y,right.x);
        float2 axis=float2(dot(vec,right),dot(vec,down))/max(.001f,speed);
        float x=dot(q,axis),h=abs(dot(q,float2(-axis.y,axis.x)));
        float end=.08f+.118f*saturate(speed/(map==21?.88f:16.f));
        float stem=max(abs(x)-end,h-.011f);
        float tip=max(abs(h-(end-x)*.72f)-.016f,abs(x-end+.037f)-.044f);
        float sd=min(stem,tip);
        float aa=clamp(fwidth(sd),.005f,.019f);
        float mask=smoothstep(.012f,.07f,speed);
        if(map==21)mask*=smoothstep(.15f,.78f,cell.y);
        painted=mix(painted,float3(.012,.033,.055),mask*.74f*(1.f-smoothstep(.003f,.01f+aa,sd)));
        painted=mix(painted,float3(.92,1.,1.),mask*.88f*(1.f-smoothstep(-aa,aa,sd)));
    }
    return mix(scene,painted,border);
}
inline float signalStroke(float2 p,float2 a,float2 b,float radius) {
  float2 t=b-a;
  return length(p-a-t*saturate(dot(p-a,t)/max(1e-12f,dot(t,t))))-radius;
}
// Keep the lighting model shared, but let the Metal compiler remove material
// families that a given vertex or mesh stage cannot emit. These are entry
// points of the same offline library. No shader selection inside a draw.
inline void coatGround(uint word,float2 pos,float2 dx,float2 dy,bool deposits,constant LightAtlas& atlas,
                       thread float3& rgb,thread float3& N,thread float& rough,thread float& ao) {
  const uint cover=word&15u;
  if(cover>0){
    constexpr uint textureIDs[8]={0,21,15,18,9,9,6,32};
    constexpr float pitch[8]={1,5,6,4,3,1.7f,3.5f,3.8f};
    uint idx=textureIDs[cover];
    float scale=1.f/pitch[cover];
    float2 uv=pos*scale;
    gradient2d g=gradient2d(dx*scale,dy*scale);
    rgb=atlas.maps[idx].sample(tile,uv,g).rgb;
    float2 slope=atlas.maps[idx+1].sample(tile,uv,g).xy*2-1;
    float2 orm=atlas.maps[idx+2].sample(tile,uv,g).rg;
    N=normalize(N+float3(slope.x,0,slope.y)*.52f);
    ao=.32f+.68f*orm.x;rough=orm.y;
    if(cover==5){rgb=float3(.92f,.825f,.64f)*(.63f+.4f*rgb.r);rough=.95f;}
    if(cover==7)rgb=mix(rgb,float3(.28f,.25f,.21f),faststep(.32f,.68f,fb(pos*.43f)));
  }
  if(word>>16){
    float4 ink=float4((word>>16)&15u,(word>>20)&15u,(word>>24)&15u,word>>28)*(1.f/15.f);
    rgb=rgb*(1.f-ink.w)+ink.xyz;
  }
  if(deposits) {
    uint kind=(word>>4)&15u;
    constexpr float3 palette[7]={float3(.37f),float3(.97f,.78f,.19f),float3(.16f,.8f,.31f),
      float3(.97f,.35f,.13f),float3(.67f,.32f,.84f),float3(.87f,.83f,.77f),float3(.08f,.8f,.96f)};
    if(kind)rgb=mix(rgb,palette[kind],.35f+.58f*float((word>>8)&255u)/255.f);
    else rgb=mix(rgb,float3(dot(rgb,float3(.24f,.67f,.09f))),.72f);
  }
}
enum class Domain : uint {
  city, terrain, trees, street, people, cars, blocks, sites, harbor,
  sky, worldOpaque, worldCut, terrainOpaque, terrainCut, water
};
// Integrate a finite cloud layer along upward sky rays. Use wind-sheared
// sections of a continuous density field, with one sunward extinction probe
// per occupied section. Keep the map legible on downward planning views.
inline float3 cloudSky(float3 sky,float3 ray,constant Frame& f) {
  float cover=f.weather.z;
  if(cover<=.12f || ray.y<=.001f) return sky;
  float base=mix(780.f,395.f,cover),height=218.f+192.f*cover;
  float enter=max(0.f,(base-f.eyeTime.y)/ray.y);
  float leave=min(12000.f,(base+height-f.eyeTime.y)/ray.y);
  if(leave<=enter) return sky;
  float ds=(leave-enter)/8.f;
  float3 sun=f.sun.xyz;
  float silver=powr(saturate(dot(ray,sun)),14.f);
  float3 sum=0.f;
  float trans=1.f;
  float2 origin=f.eyeTime.xz-f.current.x*f.windSnow.xy;
  float threshold=.86f-.75f*cover;
  for(int i=0;i<8;i++){
    float distance=enter+(float(i)+.5f)*ds;
    float h=(f.eyeTime.y+distance*ray.y-base)/height;
    float edge=saturate(5.f*h)*saturate(3.f*(1.f-h));
    float2 q=(origin+distance*ray.xz)/530.f+h*float2(.17f,-.11f);
    float large=fb(q);
    float mass=large*.71f+.29f*fb(q*3.93f+float2(h*.72f,h*h));
    float density=edge*faststep(threshold,threshold+.26f,mass);
    if(density>.001f){
      float probe=fb(q+sun.xz*.27f);
      float lit=exp(-3.4f*(1.f-h)*max(0.f,probe-threshold));
      float3 radiance=mix(float3(.33f,.4f,.49f),float3(1.08f,1.12f,1.17f),lit*(.54f+.46f*h));
      radiance+=float3(.64f,.48f,.31f)*silver*lit;
      float opacity=1.f-exp(-.011f*density*ds);
      sum+=trans*opacity*radiance;
      trans*=1.f-opacity;
      if(trans<.009f)break;
    }
  }
  float blend=faststep(.12f,.28f,cover)*faststep(.002f,.1f,ray.y);
  return mix(sky,sum+trans*sky,blend);
}
template<Domain pass, bool allowDynamic = true>
__attribute__((always_inline)) inline Lit shadeSurface(Surface in,constant Frame& f,constant LightAtlas& atlas,device const float4* lamps,device const TrafficClusters& lights,device const float4* cuts,device const float4* wakes,device const uint* fires,device const uint* paint) {
  constexpr bool city=pass==Domain::city, terrain=pass==Domain::terrain;
  constexpr bool tree=pass==Domain::trees, street=pass==Domain::street;
  constexpr bool harbor=pass==Domain::harbor, sites=pass==Domain::sites;
  constexpr bool worldCore=city || pass==Domain::worldOpaque || pass==Domain::worldCut;
  constexpr bool terrainOnly=pass==Domain::terrainOpaque || pass==Domain::terrainCut;
  constexpr bool waterOnly=pass==Domain::water;
  constexpr bool hasSky=city || pass==Domain::sky;
  constexpr bool hasRockCuts=city || terrain || pass==Domain::worldCut || pass==Domain::terrainCut;
  constexpr bool hasWater=city || terrain || waterOnly;
  constexpr bool terrainInput=worldCore || terrain || terrainOnly;
  constexpr bool hasSurface2=worldCore || street || harbor;
  constexpr bool canBurnAndWeather=!waterOnly && pass!=Domain::cars;
  constexpr bool canReceivePavement=worldCore || tree || street || pass==Domain::people || sites || harbor;
  constexpr bool canServiceInk=pass!=Domain::cars;
  float light=f.season.x;
  float3 night=mix(float3(.055,.093,.195),float3(1),light);
  if constexpr (hasSky) {
    if(pass==Domain::sky || in.type==4) {
      float4x4 m=transpose(f.vp);
      float2 q=((in.pos.xy-f.size.zw)*(1.f/f.size.xy)-.5f)*float2(2,-2);
      float3 ray=normalize(m[3].xyz+q.x*m[0].xyz*(1.f/dot(m[0].xyz,m[0].xyz))+q.y*m[1].xyz*(1.f/dot(m[1].xyz,m[1].xyz)));
      float3 sky=cloudSky(environment(atlas,ray),ray,f);
      // An infinitely distant sky moves with rotation and FOV only.
      float4 oldRay=f.previous*float4(ray,0.f);
      return {half4(safeColor(sky*night),1.h),half2(clipMotion(float4(q,0,1),oldRay,f.size.xy))};
    }
  }
  float3 relative=in.world;
  float3 eyeVec=-relative;
  in.world+=f.eyeTime.xyz;
  float3 p=in.world;
  float eyeD2=dot(eyeVec,eyeVec);
  bool leaves=tree && (in.type==5||in.type==6);
  if constexpr (tree) {
    if(leaves || in.type==3){
      if(eyeD2<.33f*.33f)discard_fragment();
      if(in.type==3 && in.depth<.18f)discard_fragment();
    }
  }
  float invDist=rsqrt(max(1e-6f,eyeD2));
  float dist=eyeD2*invDist;
  float3 eye=eyeVec*invDist;
  float3 sun=f.sun.xyz,albedo=float3(in.tint),N=float3(in.normal);
  float3 emission=0,reflectedLight=0;
  float3 fog=float3(.61,.688,.74)*night;
  float ao=1,rough=.81f,spec=.028f;
  float2 pos=p.xz;
  if(terrainInput && (terrainOnly || in.type==0 || (worldCore && in.type==216))) {
    if constexpr (hasRockCuts) {
      if(f.current.y>.5f && insidePortal(p,cuts))discard_fragment();
    }
    if(worldCore && in.type==216) {
        N=cross(dfdx(relative),dfdy(relative));
        N*=rsqrt(max(1e-15f,dot(N,N)));if(N.y<0)N=-N;
    }else N=normalize(N);
    float bankMask=faststep(-1.1f,-.025f,in.depth);
    float bank=bankMask>0.f ? bankMask*(.82f+.18f*fb(pos*1.3f)):0.f;
    bool allSoil=simd_all(1.f-N.y>=.4f || p.y<=.05f);
    float meadowPatch=0.f,s=0.f,stone=1.f;
    if(!allSoil){
      meadowPatch=fb(pos/28);
      s=fb(pos/95)*.55+meadowPatch*.3+fb(pos/7)*.15;
      stone=max(faststep(.09f,.4f,1-N.y),1-faststep(.60f,2.5f,p.y+s-.45f));
      allSoil=simd_all(stone>=1.f);
    }
    if(allSoil) {
      Sample soil=material(atlas,9,pos/(5.8f*f.groundScale.y));
      albedo=soil.rgb;ao=.32f+.68f*soil.ao;rough=soil.rough;
      if(bank>0.f){
        albedo=mix(albedo,soil.rgb*float3(.71,.74,.72),bank);
        rough=mix(rough,.54f,bank);
      }
      N=surfaceNormal(N,mix(normalize(soil.normal),soil.normal,bank),.72);
    }else{
      float2 xy=pos+float2(fb(pos/110),fb(pos/112+3))*25+float2(meadowPatch,fb(pos/24+12))*4;
      Sample meadow=material(atlas,0,xy/(90.f*f.groundScale.x));
      float tuftW=faststep(.26f,.78f,s)*.84;
      Sample vegetation;
      if(simd_any(tuftW>0.f)){
        Sample tufts=material(atlas,3,float2(xy.x+xy.y,xy.y-xy.x)/(38.f*f.groundScale.x));
        vegetation=blendMat(meadow,tufts,tuftW);
      }else{
        vegetation={meadow.rgb,normalize(meadow.normal),meadow.ao,meadow.rough};
      }
      // At zero close-up weight, detail contributes the identity. Skip
      // the three samples only when every active neighbour is out of range.
      Sample detail={float3(1),float3(0),1.f,1.f};
      if(simd_any(dist<90.f))detail=material(atlas,6,(pos+.3f*float2(fb(pos*.5f),fb(pos*.5f+4)))/2.5);
      float patch=fb(pos/315.f)*.7+fb(pos/105.f)*.3;
      float3 lower=vegetation.rgb*mix(float3(.87f,1.27f,1.52f),float3(1.14f,1.37f,1.58f),faststep(.2f,.8f,patch));
      float closeDetail=1-faststep(8.0f,90.0f,dist);
      lower=mix(lower,float3(dot(lower,float3(.3,.52,.18))),.39f);
      vegetation.rgb=lower*(.77f+.39f*s)*mix(float3(.94),.43f+1.22f*detail.rgb,closeDetail);
      vegetation.rgb *= 0.86f+0.27f*fb(pos/9)+0.08f*fb(pos/2.4f);
      vegetation.normal=normalize(vegetation.normal+detail.normal*closeDetail*.81f);
      vegetation.ao*=mix(1.0f,detail.ao,closeDetail);
      float drying=faststep(.075f,.975f,f.foliage.z+(.5f-patch)*.53f);
      float dormancy=1.f-f.foliage.x;
      if(drying>0.f || dormancy>0.f){
        float grass=dot(vegetation.rgb,float3(.26f,.617f,.123f));
        vegetation.rgb=mix(vegetation.rgb,float3(1.34f,1.23f,.926f)*grass,drying);
        vegetation.rgb=mix(vegetation.rgb,float3(.94f,.883f,.752f)*grass,dormancy*.57f);
      }
      float soilMix=max(stone,drying*.46f);
      if(simd_any(soilMix>0.f || bank>0.f)){
        Sample soil=material(atlas,9,pos/(5.8f*f.groundScale.y));
        Sample a=blendMat(vegetation,soil,soilMix);
        albedo=a.rgb;ao=.32+.68*a.ao;rough=a.rough;
        albedo=mix(albedo,soil.rgb*float3(.71,.74,.72),bank);
        rough=mix(rough,.54f,bank);
        N=surfaceNormal(N,mix(a.normal,soil.normal,bank),.72);
      }else{
        albedo=vegetation.rgb;ao=.32+.68*vegetation.ao;rough=vegetation.rough;
        N=surfaceNormal(N,vegetation.normal,.72);
      }
    }
    if(paint[0]){
      const uint word=surveyInk(paint,pos);
      const float2 dx=dfdx(pos),dy=dfdy(pos);
      if(word || f.flags.y>1.5f)coatGround(word,pos,dx,dy,f.flags.y>1.5f,atlas,albedo,N,rough,ao);
    }
    if constexpr (allowDynamic) {
      if(f.flags.y==1.f){
        float d=abs(fract(p.y/2+.5)-.5);
        albedo*=mix(.4,1.0,smoothstep(0.0f,max(.02f,fwidth(p.y)*.65f),d));
      }
    }
  }else if(hasWater && (waterOnly || in.type==1)) {
    float2 dx=dfdx(pos),dz=dfdy(pos);
    float aa=clamp(fwidth(in.depth)*1.25f,.024f,.36f);
    if(in.depth<-.018f)discard_fragment();
    float footprint=sqrt(max(dot(dx,dx),dot(dz,dz)));
    float depth=max(0.f,in.depth);
    float seconds=f.current.x;
    float2 flow=float2(in.tint.xy);
    float speed=length(flow);
    float2 drift=flow*(min(2.62f,speed)/max(.001f,speed));
    float2 air=float2(.157f,.242f)*(.85f+f.flags.w);
    float2 v=drift*.94f+air*(1.f-faststep(.08f,.85f,speed));
    float phase=fract(seconds*(160.f/1024.f));
    float waveMix=faststep(.13f,.87f,abs(phase*2.f-1.f));
    gradient2d gMacro=gradient2d(dx*(1.f/24.f),dz*(1.f/24.f));
    gradient2d gMicro=gradient2d(eddy(dx)*.146f,eddy(dz)*.146f);
    float4 swell=(waveMix<1.f)?surfaceCurrent(atlas.waves,pos,v,gMacro,gMicro,phase):float4(0);
    if(waveMix>0.f){
      float4 b=surfaceCurrent(atlas.waves,pos,v,gMacro,gMicro,fract(phase+.5f));
      swell=(waveMix>=1.f)?b:mix(swell,b,waveMix);
    }
    float time=6.2831853f*fract(seconds*(137.f/1024.f));
    float distNoise=fb(pos*.079f);
    float2 dir=swell.xy*(.89f+min(speed,1.46f)*.38f+f.flags.w*.58f);
    dir+=float2(.021,.028)*filteredSlope(dot(pos,float2(.45,.78))+distNoise*6.7f-time,1.8f,footprint);
    dir+=float2(-.022,.016)*filteredSlope(dot(pos,float2(-.68,.44))+distNoise*3.f-time,1.4f,footprint);
    N=normalize(float3(dir.x,1,dir.y));
    float facing=saturate(dot(eye,N));
    float fg=1.f-facing,fg2=fg*fg;
    float fres=.022f+.91f*(fg2*fg2*sqrt(fg));
    float3 reflection=environment(atlas,reflect(-eye,N));
    float cover=smoothstep(-aa,.073f+aa,depth);
    float3 bot=0;
    if(depth<28.f || cover<1.f) bot=atlas.maps[9].sample(tile,(pos+dir*min(depth,.85f))/5.8f,gradient2d(dx/5.8f,dz/5.8f)).rgb;
    float3 through=exp(-depth*float3(1.13f,.63f,.53f));
    float3 absorption=mix(float3(.051,.192,.194),float3(.112,.271,.251),distNoise);
    float3 base=mix(absorption,bot*float3(.71,.79,.78),through);
    float pollutant=saturate(float(in.tint.z)*1.2f);
    base=mix(base,float3(.32,.277,.147),pollutant);
    float glints=faststep(.55f,.85f,swell.z)*(1.f-faststep(.20f,.83f,footprint));
    float edge=1.f-smoothstep(.04f,.69f+aa,depth+.17f*(swell.z-.5f));
    float foam=edge*glints*(.17f+.26f*min(speed,1.51f));
    foam+=max(0.f,glints-.60f)*.093f*faststep(.33f,1.8f,speed);
    albedo=sqrt(max(float3(0),mix(base*base,reflection,saturate(fres+.019f))));
    albedo*=.934f+.125f*swell.z;
    if(f.current.w>.5f){
        float3 churn=0;
        for(uint n=0;n<uint(f.current.w);++n){
            churn=max(churn,vesselWash(pos,p.y,footprint,f.eyeTime.w,wakes[n*2u],wakes[n*2u+1u]));
        }
        albedo*=1.f-.35f*churn.y;
        albedo=mix(albedo,float3(.172f,.396f,.412f),churn.z);
        N=normalize(N+float3(dir.x,.13f,dir.y)*churn.z*1.35f);
        foam+=churn.x*(.74f+.42f*swell.z);
    }
    albedo=mix(albedo,float3(.79,.848,.824),saturate(foam));
    albedo=mix(bot*float3(.71,.74,.72),albedo,cover);
    rough=mix(.53f,.198f+.137f*faststep(.06f,.64f,footprint)+min(.1f,5.f*swell.w),cover);
    if constexpr (allowDynamic) {
      if(f.windSnow.w>.02f) {
        // Shallow or sheltered edges freeze before deep shipping channels.
        float grain=.61f*fb(pos*.135f)+.39f*fb(pos*1.14f);
        float ice=faststep(.41f,.87f,f.windSnow.w+grain*.41f-depth*.185f-speed*.18f);
        N=normalize(mix(N,float3(.036f*grain,1.f,.026f*(grain-.5f)),ice));
        albedo=mix(albedo,float3(.621f,.786f,.834f)*(.87f+grain*.26f),ice);
        rough=mix(rough,.469f,ice);
      }
    }
    in.travel=float3(v.x,0,v.y)*f.current.z;
    spec=.022f;
  }else if(pass==Domain::cars){
    Coating coat=vehicleCoat(in,eye,atlas,f.eyeTime.w,1.f-light);
    albedo=coat.base;N=coat.normal;emission=coat.glow;
    ao=coat.ao;rough=coat.rough;spec=coat.spec;reflectedLight=coat.indirect;
  }else if((sites || harbor) && ((in.type>=180 && in.type<=228) || (harbor && in.type>=300 && in.type<=317))){
    if constexpr (sites) { if(f.size.x<-1.f)discard_fragment(); }
    Coating coat=libraryCoat<harbor>(in,eye,atlas,f.englishSigns>.5f);
    albedo=coat.base;N=coat.normal;emission=coat.glow;
    ao=coat.ao;rough=coat.rough;spec=coat.spec;reflectedLight=coat.indirect;
  }else if(harbor && in.type==234){
    float3 faceN=cross(dfdx(relative),dfdy(relative));N=faceN*rsqrt(max(1e-16f,dot(faceN,faceN)));
    if(dot(N,eye)<0.f)N=-N;
    bool glass=distance(albedo,float3(.188f,.282f,.345f))<.025f;
    float3 reflection=environment(atlas,reflect(-eye,N));
    float hf=1.f-saturate(dot(N,eye)),hf2=hf*hf;
    float fresnel=hf2*hf2;
    float2 uv=abs(N.y)>.68f ? in.tex:float2(in.tex.x+in.tex.y,in.depth);
    float tide=1.f-smoothstep(-.25f,1.4f,in.depth);
    float stain=fb(uv*float2(4.5f,.24f))*.18f+.85f;
    float seam=1.f-smoothstep(.004f,max(.007f,fwidth(uv.x)/6.f),abs(fract(uv.x/5.8f)-.5f));
    albedo*=glass ? 1.f:(1.f-.13f*tide-.10f*seam)*(stain+.053f*fb(uv*4.f));
    albedo=mix(albedo,sqrt(max(reflection,float3(0))),glass?.43f+.32f*fresnel:.034f+.17f*fresnel);
    ao=.89f+.11f*N.y;
    rough=glass?.14f:mix(.44f,.28f,tide);spec=glass?.18f:.052f;
  }else if(pass==Domain::people){
    N=N*rsqrt(max(dot(N,N),1e-9f));
    if(dot(N,eye)<0.f)N=-N;
    // Sampling footprint is measured in rest-pose metres. Fade the weave
    // and pores below Nyquist so they follow the garment in motion without
    // turning into a checkerboard at street-view distances.
    float2 coord=in.tex;
    float2 cdx=dfdx(coord),cdy=dfdy(coord);
    float footprint=sqrt(max(dot(cdx,cdx),dot(cdy,cdy)));
    float nearFabric=1.f-faststep(2.6f,10.8f,dist);
    float detail=nearFabric>0.f ? nearFabric*(1.f-faststep(.00086f,.0036f,footprint)):0.f;
    float textile=detail>.003f ? seed2(floor(coord*518.f))-.5f:0.f;
    const float rim=1.f-saturate(dot(eye,N));
    if(in.depth<=-11.f && in.depth>=-23.f) {
        const uint h=uint(-in.depth);
        const bool metal=h==13||h==18||h==21||h==23;
        const bool rubber=h==15||h==22;
        const float fres=rim*rim*rim*rim;
        rough=rubber?.72f:metal?.235f:h==19?.112f:.32f;
        spec=rubber?.013f:metal?.29f:h==19?.142f:.076f;
        albedo*=1.f+detail*textile*(rubber?.154f:.046f);
        if(!rubber) {
            float3 R=reflect(-eye,N);
            float band=smoothstep(-.12f,.04f,R.y);
            float3 I=mix(float3(.11f,.12f,.09f),float3(.37f,.46f,.56f),band);
            albedo+=I*(fres*.24f+(metal?.136f:.028f))*(.7f+.3f*light);
        }
        if(h==16||h==17)emission+=albedo*(.41f+1.3f*(1.f-light));
    }else if(in.depth==-3.f || in.depth==-6.f || in.depth<=-24.f){
        bool lip=in.depth<=-24.f;
        rough=lip?.411f:.583f;spec=lip?.021f:.016f;
        float wrap=saturate(.38f-dot(N,sun));
        float neck=(1.f-smoothstep(1.46f,1.545f,coord.y))*smoothstep(1.36f,1.46f,coord.y);
        albedo*=(1.f-.174f*neck)*(.978f+.033f*detail*textile);
        emission+=albedo*albedo*float3(.096f,.047f,.031f)*(.64f*wrap+.37f*rim)*light;
    }else if(in.depth==-4.f || in.depth==-9.f || in.depth==-10.f){
        float fiber=0.f;
        if(detail>0.f){
            float f=coord.x+.026f*sin(22.f*coord.y+1.36f)+.21f*coord.y;
            fiber=sin(1332.f*f+sin(336.f*f))*.031f+.033f*cos(492.f*f);
        }
        rough=.484f;spec=.027f;
        albedo*=.874f+detail*(fiber+.091f*textile);
        albedo+=float3(.068f,.063f,.053f)*(rim*rim)*saturate(.4f+N.y*.63f);
    }else{
        float weave=0.f,fold=0.f;
        if(nearFabric>0.f){
            float grain=dot(coord,float2(1.f,.314f));
            float nap=detail>0.f ? sin(grain*1434.f)*sin(coord.y*1681.f):0.f;
            fold=.036f*sin(59.f*coord.y+7.f*sin(grain*13.f))+.027f*cos(107.f*grain+5.f*coord.y);
            weave=detail*(.086f*textile+.022f*nap);
        }
        float sheen=rim*rim*rim;
        float cover=faststep(.41f,.92f,coord.y)*(1.f-faststep(.925f,1.105f,coord.y));
        albedo*=1.f+weave+fold*nearFabric-(in.depth==-2.f?.19f:.046f)*cover;
        albedo+=float3(.042f,.04f,.037f)*sheen;
        rough=in.depth==-2.f ? .855f:.768f;spec=.016f;
    }
    ao=.73f+.27f*saturate(in.tex.y*4.8f);
  }else if(street && in.type==231){
    if(fract(in.tex.x)>in.tex.y)discard_fragment();
    N=float3(0,1,0);rough=.58;
    albedo*=.73+.29*atlas.maps[15].sample(tile,pos/1.1f).r;
  }else if(pass==Domain::blocks){
    uint pattern=in.type;
    float key=float(in.normal.y),kind=float(in.normal.z);
    float3 face=cross(dfdx(relative),dfdy(relative));
    N=face*rsqrt(max(1e-18f,dot(face,face)));
    if(dot(N,eye)<0)N=-N;
    float3 variation=float3(in.tint);
    float exposure=seed2(float2(3.f+key,key*3.41));
    float3 rawTan=abs(N.y)>.97f ? float3(-N.y,N.x,0.f):float3(N.z,0.f,-N.x);
    float3 tangent=rawTan*rsqrt(max(1e-12f,dot(rawTan,rawTan)));
    if(pattern<171) {
      bool glazed=pattern>=164 || pattern==170;
      bool shop=pattern==170;
      bool shed=pattern==163;
      float panel=shop?2.46f:shed?3.54f:glazed?mix(1.26f,1.72f,exposure):2.56f+exposure*.59f;
      float2 grid=float2(in.tex.x/panel+.5f,in.depth/3.28f);
      float2 cell=fract(grid),gap=min(cell,1-cell);
      float2 pixel=max(fwidth(grid),float2(.001));
      float density=max(pixel.x,pixel.y);
      float lod=facadeDetail(pixel);
      float2 seed=floor(grid)+float2(key*7.3f,key*.17f);
      float coin=mix(.5f,seed2(seed),lod);
      float suite=seed2(floor(seed/float2(3,1)));
      float unit=mix(.5f,suite,lod);
      float2 bevel=glazed?float2(.027,.053):float2(.142,.201);
      if(shed)bevel=float2(.042,.312);
      if(shop)bevel=float2(.028,.075);
      float2 aa=clamp(pixel*.46f,float2(.0012),float2(.35));
      float2 frame=facadeBar(grid,pixel,bevel);
      float wall=facadeGrid(frame);
      float opacity=1.f-wall;
      float3 unperturbed=N;
      // Average the two opposite bevel normals when the entire mullion
      // lands in one pixel. Alternating their signs would flash the sky.
      float ridge=frame.x*(cell.x<.5f?-1.f:1.f)*(1.f-faststep(bevel.x,2.5f*bevel.x,pixel.x));
      N=normalize(N+tangent*ridge*.1f*lod);
      float3 substrate=0;
      float brickAO=1.f,brickRough=.81f;
      if(simd_any(wall>0.f)){
        float trim=facadeGrid(facadeBar(grid,pixel,bevel-.021f));
        float gasket=saturate((wall-trim)/max(.0001f,wall));
        int materialIndex=pattern<163?32+3*int(pattern-160):41;
        float2 exterior=in.tex/float2(3.68f,3.27f)+float2(key*.305f,0);
        Sample brick=material(atlas,materialIndex,exterior);
        float3 cast=mix(float3(1,.89,.77),float3(.83,.91,1.05),seed2(float2(key,8)));
        cast=mix(cast,variation,.42f);
        substrate=brick.rgb*cast*(glazed?.84f:1.16f);
        float ledge=facadeBar(grid.y,pixel.y,.0195f);
        if(glazed)substrate=mix(substrate,float3(.21,.245,.256),.26f);
        substrate=mix(substrate,float3(.122,.144,.153),gasket*.89f);
        substrate*=1.f-.17f*ledge*lod;
        N=surfaceNormal(N,brick.normal,wall*.36f);
        brickAO=brick.ao;brickRough=brick.rough;
      }
      float3 glazing=0;
      if(opacity>0.f){
        float3 reflected=reflect(-eye,normalize(N+.012f*lod*(coin-.5f)));
        float3 skyReflection=sqrt(max(float3(0.f),environment(atlas,reflected)));
        float height=faststep(0.f,.11f,reflected.y);
        float3 horizon=mix(float3(.109,.141,.139),float3(.27,.316,.347),faststep(-.64f,.18f,reflected.y));
        skyReflection=mix(horizon,skyReflection,.12f+.88f*height);
        float fresBase=1.f-saturate(dot(eye,unperturbed)),f2=fresBase*fresBase;
        float fresco=f2*f2;
        float reflectivity=glazed?.38f:.245f;
        float3 room=glazed?float3(.105,.163,.184):float3(.156,.159,.155);
        float3 tint=mix(float3(.605,.776,.861),float3(.835,.844,.837),exposure);
        float3 lamp=mix(float3(1,.57,.267),float3(.915,.914,.962),glazed?.81f*unit:.26f*unit);
        float curtain=.78f+.28f*coin;
        float strip=0;
        float interior=(1.f-faststep(325.f,430.f,dist))*(1.f-faststep(.085f,.38f,density));
        if(interior>0.f && opacity>.01f) {
          // Parallax room. Intersect a virtual unit box behind the glass; no interior geometry.
          float3 ray=normalize(float3(-dot(eye,tangent)*4.15f/panel,-eye.y*1.29f,max(.075f,dot(eye,unperturbed))));
          float3 start=float3(cell,.00001f);
          float3 farWall=select(float3(0),float3(1),ray>=0);
          float3 travel=abs(farWall-start)/max(abs(ray),float3(.0001f));
          float hit=min(min(travel.x,travel.y),travel.z);
          float3 q=start+ray*hit;
          float back=step(.999f,q.z),ceiling=step(.996f,q.y),floorLevel=1.f-step(.007f,q.y);
          float occlusion=saturate(.84f-.53f*q.z+.15f*q.y+.23f*back);
          float3 lining=mix(float3(.33,.315,.287),float3(.46,.477,.477),unit);
          float3 cavity=lining*occlusion*(1.f-.63f*floorLevel);
          float blind=step(.67f,coin)*smoothstep(-aa.y,aa.y,cell.y-1.f+(coin-.62f)*1.9f);
          float strips=.94f-.22f*stripeCoverage(cell.y*21.f,pixel.y*21.f,.47f);
          cavity=mix(cavity,float3(.43,.435,.417)*strips,blind*.87f);
          float edge=max(.006f,.5f*density);
          strip=interior*ceiling*faststep(.19f-edge,.19f+edge,q.x)*(1.f-faststep(.86f-edge,.86f+edge,q.x))*
                faststep(.29f-edge,.29f+edge,q.z)*(1.f-faststep(.436f-edge,.436f+edge,q.z));
          float jamb=1.f-faststep(0.f,.034f,min(gap.x-bevel.x,gap.y-bevel.y));
          room=mix(room,cavity*(1.f-.43f*jamb),interior);
        }
        glazing=mix(room*curtain,skyReflection*tint,reflectivity+.58f*fresco);
        float g=glazed?.27f:.34f;
        float lit=mix(g,smoothstep(1.f-g,1.04f-g,suite),lod);
        float lobby=shop?(kind==5.f?.69f:.41f):0;
        emission=lamp*opacity*(lit*(.035f+.34f*coin)*(.53f+.47f*exposure)+lobby*.36f+strip*.9f);
      }
      albedo=mix(substrate,glazing,opacity);
      ao=mix(.56f+.44f*brickAO,1.f,opacity)*(.66f+.34f*faststep(.2f,4.5f,in.depth));
      rough=mix(brickRough,.12f+.083f*coin,opacity);
      spec=mix(.034f,.108f,opacity);
    }else{
      // A screen-derived tangent dotted with a large world position makes
      // mortar and roof seams swim. Use the mesh's local coordinates.
      float2 uv=abs(N.y)>.53f ? pos:float2(in.tex.x,in.depth);
      int layer=pattern==173?18:pattern==175?44:pattern>=176?41:21;
      Sample building=material(atlas,layer,uv/(pattern==175?2.82f:4.64f));
      float3 coat=pattern==175 ? mix(float3(.76,.71,.694),float3(1.08,.86,.76),exposure):
        pattern==173?float3(1.19,1.176,1.123):
        pattern==171?mix(float3(.53,.537,.537),float3(1.23,1.2,1.16),exposure):float3(.847,.854,.862);
      albedo=building.rgb*coat;
      rough=building.rough;ao=.26+.74*building.ao;
      N=surfaceNormal(N,building.normal,.45f);
      if(pattern==171 || pattern==176) {
        float seam=facadeBar(uv.x*.53f-.5f,fwidth(uv.x)*.53f,.014f);
        albedo*=1.f-seam*.24f*(1.f-faststep(100.f,390.f,dist));
        albedo*=mix(.72f,1.04f,faststep(.15f,.76f,fb(uv*.27f)));
      }
      if(pattern==178){albedo*=.93f-.38f*stripeCoverage(in.depth*12.f,fwidth(in.depth)*12.f,.46f);rough=.39f;}
      if(pattern==179){
        float r=length(in.tex);
        float grille=stripeCoverage(r*10.5042f,fwidth(r)*10.5042f,.5f);
        albedo*=mix(.15f,.39f,grille)+.48f*faststep(.88f,.94f,r);
      }
      if(pattern==177){spec=.1f;rough=.34f;albedo*=.66f;}
    }
  }else if(street && in.type==247u){
    float halfSpan=float(in.normal.x),run=float(in.normal.y);
    bool left=in.normal.z>.5h;
    float2 local=in.tex;
    bool side=abs(abs(local.x)-halfSpan)<.074f && fract(local.y/1.736f)<.565f;
    bool stop=local.y>run-.276f && abs(local.x)<halfSpan+.07f;
    float2 q=(local-float2(0,run*.485f))/min(.773f,run/6.35f);
    float glyph=signalStroke(q,float2(0,-2.34f),float2(0,left ? -.32f:1.22f),.138f);
    if(left){
        float radius=max(abs(length(q-float2(-.613f,-.32f))-.613f)-.127f,max(-.613f-q.x,-.32f-q.y));
        float head=max(max(-1.294f-q.x,q.x+.48f),abs(q.y-.293f)-(q.x+1.294f)*.69f);
        glyph=min(glyph,min(radius,head));
    }else{
        glyph=min(glyph,max(max(q.y-2.48f,1.07f-q.y),abs(q.x)-(2.48f-q.y)*.403f));
    }
    if(!(side||stop||glyph<=0))discard_fragment();
    N=float3(0,1,0);rough=.714f;spec=.046f;ao=.97f;
  }else if(street && in.type==248u){
    // Framed laminated panes. Single-surface coverage lets passengers,
    // lights and trees remain visible without an extra sorted glass pass.
    float3 face=cross(dfdx(relative),dfdy(relative));
    N=face*rsqrt(max(1e-17f,dot(face,face)));
    if(dot(eye,N)<0.f)N=-N;
    float grazing=1.f-saturate(dot(eye,N));
    float frost=grazing*grazing;
    float coverage=.23f+.34f*frost;
    float noise=fract(52.982f*fract(dot(floor(in.pos.xy),float2(.06711056f,.00583715f))));
    float3 reflection=environment(atlas,reflect(-eye,N));
    if(in.depth<.5f && noise>coverage)discard_fragment();
    float3 base=in.depth>.5f?float3(.15f,.215f,.245f):float3(.375f,.55f,.59f);
    albedo=mix(base,sqrt(max(0.f,reflection))*float3(.79f,.9f,.94f),.42f+.46f*frost);
    rough=.124f;spec=.122f;ao=.94f;
  }else if(street && in.type==252u){
    // Retroreflective road signs. Glyphs share the single native type
    // atlas. Mounts and backing plates are separate, opaque geometry.
    const float2 uv=in.tex;
    const float r=length(uv);
    const float aa=clamp(length(fwidth(uv))*.54f,.0015f,.125f);
    const float3 red=float3(.819f,.08f,.049f),white=float3(.944f,.946f,.925f),ink=float3(.054f,.059f,.065f);
    uint type=uint(in.normal.z+.5h);
    float3 face=white;
    if(type==6u || type==7u){
        bool header=type==6u;
        face=float3(in.tint);
        float tone=dot(face,float3(.24f,.63f,.13f));
        float3 text=tone>.61f ? ink:white;
        uint value=uint(round(in.normal.x));
        uint n=header || value>=100u ? 3u:value>=10u ? 2u:1u;
        float k=0.f;
        for(uint j=0;j<n;++j){
          uint divisor=n-j==3u ? 100u:n-j==2u ? 10u:1u;
          uint ch=header ? (value==1u ? kRapidWord[j]:kBusWord[j]):(value/divisor)%10u;
          float2 glyph=float2((uv.x-.477f*(float(j)-.5f*float(n-1u)))/.619f,uv.y/1.51f)+.5f;
          k=max(k,marineMark(glyph,ch,atlas));
        }
        face=mix(face,text,k*(1.f-smoothstep(.11f,.32f,aa)));
        if(!header && abs(uv.y)>.91f)face*=.84f;
    }else if(type==0u){
        uint value=uint(round(in.normal.x));
        float border=smoothstep(.757f-aa,.757f+aa,r)*(1-smoothstep(.967f-aa,.967f+aa,r));
        face=mix(white,red,border);
        uint n=value>=100u?3u:value>=10u?2u:1u;
        float width=n==3u?.399f:.508f;
        float height=n==3u?.784f:.935f;
        float k=0.f;
        for(uint j=0u;j<n;++j){
            uint div=(n-j)==3u ? 100u:(n-j)==2u ? 10u:1u;
            float dx=(float(j)-.5f*float(n-1u))*width;
            float2 q=float2((uv.x-dx)/width,uv.y/height)+.5f;
            k=max(k,marineMark(q,(value/div)%10u,atlas));
        }
        if(value==999u){
            // End of the posted limit.
            float slash=abs(uv.x-uv.y)*.7071f;
            face=mix(white,ink,1.f-smoothstep(.099f-aa,.099f+aa,slash));
        }else face=mix(face,ink,k*(1-smoothstep(.029f,.12f,aa)));
    }else if(type==1u){
        float d=max(uv.y,max(.8660254f*uv.x-.5f*uv.y,-.8660254f*uv.x-.5f*uv.y));
        face=mix(white,red,smoothstep(.386f-aa,.386f+aa,d)*(1-smoothstep(.574f-aa,.574f+aa,d)));
    }else if(type==2u){
        float d=abs(uv.x)+abs(uv.y);
        face=mix(float3(.99f,.719f,.065f),white,smoothstep(.799f-aa,.799f+aa,d));
        face=mix(face,ink,smoothstep(.968f-aa,.968f+aa,d)*(1-smoothstep(1.033f-aa,1.033f+aa,d)));
    }else if(type==3u){
        float q=max(max(abs(uv.x),abs(uv.y)),.70710678f*(abs(uv.x)+abs(uv.y)));
        float k=smoothstep(.809f-aa,.809f+aa,q)*(1-smoothstep(.881f-aa,.881f+aa,q));
        for(uint j=0;j<4;++j){
          float2 g=float2((uv.x-.385f*(float(j)-1.5f))/.456f,uv.y/.519f)+.5f;
          k=max(k,marineMark(g,kStopWord[j],atlas));
        }
        face=mix(red,white,k);
    }else if(type==4u && in.normal.x>=16.h){
        // Blue lane-use diagrams read the same turn mask as the lane router.
        uint value=uint(round(in.normal.x));
        float edge=max(abs(uv.x),abs(uv.y));
        float outline=1.f-smoothstep(.026f-aa,.026f+aa,abs(edge-.913f));
        float3 field=float3(.032f,.299f,.586f);
        float symbol=0.f;
        if(value>=32u){
            field=float3(.035f,.371f,.395f);
            for(uint j=0;j<3u;++j){
                uint ch=value==33u?kRapidWord[j]:kBusWord[j];
                float2 glyph=float2((uv.x-.498f*(float(j)-1.f))/.601f,uv.y/.928f)+.5f;
                symbol=max(symbol,marineMark(glyph,ch,atlas));
            }
            float bar=signalStroke(uv,float2(-.62f,-.549f),float2(.62f,-.549f),.049f);
            symbol=max(symbol,1.f-smoothstep(-aa,aa,bar));
        }else{
            bool direct=(value&2u)!=0u;
            float glyph=signalStroke(uv,float2(0,-.692f),float2(0,direct?.653f:-.148f),.074f);
            if(direct){
                glyph=min(glyph,signalStroke(float2(abs(uv.x),uv.y),float2(0,.653f),float2(.246f,.378f),.081f));
            }
            for(int k=-1;k<=1;k+=2){
                if((value & (k<0 ? 1u:4u))==0u)continue;
                float2 q=float2(uv.x*float(k),uv.y-(direct ? -.027f:.128f));
                glyph=min(glyph,signalStroke(q,float2(0,-.28f),float2(.225f,0),.075f));
                glyph=min(glyph,signalStroke(q,float2(.225f,0),float2(.674f,0),.075f));
                glyph=min(glyph,signalStroke(float2(q.x,abs(q.y)),float2(.674f,0),float2(.426f,.223f),.079f));
            }
            if((value&8u)!=0u && (value&1u)==0u){
                float ring=max(abs(length(uv-float2(-.271f,.186f))-.271f)-.072f,.186f-uv.y);
                glyph=min(glyph,ring);
                glyph=min(glyph,signalStroke(uv,float2(0,.193f),float2(0,0),.074f));
                glyph=min(glyph,signalStroke(uv,float2(-.542f,.194f),float2(-.542f,-.187f),.074f));
                glyph=min(glyph,signalStroke(float2(abs(uv.x+.542f),uv.y),float2(0,-.187f),float2(.168f,-.038f),.067f));
            }
            symbol=1.f-smoothstep(-aa,aa,glyph);
        }
        face=mix(field,white,max(outline,symbol));
    }else if(type==4u){
        float edge=max(abs(uv.x),abs(uv.y));
        float hook=max(abs(length(uv-float2(0,.192f))-.406f)-.091f,.192f-uv.y);
        float stem=max(abs(uv.x-.406f)-.091f,abs(uv.y+.263f)-.455f);
        float head=max(abs(uv.x+.406f)-.314f,abs(uv.y-abs(uv.x+.406f)+.255f)-.126f);
        float tail=max(abs(uv.x+.406f)-.091f,abs(uv.y)-.241f);
        float shape=min(min(hook,stem),min(head,tail));
        face=mix(white,float3(.027f,.307f,.619f),smoothstep(-aa,aa,shape)*(1-smoothstep(.884f-aa,.884f+aa,edge)));
    }else{
        // Separate rectangular advance display. The normal traffic
        // signal is the only light authorising travel beyond the box.
        bool enter=in.normal.y==1.h,lit=in.normal.y!=3.h;
        float3 lamp=enter?float3(1.91f,1.29f,.018f):float3(2.06f,.038f,.014f);
        float edge=max(abs(uv.x),abs(uv.y));
        float bezel=smoothstep(.91f-aa,.91f+aa,edge);
        float3 panel=mix(float3(.009f,.014f,.022f),float3(.095f,.11f,.12f),bezel);
        if(lit) {
            float word=0.f;
            // The Chinese UI alternates both languages every two real
            // seconds. All boards share the display clock, even on fast-forward.
            bool chinese=in.normal.x<.5h && fract(f.current.x*.25f)<.5f;
            if(chinese) {
                uint glyph=enter?62u:38u;
                float2 size=float2(.804f,1.48f);
                float inkL=marineMark((uv+float2(.41f,0))/size+.5f,glyph,atlas);
                float inkR=marineMark((uv-float2(.41f,0))/size+.5f,glyph+1u,atlas);
                word=max(inkL,inkR);
            }else{
                uint count=enter?5u:4u;
                float step=1.57f/float(count);
                for(uint j=0u;j<count;++j) {
                    float dx=(float(j)-.5f*float(count-1u))*step;
                    float2 q=float2((uv.x-dx)/step,uv.y/1.04f)+.5f;
                    word=max(word,marineMark(q,enter?kEnterWord[j]:kWaitWord[j],atlas));
                }
            }
            float rim=1.f-smoothstep(.027f-aa,.027f+aa,abs(edge-.857f));
            panel+=lamp*(word+rim*.46f);
        }
        return {half4(safeColor(panel),1.h),surfaceMotion(relative,in.travel,f)};
    }
    float3 faceNormal=cross(dfdx(relative),dfdy(relative));
    N=faceNormal*rsqrt(max(dot(faceNormal,faceNormal),1e-16f));
    if(dot(N,eye)<0)N = -N;
    albedo=face;rough=.436f;ao=.93f;spec=.047f;
    emission=face*face*(.038f+.28f*(1.f-f.season.x));
  }else if(street && in.type==253){
    float2 uv=in.tex;
    int code=int(in.normal.x);
    if(code==8) {
        uint seconds=uint(round(in.depth));
        uint digit=uv.x<.5f ? seconds/10u:seconds%10u;
        float2 cell=float2(fract(uv.x*2.f)*6.f-.5f,uv.y*7.f-.5f);
        int2 led=int2(floor(cell));
        uint bit=uint(clamp(5-led.y,0,5)*5+clamp(4-led.x,0,4));
        float on=all(led>=0)&&all(led<int2(5,6)) ? float((routeGlyphs[digit]>>bit)&1u):0.f;
        float2 d=fract(cell)-.5f;
        float phosphor=mix(.73f,1.f,1.f-smoothstep(.36f,.55f,length(d)));
        float fade=smoothstep(.6f,1.8f,length(fwidth(cell)));
        float3 panel=albedo*mix(on*phosphor,.23f,fade);
        return {half4(safeColor(panel+.006f),1.h),surfaceMotion(relative,in.travel,f)};
    }
    float pixel=clamp(length(fwidth(uv))*.36f,.012f,.23f);
    float shape=length(uv)-.94f;
    if(code>=6){
        bool moving=code==7;
        float2 neck=moving?float2(.084f,.333f):float2(0,.333f);
        float2 hip=float2(-neck.x,-.144f);
        float head=length(uv-float2(neck.x*1.75f,.627f))-.156f;
        float body=signalStroke(uv,neck,hip,.149f);
        float step=moving?.393f:.12f;
        float2 elbow=float2(moving?.315f:.237f,moving?.057f:.061f);
        float limbs=signalStroke(uv,neck,elbow,.081f);
        limbs=min(limbs,signalStroke(uv,elbow,moving?float2(.529f,.149f):float2(.237f,-.196f),.081f));
        float2 wrist=moving?float2(-.491f,-.037f):float2(-.237f,-.196f);
        limbs=min(limbs,signalStroke(uv,neck,float2(-.257f,.146f),.081f));
        limbs=min(limbs,signalStroke(uv,float2(-.257f,.146f),wrist,.081f));
        limbs=min(limbs,signalStroke(uv,hip,float2(-step,-.742f),.102f));
        limbs=min(limbs,signalStroke(uv,hip,float2(step,-.742f),.102f));
        shape=min(min(body,head),limbs);
    } else if(code!=0){
        float2 q=code==1?float2(uv.y,-uv.x):code==3?float2(uv.y,uv.x):code==5?-uv:uv;
        float shaft=max(abs(q.x)-.119f,abs(q.y+.114f)-.621f);
        float tip=max(abs(q.x)-.68f,abs(q.y+abs(q.x)*.84f-.648f)-.157f);
        shape=min(shaft,tip);
        if(code==4){
            float hook=max(abs(length(uv-float2(0,.19f))-.364f)-.112f,.19f-uv.y);
            float stem=max(abs(uv.x-.364f)-.112f,abs(uv.y+.23f)-.44f);
            float head=max(abs(uv.x+.364f)-.376f,abs(uv.y-abs(uv.x+.364f)+.21f)-.159f);
            shape=min(min(hook,stem),min(head,max(abs(uv.x+.364f)-.112f,abs(uv.y)-.203f)));
        }
        if(code==5 && in.normal.y<1.5h) shape=max(abs(abs(q.x)-abs(q.y))-.155f,max(abs(q.x),abs(q.y))-.68f);
    }
    float coverage=1.f-smoothstep(-pixel,pixel,shape);
    float fade=smoothstep(.12f,.53f,length(fwidth(uv)));
    if(code>0 && code!=5)coverage=mix(coverage,code>=6?.36f:.57f,fade);
    float lens=1.f-.16f*saturate(dot(uv,uv));
    float led=mix(.74f,1.f,smoothstep(.07f,.18f,length(fract(uv*10.f)-.5f)));
    float drive=mix(1.16f,2.43f,fade);
    float3 light=(in.depth>.5f?albedo*drive*lens*mix(led,1.f,fade):albedo*.014f)*coverage;
    float rim=(1.f-smoothstep(.07f,.17f,abs(length(uv)-.8f)))*(.5f+.5f*uv.y);
    float sheen=smoothstep(.62f,.98f,uv.y-abs(uv.x)*.25f);
    return {half4(safeColor(float3(.005f,.008f,.012f)+light+(.013f*rim+.039f*sheen)*(1.f-fade)),1.h),surfaceMotion(relative,in.travel,f)};
  }else if(street && in.type>=256u && in.type<=258u){
    // Launch vehicle. Smooth the circular sections while retaining the
    // profile slope on the fairing and flat normals on the heat-shield fins.
    float3 face=cross(dfdx(relative),dfdy(relative));
    face*=rsqrt(max(dot(face,face),1e-14f));
    if(dot(face,eye)<0)face=-face;
    float3 radial=float3(in.normal);
    radial*=rsqrt(max(dot(radial,radial),1e-10f));
    N=face;
    if(dot(face,radial)>.78f && (in.type!=257u || length(in.tex)<3.19f))
      N=normalize(radial*sqrt(saturate(1.f-face.y*face.y))+float3(0,face.y,0));
    float3 R=reflect(-eye,N);
    float3 sky=sqrt(max(float3(.002f),environment(atlas,R)));
    float y=in.depth,dy=max(fwidth(y),.001f);
    float edge=1.f-saturate(dot(eye,N));
    if(in.type==256u){
      float weld=abs(fract(y*.771f+.014f)-.5f);
      float seam=1.f-smoothstep(.003f,.015f+dy*.39f,weld);
      float band=sin(2.53f+floor(y*.771f-.486f)*19.1f);
      float polish=.94f-.32f*seam*(1.f-smoothstep(.07f,.45f,dy))+.055f*band;
      sky+=float3(.105f,.112f,.124f)*exp(-abs(R.y+.021f)*8.f);
      float stripe=sin(atan2(R.x,R.z)*3.f+.45f);
      float gloss=pow(saturate(.5f+.5f*stripe),5.f);
      float horizon=smoothstep(-.03f,.105f,R.y+.021f*band);
      sky*=mix(float3(.49,.46,.4),float3(.9,.95,1.),horizon);
      float3 env=mix(sky,float3(.96,.954,.923),gloss*.69f);
      albedo=mix(float3(.56,.58,.61),env,.84f)*polish;
      reflectedLight=env*env*(.21f+.25f*gloss)*polish;
      rough=.23f+.046f*band;spec=.36f;
    }else if(in.type==257u){
      float2 uv=float2(atan2(in.tex.x,in.tex.y)*3.17f,y)/.232f;
      uv.x+=.5f*fmod(floor(uv.y),2.f);
      float2 cell=abs(fract(uv)-.5f);
      float groove=smoothstep(.37f,.49f,max(cell.x,cell.y))*(1.f-smoothstep(.22f,.96f,dy));
      float variation=.932f+.107f*fract(sin(dot(floor(uv),float2(7.321f,2.15f)))*451.2f);
      albedo=float3(.266f,.284f,.312f)*(variation-.33f*groove)+sky*.18f*edge;
      rough=.75f;spec=.022f;
    }else if(in.type==258u){
      float soot=1.f-smoothstep(0.f,18.f,y);
      albedo=mix(albedo,sky,.07f+.21f*edge)*(.99f-.32f*soot);
      rough=.4f;spec=.094f;
    }
    ao=.93f;
  }else if((street || harbor) && in.type==255){
    float3 faceN=cross(dfdx(relative),dfdy(relative));N=faceN/max(length(faceN),1e-7f);
    if(dot(N,eye)<0)N = -N;
    float3 reflection=environment(atlas,reflect(-eye,N));
    bool windshield=distance(albedo,float3(.188,.282,.345))<.025f;
    float edge=1-saturate(dot(eye,N));
    albedo=mix(albedo,sqrt(max(float3(0.f),reflection))*float3(.61,.74,.83),windshield?.59f:.09f+edge*.26f);
    ao=.8f+.2f*N.y;
    if(float(in.tint.r)>.94f && float(in.tint.g)>.91f)emission=float3(1,.9,.6);
    rough=windshield?.11f:.31f;spec=windshield?.18f:.07f;
  }else if(worldCore && in.type>=8) {
    uint id=in.type-8;
    N=normalize(N);
    float3 along=normalize(cross(N,abs(N.y)>.95f ? float3(0,0,1):float3(0,1,0)));
    if(dot(N,eye)<0)N = -N;
    float2 uv=in.tex;
    int layer=id==7?44:id==9?38:id==10?21:id<=2?32+int(id)*3:41;
    Sample facade=material(atlas,layer,uv/(id==7?2.1:3.6));
    N=surfaceNormal(N,facade.normal,.41);
    ao=.42+.58*facade.ao;
    albedo=facade.rgb*(id==10?.82:1.08);
    rough=facade.rough;
    if(id==7) albedo*=float3(1.04,.88,.84);
    if(id==8 || id<=6){
      float2 fen=uv/float2(id>=4?1.72f:2.9f,3.28f);
      float2 span=max(fwidth(fen),.001f);
      float opacity=1.f;
      if(id<=6){
        float2 frame=id>=4?float2(.048,.067):id==3?float2(.055,.265):float2(.18,.196);
        float wall=facadeGrid(facadeBar(fen,span,frame));
        float trim=facadeGrid(facadeBar(fen,span,frame-.021f));
        opacity=1.f-wall;
        albedo*=(id>=4?.65f:1.f)*(wall-.69f*max(0.f,wall-trim));
      }else{albedo=0;}
      if(opacity>0.f) {
        float2 window=fract(fen);
        float detail=facadeDetail(span);
        float seed=seed2(floor(fen)+float2(id,id*.17));
        float3 sky=environment(atlas,reflect(-eye,N));
        float gf=1.f-saturate(dot(N,eye));
        float fres=gf*gf*gf;
        float3 glass=mix(float3(.13,.205,.235),float3(.32,.43,.45),mix(.5f,seed,detail));
        float slats=stripeCoverage((window.y+eye.y*.18f)*10.f,span.y*10.f,.5f);
        float3 room=glass*(.61+.23*slats);
        float2 ray=window+(float2(dot(eye,along),eye.y)/max(.28f,dot(eye,N)))*.24f;
        float2 reveal=smoothstep(-.5f*span,.5f*span,min(ray-float2(.13f,.14f),float2(.86f,.85f)-ray));
        room*=mix(.816f,.62f+.38f*reveal.x*reveal.y,detail);
        float3 pane=mix(room,sqrt(max(float3(0.f),sky))*float3(.64,.81,.9),.23+.62*fres);
        // Preserve the mean of the random lit windows at a distance.
        pane+=float3(.42,.28,.12)*mix(.085f,step(.915f,seed),detail);
        float lit=step(.57f,seed)*(.12f+.8f*seed*seed);
        emission=float3(1,.663,.328)*mix(.269f,lit,detail)*opacity;
        albedo+=pane*opacity;
        rough=mix(rough,.145f,opacity);spec=mix(spec,.12f,opacity);ao=mix(ao,1.f,opacity);
      }
    }
  }else if(tree && in.type==7) {
    float3 faceN=cross(dfdx(relative),dfdy(relative));N=faceN/max(length(faceN),1e-7f);
    if(dot(N,eye)<0)N = -N;
    Sample rock=material(atlas,9,pos*.44);
    albedo=rock.rgb*float3(.87f,.89f,.9f);N=surfaceNormal(N,rock.normal,.8);
    ao=rock.ao;rough=rock.rough;
  }else if(hasSurface2 && in.type==2) {
    float3 faceN=cross(dfdx(relative),dfdy(relative));N=faceN/max(length(faceN),1e-7f);
    if(dot(N,eye)<0)N = -N;
    uint finish=uint(clamp(float(in.normal.x)+.5f,0.f,4.f));
    if(finish==1u){
      // Pigmented asphalt. Treat paint strictly as the requested colour,
      // including neutrals, pure white and high visibility yellow.
      Sample grit=material(atlas,15,pos/1.96f);
      float grain=grit.rgb.r-.43f;
      albedo*=.982f+.17f*grain+.067f*(fb(pos*.19f)-.5f);
      ao=.85f+.15f*grit.ao;N=surfaceNormal(N,grit.normal,.29f);
      rough=clamp(.46f+.28f*grit.rough,.36f,.8f);spec=.029f;
    }else if(finish==2u){
      Sample paver=material(atlas,18,pos/2.52f);
      albedo*=float3(.446f)+.838f*paver.rgb;
      ao=.62f+.38f*paver.ao;rough=.48f+.34f*paver.rough;
      N=surfaceNormal(N,paver.normal,.48f);
    }else if(finish==3u){
      Sample turf=material(atlas,6,pos/2.98f);
      albedo*=.58f+1.01f*turf.rgb;ao=.4f+.6f*turf.ao;
      N=surfaceNormal(N,turf.normal,.55f);
    }else if(abs(albedo.x-.39)<.01 && albedo.y>.49){
      Sample turf=material(atlas,6,pos/2.8);
      albedo=turf.rgb*float3(.70,1.12,.59);ao=turf.ao;N=surfaceNormal(N,turf.normal,.7);
    }else if(abs(albedo.x-.425)<.008 && albedo.y>.48){
      Sample turf=material(atlas,6,pos/2.8);
      albedo=turf.rgb*float3(.74,1.09,.66);ao=turf.ao;N=surfaceNormal(N,turf.normal,.7);
    }else if((abs(albedo.x-.556)<.012 && albedo.y<.31) || (albedo.x<.18 && albedo.y>.42)){
      Sample grit=material(atlas,15,pos/2.08);
      float stain=fb(pos/4.7)*.22+fb(pos*.91)*.14+fb(pos*3.6)*.06;
      albedo=mix(albedo,grit.rgb,.38f)*(.61+grit.rgb.r*.55+stain);
      N=surfaceNormal(N,grit.normal,.55f);rough=grit.rough;
    }else if((finish==4u || (abs(albedo.x-.28)<.02 && albedo.z>.30)) && N.y>.56){
      Sample large=material(atlas,12,pos/30.5f);
      float nearRoad=1.f-faststep(18.0f,137.0f,dist);
      float2 fine=float2(pos.x+pos.y,pos.y-pos.x)*.694f;
      float2 gritUV=pos*.82f+.043f*large.normal.xy;
      float3 worn=atlas.maps[12].sample(tile,fine/53.6f).rgb;
      float3 aggregate=mix(large.rgb,worn,.457f);
      float rain=saturate(f.flags.w+.87f*f.weather.x);
      float track=0,join=0;
      if(finish==4u){
        float lateral=in.tex.x;
        float pitch=max(1.f,in.tex.y);
        float z=abs(lateral)-float(in.normal.y)*1.1f;
        float phase=z/pitch+.5f*float(in.normal.z);
        float lane=pitch*(fract(phase)-.5f);
        float detail=1.f-smoothstep(.18f,1.f,fwidth(lateral));
        float arc=abs(abs(lane)-min(.84f,pitch*.234f));
        track=(1.f-faststep(.022f,.546f,arc))*detail;
        join=(1.f-smoothstep(.007f,.061f+fwidth(lateral)*.56f,pitch*.5f-abs(lane)))*detail;
      }
      // Dry wheel paths are slightly lighter and smoother. After rain
      // drainage follows the wheel paths and patches retain a broken sheen.
      float broad=fb(pos/38.f);
      float patch=fb(pos*.214f);
      float3 asphalt=mix(float3(.346,.348,.351),aggregate*1.06f,.264f);
      asphalt*=.933f+.104f*broad+.034f*patch-.063f*join+track*(.066f-.114f*rain);
      float3 n=large.normal*.334f;
      ao=.78f+.22f*large.ao;
      rough=.817f-.068f*track-.069f*patch;
      if(simd_any(nearRoad>.001f)){
        Sample grit=material(atlas,15,gritUV);
        asphalt*=1.f+(grit.rgb.r-.44f)*.157f*nearRoad;
        rough=mix(rough,grit.rough*.63f+.23f,nearRoad*.4f);
        ao*=1.f-nearRoad*.12f*(1.f-grit.ao);
        n+=grit.normal*(.28f*nearRoad);
      }
      N=surfaceNormal(N,n,.71f);
      albedo=asphalt;
      if(rain>.004f){
        float pool=smoothstep(.265f,.74f,.57f*patch+.43f*large.rgb.r+.105f*track)*rain;
        float3 ray=reflect(-eye,N);
        float rim=1.f-saturate(dot(N,eye));
        float gloss=pool*(.021f+.218f*rim*rim*rim);
        reflectedLight=environment(atlas,ray)*gloss;
        albedo*=1.f-.121f*pool;
        rough=mix(rough,.234f,pool);
        spec+=.033f*pool;
      }
    }else if(N.y>.66f && albedo.r>.70f && albedo.r<.82f){
      Sample slab=material(atlas,18,pos/1.8);
      albedo=slab.rgb*1.31;ao=slab.ao;rough=slab.rough;N=surfaceNormal(N,slab.normal,.75f);
    }else if(albedo.x<.8 && albedo.x>.42){
      float2 uv=abs(N.y)>.6f?pos:float2(abs(N.x)>.7?p.z:p.x,-p.y);
      Sample cement=material(atlas,21,uv/2.3);
      albedo*=.55+cement.rgb*.67;ao=cement.ao;rough=cement.rough;
      N=surfaceNormal(N,cement.normal,.84);
    }else{
      float grit=atlas.maps[15].sample(tile,pos/2.1).r;
      albedo*=.68+grit*.74;rough=.68;
    }
  }else if(leaves){
    float3 leaf=atlas.maps[in.type==6?29:26].sample(foliage,in.tex).rgb;
    float3 tissue=albedo*leaf;
    float value=dot(tissue,float3(.291,.629,.08));
    albedo=mix(tissue,float3(value),.114f);
    if(f.foliage.y>0.f && in.type==5){
      float energy=dot(tissue,float3(.28f,.617f,.103f));
      float3 ochre=mix(float3(1.34f,.88f,.4f),float3(1.76f,.49f,.215f),fb(in.world.xz/15.f));
      albedo=mix(albedo,ochre*energy*1.2f,f.foliage.y);
    }
    if(f.foliage.z>0.f) albedo*=mix(float3(1),float3(1.22f,.948f,.716f),f.foliage.z);
    N=normalize(N);
    if(in.type==5) N=surfaceNormal(N,atlas.maps[28].sample(foliage,in.tex).rgb*2-1,.42f*in.depth);
    ao=.85f;rough=.72;
  }else if constexpr (tree) {
    albedo=atlas.maps[24].sample(tile,in.tex).rgb;
    N=surfaceNormal(normalize(N),atlas.maps[25].sample(tile,in.tex).rgb*2-1,.63);
    ao=.78f;
  }
  float3 surface=float3(in.normal);
  float norm2=dot(surface,surface);
  surface=norm2>.01f ? surface*rsqrt(norm2):N;
  float shade=staticShade(atlas,f,p,surface);
  constexpr sampler comp(coord::normalized,filter::linear,address::clamp_to_edge,compare_func::greater_equal);
  float nearStep=f.shadowStep.w;
  // Local depth only contains actors and floating structures. Ground
  // receivers must not inherit the vehicle's self-shadow offset.
  constexpr bool mobile=pass==Domain::cars || pass==Domain::people || street || harbor;
  float4 nearLight=f.localLight*float4(p+surface*(mobile ? min(.105f,.42f*nearStep):.003f),1);
  float2 nearUV=nearLight.xy*float2(.5,-.5)+.5;
  if(all(nearUV>0)&&all(nearUV<1) && nearLight.z>0 && nearLight.z<1) {
    float2 margin=min(nearUV,1.f-nearUV);
    float range=smoothstep(.002f,.138f,min(margin.x,margin.y));
    float2 slope=mobile ? shadowSlope(surface,f.localLight,.5f*nearStep*float(atlas.traffic.get_width()),3100.f):float2(0.f);
    float bias=mobile ? min(.61f,.012f+nearStep*min(4.f,.56f+abs(slope.x)+abs(slope.y))):.004f;
    // One hardware bilinear footprint covers a subpixel vehicle texel.
    // Fade in the wider tent only where its edge can be resolved.
    float focal=length(float3(f.vp[0].y,f.vp[1].y,f.vp[2].y))*(.5f*f.size.y);
    float detail=smoothstep(1.f,1.45f,nearStep*focal*in.pos.w);
    float compareZ=nearLight.z+bias/3100.f;
    float contact=1.f;
    if(detail<1.f)contact=atlas.traffic.sample_compare(comp,nearUV,compareZ);
    if(detail>0.f)
      contact=mix(contact,filteredShadow(atlas.traffic,nearUV,compareZ,slope*(nearStep/3100.f)),detail);
    if constexpr (hasWater) {
      if((waterOnly || in.type==1u) && f.current.w>.5f){
        // Scatter the near-field shadow over a wavelet. Fade out the local
        // projection near the border to avoid clipping a long ship's wake.
        float2 edge=min(nearUV,1.f-nearUV);
        float reach=smoothstep(.001f,.105f,min(edge.x,edge.y));
        if(reach>.0001f){
          float2 span=float2(1.53f,.74f)/float(atlas.traffic.get_width());
          float oc=2.f*contact;
          for(int k=-1;k<=1;k+=2){
            oc+=atlas.traffic.sample_compare(comp,nearUV+float(k)*span,nearLight.z+.00005f);
            oc+=atlas.traffic.sample_compare(comp,nearUV+float(k)*span.yx*float2(-1.f,1.f),nearLight.z+.00005f);
          }
          contact=mix(1.f,oc*(1.f/6.f),reach*.79f);
        }else contact=1.f;
      }
    }
    contact=mix(1.f,contact,range);
    shade=min(shade,.095f+.905f*contact);
    ao*=.76f+.24f*contact;
  }
  float thermalLight=0;
  if constexpr (allowDynamic && canBurnAndWeather) {
    if(f.foliage.w>0.f && (!hasWater || in.type!=1) && in.type<252) {
      float3 exposure=fireDose(p.xz,fires,p.y);
      thermalLight=exposure.z;
      if(exposure.x>.001f) {
        bool terrainHit=terrainOnly || (terrainInput && (in.type==0 || (worldCore && in.type==216)));
        bool plant=leaves || (tree && in.type==3);
        float grain=.34f*fb(pos*.29f)+.37f*fb(pos*2.2f)+.29f*fb(pos*7.24f);
        float strength=saturate(exposure.x*(plant?1.79f:terrainHit?1.42f:(hasSurface2 && in.type==2)?.49f:.64f));
        if(!terrainHit && !plant)strength*=.78f+.22f*fb(p.xz+p.y*.5f);
        float ash=smoothstep(.344f,.85f,grain);
        float3 charcoal=albedo*float3(.14f,.09f,.087f)+float3(.077f,.054f,.046f)*(.45f+grain);
        albedo=mix(albedo,mix(charcoal,float3(.27f,.258f,.245f),ash),strength);
        rough=mix(rough,.916f,strength);
      }
    }
    if((f.weather.x>0.f || f.sun.w>.003f || f.windSnow.z>.003f) && (!hasWater || in.type!=1) && in.type<252){
      float exposure=faststep(.24f,.91f,N.y);
      if(f.weather.x>0.f){
        float wetness=f.weather.x*exposure;
        albedo*=1.f-.194f*wetness;
        rough=mix(rough,.196f,wetness*.8f);
      }
      bool ground=terrainOnly || (terrainInput && (in.type==0u || (worldCore && in.type==216u))) || (tree && in.type==7u);
      bool road=hasSurface2 && in.type==2u;
      float pack=ground||road?f.sun.w:f.windSnow.z;
      if(pack>.003f && exposure>.02f){
        float a=fb(pos*.262f+p.y*.19f);
        float b=fb(pos*1.64f);
        float crystals=fb(pos*14.7f);
        float detail=a*.486f+b*.374f+crystals*.14f;
        float depth=pack*1.33f+detail*.76f-.325f;
        if(leaves)depth-=.38f+.186f*(in.type==5u)+.102f*(1.f-b);
        if(road){
          // The plough exposes through lanes. Turf, kerbs, verges and
          // raised islands hold drift, while salt leaves dark slush.
          bool grit=(abs(in.tint.x-.28h)<.022h && in.tint.z>.29h) ||
                    (abs(in.tint.x-.556h)<.018h && in.tint.y<.31h) ||
                    (in.tint.x<.18h && in.tint.y>.42h);
          bool paint=in.tint.r>.82h;
          depth*=grit?.276f:(paint?.212f:.89f);
        }
        float slope=exposure*(.79f+.21f*exposure);
        float layer=smoothstep(.18f,1.06f,depth*slope+.31f*(detail-.48f));
        float3 surface=mix(float3(.77f,.843f,.923f),float3(.966f,.975f,.978f),detail);
        albedo=mix(albedo,surface,layer);
        rough=mix(rough,.716f+.16f*b,layer);
        spec=mix(spec,.027f,layer);
        N=normalize(mix(N,float3((b-.5f)*.115f,1.f,(crystals-.5f)*.109f),layer*.34f));
      }
    }
  }
  float cloud=f.weather.z>.26f ? faststep(.26f,.94f,f.weather.z):0.f;
  if(cloud>0.f) shade*=1.f-.64f*cloud;
  // Broaden only unresolved specular lobes. Flat glass and painted lane
  // colours retain their original response.
  if constexpr (!tree && !waterOnly) {
    float3 nx=dfdx(N),ny=dfdy(N);
    float variance=min(.019f,.19f*(dot(nx,nx)+dot(ny,ny)));
    rough=sqrt(sqrt(rough*rough*rough*rough+variance));
  }
  float3 color=shadeBRDF(albedo,N,sun,eye,clamp(rough,.12f,.96f),ao,shade,spec);
  if(cloud>0.f) color*=1.f+cloud*float3(.19f,.21f,.257f);
  color+=reflectedLight;
  if(leaves){
    float back=saturate(dot(-sun,eye));
    float trans=.127f+.175f*back*back;
    color+=albedo*albedo*float3(1.021,1.149,.676)*(.435f+trans*shade)*trans;
  }
  float hazeScale=f.atmosphere.y*(.000196f+.00037f*f.flags.w+.00063f*f.weather.x+.0027f*f.weather.y)/(1.f+max(0.f,f.eyeTime.y)*.00063f);
  // Integrate exponentially decreasing ground mist over the entire ray.
  // Use the thin-slab limit when both endpoints are at the same altitude.
  float lowEnd=max(0.f,min(p.y,f.eyeTime.y));
  float span=(max(lowEnd,max(p.y,f.eyeTime.y))-lowEnd)/104.f;
  float column=exp(-lowEnd/104.f)*(span<.001f ? 1.f-.5f*span:(1.f-exp(-span))/span);
  float fogDepth=dist*f.atmosphere.y*column*(.00031f*f.flags.w+.00048f*f.weather.x);
  float haze=1.f-exp(-powr(max(0.f,dist*hazeScale),1.52f)-fogDepth);
  haze=mix(haze,1.f,faststep(10400.f,19400.f,dist)*.45f);
  if constexpr (hasSurface2) {
    if(in.type==2 && in.normal.x==0.h && in.tint.r>.92h && in.tint.g>.84h && in.tint.b<.79h)emission=float3(1,.82,.42);
  }
  if constexpr (allowDynamic && !waterOnly) {
    if(light<.99 && (!worldCore || in.type!=134) && (!hasWater || in.type!=1)) {
      float4 cluster=lamps[0];
      int2 limits=int2(int(cluster.w),int(lamps[1].x));
      int2 base=int2(floor((p.xz-cluster.xy)/cluster.z));
      float irradiance=0,canopyLight=0;
      for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        int2 cell=base+int2(x,y);
        if(any(cell<0)||any(cell>=limits))continue;
        float4 range=lamps[2+cell.y*limits.x+cell.x];
        for(int slot=0;slot<min(int(range.y),24);slot++) {
          float4 lamp=lamps[int(range.x)+slot];
          float3 delta=lamp.xyz-p;
          float d2=dot(delta,delta)+1;
          if(d2>=320.f)continue;
          float invD=rsqrt(d2);
          float cone=saturate(delta.y*invD);
          float irradiant=saturate(dot(delta,N)*invD);
          if(lamp.w>1.5f) {
            // Diffuse linear fittings. Suppress spill through a raised deck.
            float height=faststep(-.42f,.1f,delta.y)*(1.f-faststep(3.24f,3.82f,delta.y));
            canopyLight+=height*(1.f-faststep(16.f,39.f,d2))*(.14f+.86f*irradiant)*(.31f+.69f*cone)*12.4f/(5.3f+d2);
          }else{
            irradiance+=(1.f-faststep(122.f,320.f,d2))*irradiant*cone*94.f/(11.f+d2);
          }
        }
      }
      emission+=(irradiance*float3(.98,.69,.38)+canopyLight*float3(.96,.926,.871))*albedo*albedo;
    }
  }
  color=color*night+emission*(pass==Domain::cars ? 1-.67f*light:1-light);
  if constexpr (canReceivePavement) {
    if(dist<489.f && (in.type==2 || in.type==7 || (street && in.type==255) || in.type==231 || in.type==232 || (in.type>=180 && in.type<=228))) {
      float4 pavement=pavementLight(lights,p,eye,N,f.flags.w,f.eyeTime.w,dist);
      color=(color+pavement.rgb*(albedo*albedo+.033f)*(1.f-light))*pavement.a;
    }
  }
  if constexpr (allowDynamic && canBurnAndWeather) {
    if(thermalLight>.0002f){
        float flicker=.773f+.51f*fb(p.xz*.23f+f.eyeTime.w*6.3f);
        color+=thermalLight*flicker*float3(1.06f,.24f,.046f)*(.154f+albedo);
    }
  }
  color=mix(color,fog,haze);
  // Single scattering along the eye-to-surface segment. Air and aerosols
  // have different scale heights and phase functions.
  if(f.atmosphere.z+f.atmosphere.w>0.f) {
    float altitude=max(0.f,(p.y+f.eyeTime.y)*.5f);
    float mu=clamp(dot(-eye,sun),-1.f,1.f);
    float3 rayleigh=f.atmosphere.z*float3(5.8e-6f,13.5e-6f,33.1e-6f)*exp(-altitude/8000.f);
    float mie=f.atmosphere.w*.000112f*exp(-altitude/1200.f);
    float3 extinction=rayleigh+mie;
    float3 amount=1.f-exp(-extinction*dist);
    float g=.76f;
    float rayPhase=.75f*(1.f+mu*mu);
    float miePhase=(1.f-g*g)/powr(max(.03f,1.f+g*g-2.f*g*mu),1.5f);
    float3 scatter=(rayleigh*rayPhase+mie*miePhase)/max(extinction,float3(1.e-9f));
    color=mix(color,scatter*night*.44f,amount);
  }
  if constexpr (allowDynamic && canServiceInk) {
    if(f.district.w>.5f && all(abs(p.xz)<=16384.f))color=serviceInk(color,p,in.pos.xy,in.type,f,atlas.survey);
  }
  // Match the sky even with atmospheric effects disabled. A rounded,
  // irregular mist band hides the square corners when surveying from above.
  float2 outside=max(abs(p.xz)-16384.f,0.f);
  float radius=clamp(abs(f.eyeTime.y)*3.1f+2500.f,6500.f,46000.f);
  float veil=smoothstep(radius*.84f,radius,dist);
  if(any(outside>0.f)){
    float run=length(outside);
    float margin=mix(1640.f,3360.f,smoothstep(400.f,8000.f,f.eyeTime.y));
    float mist=run/margin;
    if(mist<1.f)mist*=1.f+.32f*(fb(p.xz*.0018f)-.5f)*(1.f-mist);
    veil=max(veil,smoothstep(.015f,1.f,mist));
  }
  if(veil>0.f)color=mix(color,environment(atlas,-eye)*night,veil);
  half2 mv=surfaceMotion(relative,in.travel,f);
  // Only the studio reflection pass reads this auxiliary channel from
  // unscaled HDR. The drawable is always opaque.
  half mask=1.h;
  if(f.groundScale.z>0.f){
    float fres=1.f-saturate(dot(N,eye));
    float shine=waterOnly ? .13f+.58f*fres*fres:
        saturate((.34f-rough)*5.f)*saturate(spec*5.f)*(.32f+.62f*fres);
    mask=half(1.f-shine);
  }
  return {half4(safeColor(color),mask),mv};
}

#define MATERIAL_ARGS \
    Surface in [[stage_in]],constant Frame& f [[buffer(0)]],constant LightAtlas& atlas [[buffer(1)]], \
    device const float4* lamps [[buffer(2)]],device const TrafficClusters& lights [[buffer(3)]], \
    device const float4* cuts [[buffer(4)]],device const float4* wakes [[buffer(5)]],device const uint* fires [[buffer(6)]],device const uint* paint [[buffer(7)]]
#define MATERIAL_STAGE(PASS, NAME) \
    fragment Lit NAME(MATERIAL_ARGS) { return shadeSurface<Domain::PASS>(in,f,atlas,lamps,lights,cuts,wakes,fires,paint); }
#define MATERIAL_STAGE_EARLY_Z(PASS, NAME) \
    [[early_fragment_tests]] fragment Lit NAME(MATERIAL_ARGS) { return shadeSurface<Domain::PASS>(in,f,atlas,lamps,lights,cuts,wakes,fires,paint); }
#define MATERIAL_STAGE_DAY(PASS, NAME) \
    fragment Lit NAME(MATERIAL_ARGS) { return shadeSurface<Domain::PASS, false>(in,f,atlas,lamps,lights,cuts,wakes,fires,paint); }
#define MATERIAL_STAGE_DAY_EARLY_Z(PASS, NAME) \
    [[early_fragment_tests]] fragment Lit NAME(MATERIAL_ARGS) { return shadeSurface<Domain::PASS, false>(in,f,atlas,lamps,lights,cuts,wakes,fires,paint); }
MATERIAL_STAGE(city, worldLight)
MATERIAL_STAGE(terrain, terrainLight)
// Estimate the opacity at the four raster samples from a single mip-filtered
// lookup. Each covered subsample keeps its own depth and can reveal another
// branch behind it. Colour alpha remains available for screen reflections.
struct LeafLit {half4 rgba [[color(0)]];half2 velocity [[color(1)]];uint coverage [[sample_mask]];};
inline uint leafSamples(Surface in,constant Frame& f,constant LightAtlas& atlas){
  if(in.type!=5 && in.type!=6)return ~0u;
  float alpha=atlas.maps[in.type==6?30:27].sample(foliage,in.tex).r;
  float edge=alpha-(in.type==6?.145f:.29f);
  if(f.groundScale.w<4.f){
    if(edge<0.f)discard_fragment();
    return ~0u;
  }
  float dx=dfdx(alpha),dy=dfdy(alpha);
  float4 signedDistance=edge+dx*float4(-.125f,.375f,-.375f,.125f)
                           +dy*float4(-.375f,-.125f,.125f,.375f);
  uint mask=uint(signedDistance.x>=0.f) | (uint(signedDistance.y>=0.f)<<1u)
           |(uint(signedDistance.z>=0.f)<<2u) | (uint(signedDistance.w>=0.f)<<3u);
  if(mask==0u || alpha<.015f)discard_fragment();
  return mask;
}
fragment LeafLit treeLight(MATERIAL_ARGS) {
  uint coverage=leafSamples(in,f,atlas);
  Lit lit=shadeSurface<Domain::trees>(in,f,atlas,lamps,lights,cuts,wakes,fires,paint);
  return {lit.rgba,lit.velocity,coverage};
}
MATERIAL_STAGE(street, streetLight)
MATERIAL_STAGE_EARLY_Z(people, personLight)
MATERIAL_STAGE(cars, motorLight)
MATERIAL_STAGE_EARLY_Z(blocks, blockLight)
MATERIAL_STAGE(sites, civicLight)
MATERIAL_STAGE(harbor, marineLight)
MATERIAL_STAGE_EARLY_Z(sky, skyLight)
MATERIAL_STAGE_EARLY_Z(worldOpaque, worldOpaqueLight)
MATERIAL_STAGE(worldCut, worldCutLight)
MATERIAL_STAGE_EARLY_Z(terrainOpaque, terrainOpaqueLight)
MATERIAL_STAGE(terrainCut, terrainCutLight)
MATERIAL_STAGE(water, waterLight)
MATERIAL_STAGE_DAY_EARLY_Z(worldOpaque, worldOpaqueDayLight)
MATERIAL_STAGE_DAY_EARLY_Z(terrainOpaque, terrainOpaqueDayLight)
MATERIAL_STAGE_DAY(water, waterDayLight)
fragment LeafLit treeDayLight(MATERIAL_ARGS) {
  uint coverage=leafSamples(in,f,atlas);
  Lit lit=shadeSurface<Domain::trees,false>(in,f,atlas,lamps,lights,cuts,wakes,fires,paint);
  return {lit.rgba,lit.velocity,coverage};
}
MATERIAL_STAGE_DAY_EARLY_Z(blocks, blockDayLight)
MATERIAL_STAGE_DAY(sites, civicDayLight)
#undef MATERIAL_STAGE_DAY_EARLY_Z
#undef MATERIAL_STAGE_DAY
#undef MATERIAL_STAGE_EARLY_Z
#undef MATERIAL_STAGE
#undef MATERIAL_ARGS

fragment half4 construction(Surface in [[stage_in]],constant LightAtlas& atlas [[buffer(1)]]) {
  if(in.type==5||in.type==6)cutout(in,atlas);
  float3 albedo=float3(in.tint);
  if(in.type==3 || in.type==5 || in.type==6) albedo=float3(.25,.53,.39);
  float lum=dot(albedo,float3(.24,.6,.16));
  float3 dark=mix(float3(.055,.092,.118),float3(.64,.82,.80),smoothstep(.33,.94,lum));
  dark=mix(dark,albedo*.78f,.38f);
  return half4(half3(dark),.72h);
}
vertex float4 screen(uint id [[vertex_id]]){return float4(float2((id<<1)&2,id&2)*2-1,0,1);}
struct PresentationData {float4 view,sampling;};
// Detect isolated samples and staircase corners. A straight edge has just
// one neighbour across it, so preserve that edge and all flat detail.
inline float3 subpixelEdges(float3 c,texture2d<half> color,uint2 pos,float amount){
  uint2 limit=uint2(color.get_width(),color.get_height())-1u;
  if(amount<=0.f || any(pos==0u) || any(pos>=limit))return c;
  float3 left=float3(color.read(pos-uint2(1,0)).rgb);
  float3 right=float3(color.read(pos+uint2(1,0)).rgb);
  float3 up=float3(color.read(pos-uint2(0,1)).rgb);
  float3 down=float3(color.read(pos+uint2(0,1)).rgb);
  float3 mean=.25f*(left+right+up+down);
  if(!all(isfinite(mean)))return c;
  constexpr float3 y=float3(.25f,.625f,.125f);
  float4 l=float4(dot(left,y),dot(right,y),dot(up,y),dot(down,y));
  float center=dot(c,y);
  float lo=min(center,min(min(l.x,l.y),min(l.z,l.w)));
  float hi=max(center,max(max(l.x,l.y),max(l.z,l.w)));
  float range=hi-lo;
  float peak=abs(dot(mean,y)-center);
  float weight=faststep(.26f,.83f,peak/max(.0001f,range))*faststep(.018f,.16f,range/max(.16f,hi));
  // Limit HDR bleed from lamps into dark neighbouring samples.
  return mix(c,clamp(mean,float3(0.f),c*2.f+.18f),amount*weight);
}
inline float3 frameColor(float4 p,texture2d<half> color,texture2d<half> original,texture2d<half> currentHDR,constant PresentationData& output) {
  float4 view=output.view;
  float2 invView=1.f/view.xy;
  float2 uv=p.xy*invView;
  // Presented attachments all have drawable dimensions. Address texels
  // directly so that fine lane markings stay on the same physical pixel.
  uint2 pixelID=uint2(p.xy);
  float3 raw=float3(color.read(pixelID).rgb);
  // Discard invalid history as a whole pixel. Replacing only one failed
  // channel (especially green) creates a strongly coloured flash.
  constexpr sampler linearFilter(filter::linear,address::clamp_to_edge);
  if(!all(isfinite(raw)))raw=finiteRGB(float3(currentHDR.sample(linearFilter,uv+output.sampling.xy,level(0)).rgb));
  else raw=subpixelEdges(raw,color,pixelID,output.sampling.z);
  float3 c=max(raw,float3(0.f));
  if(view.w<1.f) {
    float3 orig=float3(original.read(pixelID).rgb);
    if(all(isfinite(orig)))c=mix(max(orig,float3(0.f)),c,view.w);
  }
  return c;
}
inline float3 filmColor(float3 c,float2 uv){
  // Preserve narrow-band luminous signs and LEDs through the film curve.
  float peak=max(c.x,max(c.y,c.z)),base=min(c.x,min(c.y,c.z));
  float vivid=faststep(.37f,.88f,peak-5.f*base);
  c=mix(c,float3(dot(c,float3(.27f,.62f,.11f))),mix(.115f,.016f,vivid));
  c=c*(2.51f*c+.03f)/(c*(2.43f*c+.59f)+.14f);
  c=fast::powr(max(c,1e-10f),float3(.455f));
  float2 v=uv-.5f;
  c*=1.0f-.21f*dot(v,v);
  return c;
}
inline half4 composeSurvey(float3 c,float2 uv,texture2d<half> ghost,float4 view) {
  float2 invView=1.f/view.xy;
  constexpr sampler linearFilter(filter::linear,address::clamp_to_edge);
  if(view.z<=0.f)return safeRGBA(c,1.f);
  float4 survey=float4(ghost.sample(linearFilter,uv));
  float a=survey.a;
  float2 pixel=2.0f*invView;
  float cover=float(ghost.sample(linearFilter,uv+float2(pixel.x,0)).a);
  cover=max(cover,float(ghost.sample(linearFilter,uv-float2(pixel.x,0)).a));
  cover=max(cover,float(ghost.sample(linearFilter,uv+float2(0,pixel.y)).a));
  cover=max(cover,float(ghost.sample(linearFilter,uv-float2(0,pixel.y)).a));
  float3 tone=(view.z>1.5 && view.z<3.5)||view.z>4.5 ? float3(.99,.37,.21):float3(.48,.95,.87);
  float3 proposed=c*float3(.72f,.82f,.83f)+float3(.01f,.048f,.056f);
  if(view.z>1.5)proposed=mix(c,tone,.22f);
  if(view.z>3.5f)proposed=mix(c,mix(survey.rgb,tone,view.z>4.5f?.40f:.19f),.78f);
  c=mix(c,proposed,a*view.w);
  c=mix(c,tone,saturate(cover-a)*.75*view.w);
  return safeRGBA(c,1.f);
}
fragment half4 finish(float4 p [[position]],texture2d<half> color [[texture(0)]],texture2d<half> ghost [[texture(1)]],texture2d<half> original [[texture(2)]],
                      texture2d<half> currentHDR [[texture(3)]],constant PresentationData& output [[buffer(0)]]) {
  float4 view=output.view;
  float2 uv=p.xy/view.xy;
  return composeSurvey(filmColor(frameColor(p,color,original,currentHDR,output),uv),uv,ghost,view);
}
// Resolve each 8x8 block from a 12x12 tile, including the two-cell border
// needed by the [1 4 6 4 1] filter. Only the tiny result leaves threadgroup memory.
kernel void hudGlass(texture2d<half> map [[texture(0)]],constant uint2& size [[buffer(0)]],
                     device uchar4* pixels [[buffer(1)]],uint2 block [[threadgroup_position_in_grid]],
                     uint2 t [[thread_position_in_threadgroup]],uint lane [[thread_index_in_threadgroup]]) {
  constexpr sampler s(filter::linear,address::clamp_to_edge);
  threadgroup half3 patch[12][12];
  float2 step=1.f/float2(size);
  float2 a=float2(.34f,.14f)*step,b=float2(-.14f,.34f)*step;
  for(uint i=lane;i<144;i+=64){
    uint2 q=uint2(i%12,i/12);
    float2 uv=(float2(block*8+q)-1.5f)*step;
    patch[q.y][q.x]=.25h*(map.sample(s,uv-a).rgb+map.sample(s,uv+a).rgb+
                         map.sample(s,uv-b).rgb+map.sample(s,uv+b).rgb);
  }
  threadgroup_barrier(mem_flags::mem_threadgroup);
  uint2 p=block*8+t;
  if(any(p>=size))return;
  constexpr half weights[5]={1,4,6,4,1};
  half3 c=0;
  for(uint j=0;j<5;++j){
    threadgroup half3* r=&patch[t.y+j][t.x];
    c+=weights[j]*(r[0]+r[4]+4.h*(r[1]+r[3])+6.h*r[2]);
  }
  c*=1.h/256.h;
  half luma=dot(c,half3(.2126h,.7152h,.0722h));
  // Roll off bright ground gradually so text stays legible without flattening highlights.
  half bright=max(luma-.4h,0.h);
  half tone=luma-bright+bright/(1.h+4.h*bright);
  half3 glass=.105h+mix(half3(luma),c,.5h)*(.62h*tone/max(luma,.001h));
  pixels[p.y*size.x+p.x]=uchar4(uchar3(round(saturate(glass)*255.h)),255);
}
// Invert the game's infinite reversed-Z projection. Samples are taken on
// the internal grid, independent of MetalFX magnification.
inline float3 unprojectDepth(depth2d<float> depth,float2 uv,float2 lens){
  constexpr sampler nearest(filter::nearest,address::clamp_to_edge);
  float z=.18f/max(1.e-6f,depth.sample(nearest,uv,level(0)));
  return float3((uv-.5f)*lens,1.f)*z;
}
inline float3 shortSlope(float3 a,float3 b){return dot(a,a)<dot(b,b)?a:b;}
inline float3 screenLighting(float3 color,float2 uv,texture2d<half> hdr,depth2d<float> depth,
                             float4 controls) {
  float2 texel=1.f/float2(depth.get_width(),depth.get_height());
  float2 lens=float2(controls.x*texel.y/texel.x,-controls.x);
  float2 q=(floor(uv/texel)+.5f)*texel;
  float3 p=unprojectDepth(depth,q,lens);
  if(p.z>4250.f)return color;
  float2 dx=float2(texel.x,0),dy=float2(0,texel.y);
  float3 x=shortSlope(unprojectDepth(depth,q+dx,lens)-p,p-unprojectDepth(depth,q-dx,lens));
  float3 y=shortSlope(unprojectDepth(depth,q+dy,lens)-p,p-unprojectDepth(depth,q-dy,lens));
  float3 normal=cross(x,y);
  if(dot(normal,normal)<1.e-15f)return color;
  normal=normalize(normal);
  float3 observer=-normalize(p);
  if(dot(observer,normal)<0.f)normal=-normal;
  if(controls.y>0.f){
    // Three azimuth slices. Integrate the cosine of the projected normal
    // between the two depth horizons in each slice (GTAO).
    float visibility=0.f;
    float footprint=p.z*texel.y*controls.x;
    float radius=clamp(8.f/footprint,3.f,44.f);
    constexpr float2 slices[3]={{1,0},{.5f,.8660254f},{-.5f,.8660254f}};
    for(uint i=0;i<3;i++){
      float3 tangent=float3(slices[i].x,-slices[i].y,0.f);
      tangent=normalize(tangent-observer*dot(tangent,observer));
      float nv=saturate(dot(normal,observer)),nt=dot(normal,tangent);
      float projection=max(.0001f,length(float2(nv,nt)));
      float angle=atan2(nt,max(nv,.0001f));
      float value=0.f;
      for(int s=-1;s<=1;s+=2){
        float horizon=-1.f;
        for(uint k=1;k<=4;k++){
          float2 step=slices[i]*texel*float(s)*max(1.f,radius*(float(k*k)/16.f));
          float3 delta=unprojectDepth(depth,q+step,lens)-p;
          float len2=max(1.e-10f,dot(delta,delta));
          float h=dot(observer,delta)*rsqrt(len2);
          float nearby=saturate(1.f-len2/(64.f+footprint*footprint*12.f));
          horizon=max(horizon,mix(-1.f,h-.035f,nearby));
        }
        float h=angle+float(s)*min(1.5707963f,acos(clamp(horizon,-1.f,1.f))-float(s)*angle);
        value+=.25f*(cos(angle)+2.f*h*sin(angle)-cos(2.f*h-angle));
      }
      visibility+=projection*saturate(value);
    }
    color*=mix(1.f,.17f+.83f*saturate(visibility/3.f),controls.y);
  }
  if(controls.z>0.f){
    constexpr sampler nearest(filter::nearest,address::clamp_to_edge);
    float weight=1.f-float(hdr.sample(nearest,q,level(0)).a);
    if(weight>.01f){
      float3 ray=reflect(-observer,normal);
      float stride=clamp(p.z*texel.y*controls.x*2.f,.15f,3.f);
      float travel=0.f;
      for(uint k=0;k<24;k++){
        travel+=stride;stride*=1.14f;
        float3 pos=p+normal*.09f+ray*travel;
        if(pos.z<=.18f)break;
        float2 hit=pos.xy/(pos.z*lens)+.5f;
        float2 edge=min(hit,1.f-hit);
        if(any(edge<0.f))break;
        float sceneZ=unprojectDepth(depth,hit,lens).z;
        float gap=pos.z-sceneZ;
        if(gap>0.f && gap<stride*1.4f && abs(sceneZ-p.z)>.12f){
          constexpr sampler linear(filter::linear,address::clamp_to_edge);
          float3 reflected=finiteRGB(float3(hdr.sample(linear,hit,level(0)).rgb));
          float confidence=smoothstep(0.f,.085f,min(edge.x,edge.y))*saturate(1.f-travel/230.f);
          color=mix(color,reflected,saturate(weight*confidence*controls.z));break;
        }
      }
    }
  }
  return color;
}
struct LensControls {float4 optics,minimum,scale,projection;};
inline float3 lensSample(float3 center,float2 uv,float2 pixel,texture2d<half> hdr,depth2d<float> depth,
                         constant LensControls &lens) {
  constexpr sampler smoothFilter(filter::linear,address::clamp_to_edge);
  constexpr sampler nearest(filter::nearest,address::clamp_to_edge);
  float blur=0.f;
  if(lens.optics.z>0.f){
    // Projection is infinite reversed Z. Estimate a circle of confusion in
    // display space, keeping pixels close to the focus plane sharp.
    float z=depth.sample(nearest,uv,level(0));
    blur=lens.optics.z*saturate(abs(1.f-lens.minimum.w*z/.18f)-.065f);
  }
  blur=max(blur,lens.optics.w*smoothstep(.075f,.43f,abs(uv.y-.5f)));
  float3 sum=center,glow=0.f;
  if(blur>.01f || lens.optics.y>0.f){
    constexpr float2 taps[12]={{1,0},{0,-1},{-1,0},{0,1},{.45,.45},{-.45,.45},{.45,-.45},{-.45,-.45},
        {.316,1.27},{-1.27,.316},{-.316,-1.27},{1.27,-.316}};
    for(uint i=0;i<12;i++){
      float2 delta=taps[i]*pixel;
      if(blur>.01f){
        float3 sample=finiteRGB(float3(hdr.sample(smoothFilter,uv+delta*(blur*9.f),level(0)).rgb));
        sum+=max(float3(0),sample);
      }
      if(lens.optics.y>0.f){
        float3 lit=finiteRGB(float3(hdr.sample(smoothFilter,uv+delta*(i<4?3.f:11.f),level(0)).rgb));
        glow+=max(float3(0),lit-.82f);
      }
    }
    if(blur>.01f)center=mix(center,sum*(1.f/13.f),smoothstep(.01f,.25f,blur));
  }
  return (center+glow*(lens.optics.y/12.f))*lens.optics.x;
}
fragment half4 lensFinish(float4 p [[position]],texture2d<half> color [[texture(0)]],texture2d<half> ghost [[texture(1)]],texture2d<half> original [[texture(2)]],
                      texture2d<half> currentHDR [[texture(3)]],constant PresentationData& output [[buffer(0)]],
                      depth2d<float> depth [[texture(4)]],texture3d<half> cube [[texture(5)]],
                      constant LensControls &lens [[buffer(1)]]) {
  float4 view=output.view;
  float2 uv=p.xy/view.xy;
  float2 sourceUV=uv+output.sampling.xy;
  float3 base=frameColor(p,color,original,currentHDR,output);
  if(lens.projection.y+lens.projection.z>0.f)base=screenLighting(base,sourceUV,currentHDR,depth,lens.projection);
  float3 c=filmColor(lensSample(base,sourceUV,1.f/view.xy,currentHDR,depth,lens),uv);
  if(lens.scale.w>0.f){
    float n=float(cube.get_width());
    float3 table=(saturate((c-lens.minimum.xyz)*lens.scale.xyz)*(n-1.f)+.5f)/n;
    constexpr sampler lookup(filter::linear,address::clamp_to_edge);
    c=mix(c,float3(cube.sample(lookup,table,level(0)).rgb),lens.scale.w);
  }
  return composeSurvey(c,uv,ghost,view);
}
// Atmosphere, soil, water, thermal field and land value. The transport weights
// leave a nonnegative diagonal for every wind direction, including diagonals.
struct EcologyCell {
    float4 pollution;   // fine particles, contaminated soil, aquifer, surface water
    float4 climate;     // sound energy, degrees Celsius, snowpack, wildfire
    float4 amenity;     // land value, appeal, services, fuel
};
struct EcologySource {
    float4 emissions;   // aerosols, sound power, screening, urban heat
    float4 use;         // activity, access, effluent, ignition
    float4 land;        // altitude, open water, tracer concentration, biomass
};
struct Atmosphere {
    int4 extent;        // width, height, hour, seed
    float4 breeze;      // vector x,z, wind strength, precipitation
    float4 weather;     // air temperature, snowfall, irradiance, lightning
};
kernel void ecology(device const EcologyCell *prior [[buffer(0)]],
                    device const EcologySource *src [[buffer(1)]],
                    device EcologyCell *next [[buffer(2)]],
                    constant Atmosphere &e [[buffer(3)]],
                    uint2 p [[thread_position_in_grid]]) {
    int w=e.extent.x,h=e.extent.y,i=int(p.y)*w+int(p.x);
    EcologyCell a=prior[i],result={};
    EcologySource s=src[i];
    int left=p.x>0?i-1:i,right=p.x+1<uint(w)?i+1:i;
    int back=p.y>0?i-w:i,front=p.y+1<uint(h)?i+w:i;
    float4 adjacent=prior[left].pollution+prior[right].pollution+prior[back].pollution+prior[front].pollution;
    float4 neighbours=prior[left].climate+prior[right].climate+prior[back].climate+prior[front].climate;
    float2 v=e.breeze.xy*(.04f+.19f*saturate(e.breeze.z/15.f));
    float2 upwind=float2(prior[v.x>0?left:right].pollution.x,prior[v.y>0?back:front].pollution.x);
    float trans=dot(abs(v),upwind-a.pollution.xx);
    float4 diff=adjacent-a.pollution*4;
    float rain=e.breeze.w, cover=saturate(s.emissions.z);
    float air=a.pollution.x+.062f*diff.x+trans;
    float particles=air*(.907f-rain*.125f-.047f*cover)+s.emissions.x;
    float settling=air*(.008f+rain*.033f);
    float soil=max(0.f,a.pollution.y*.996f+.006f*diff.y+settling*.17f+s.use.z*.032f);
    float aquifer=a.pollution.z*.997f+diff.z*.003f+soil*(.0009f+rain*.0018f);
    float runoff=mix(a.pollution.w,s.land.z,.45f)+rain*soil*.023f*s.land.y;
    result.pollution=clamp(float4(particles,soil,aquifer,runoff),0.f,4.f);

    // Spread acoustic power in the energy domain, then use log10 only for the UI.
    float source=s.emissions.y*(1-.68f*cover);
    float sound=(source+.168f*neighbours.x*(1-.78f*cover))*.76f+a.climate.x*.135f;
    float priorHeat=a.climate.y+.046f*(neighbours.y-a.climate.y*4);
    float heat=e.weather.x-.0064f*s.land.x+min(7.f,s.emissions.w)*1.32f-1.11f*cover-s.land.y*1.23f;
    float temp=mix(priorHeat,heat,.28f);
    float pack=saturate(a.climate.z+e.weather.y*saturate((2-temp)*.5f)-max(temp,0.f)*(.004f+.003f*e.weather.z));
    float spread=dot(abs(v),float2(prior[v.x>0?left:right].climate.w,prior[v.y>0?back:front].climate.w));
    float fuel=saturate(a.amenity.w+(s.land.w+.12f-.99f*a.amenity.w)*.008f-a.climate.w*.23f);
    float flame=max(a.climate.w*(.51f+fuel*.76f),s.use.w+e.weather.w*max(0.f,seed2(float2(p)+float(e.extent.z))-.997f)*400.f);
    flame+=(neighbours.w*.093f+spread*.95f)*fuel;
    flame*=max(0.f,1-rain*.77f-pack*.84f-.55f*saturate(s.use.y-.5f)-s.land.y);
    result.climate=float4(min(16.f,sound),clamp(temp,-72.f,65.f),pack,saturate(flame));
    float nb=prior[left].amenity.y+prior[right].amenity.y+prior[back].amenity.y+prior[front].amenity.y;
    float access=saturate(s.use.y*.52f+(prior[left].amenity.z+prior[right].amenity.z+prior[back].amenity.z+prior[front].amenity.z)*.119f);
    float attraction=saturate(.27f+cover*.24f+s.land.y*.27f+access*.15f+.095f*nb-.18f*particles-.10f*soil-.08f*sound);
    float offered=clamp(.25f+.52f*attraction+.37f*access+.12f*log(1+s.use.x)-.33f*flame-.19f*particles-.08f*sound,.05f,2.8f);
    float smoothValue=mix(a.amenity.x,offered,.095f);
    result.amenity=float4(smoothValue,attraction,access,fuel);
    next[i]=result;
}
// Shared metric cross sections. Object dispatch is one civil alignment interval.
// A meshlet expands up to 16 independent horizontal, vertical or sloped strips.
struct SpanGeometry {float4 a,b,flank;uint4 shape;};
struct AlignmentStrip {float4 ends,surface;};
struct RoadPacket {
  uint ids[32];
  float dist[32];
  ushort entry[1024]; // bits 10..14=slot, bits 0..9=local mesh group
};
[[object,max_total_threads_per_threadgroup(32)]]
void spanObject(object_data RoadPacket& data [[payload]],mesh_grid_properties grid,
 constant Frame& f [[buffer(0)]],device const SpanGeometry* spans [[buffer(1)]],
 constant uint4& countInfo [[buffer(2)]],uint lane [[thread_index_in_simdgroup]],
 uint3 id [[threadgroup_position_in_grid]]){
    uint idx=id.x*32u+lane;
    bool keep=false;
    uint mg=0u;
    float d=0.f;
    if(idx<countInfo.x){
        SpanGeometry span=spans[idx];
        float3 middle=(span.a.xyz+span.b.xyz)*.5f;
        float3 delta=f.eyeTime.xyz-middle;
        float d2=dot(delta,delta);
        float radius=float(span.shape.z);
        bool inView=d2<=10500.f*10500.f && (f.flags.x>0 ? visibleLight(middle,radius,f):visible(middle,radius,f));
        if(inView){
            d=sqrt(d2);
            mg=f.flags.x>0 ? 1u:((span.shape.y+15u)/16u);
            keep=mg>0u;
        }
    }
    uint slot=simd_prefix_exclusive_sum(keep?1u:0u);
    uint meshAdd=keep?mg:0u;
    uint meshOffset=simd_prefix_exclusive_sum(meshAdd);
    uint meshTotal=simd_sum(meshAdd);
    if(keep){
        data.ids[slot]=idx;
        data.dist[slot]=d;
        for(uint k=0u;k<mg;++k) data.entry[meshOffset+k]=ushort((slot<<10u)|k);
    }
    if(lane==0u) grid.set_threadgroups_per_grid(uint3(meshTotal,1,1));
}
[[mesh,max_total_threads_per_threadgroup(64)]]
void spanMesh(object_data const RoadPacket& data [[payload]],Quad16Mesh out,
  constant Frame& f [[buffer(0)]],device const SpanGeometry* spans [[buffer(1)]],
  device const AlignmentStrip* bands [[buffer(2)]],uint tid [[thread_index_in_threadgroup]],
  uint3 group [[threadgroup_position_in_grid]]){
    ushort packed=data.entry[group.x];
    uint slot=packed>>10u,localGroup=packed&0x3FFu;
    SpanGeometry s=spans[data.ids[slot]];
    uint quad=tid>>2,which=localGroup*16u+quad,corner=tid&3u;
    uint count=min(16u,s.shape.y-localGroup*16u);
    if(!tid)out.set_primitive_count(count*2);
    if(quad>=count)return;
    uint start=quad*4;
    AlignmentStrip strip=bands[s.shape.x+which];
    bool reject=data.dist[slot]>strip.surface.w || (f.flags.x>0 && which>0);
    if(!corner)quadIndices(out,quad*6,start,start+1,start+2,start+3);
    Surface v={};
    if(reject) {
        v.pos=float4(0,0,-1,1);out.set_vertex(tid,v);return;
    }
    float4 axis=corner<2?s.a:s.b;
    float2 right=corner<2?s.flank.xy:s.flank.zw;
    float x=(corner&1u)?strip.ends.y:strip.ends.x;
    float h=(corner&1u)?strip.ends.w:strip.ends.z;
    if(corner>=2u && strip.surface.y<0.f) h=(corner&1u)?strip.surface.z:-1.f-strip.surface.y;
    v.world=axis.xyz+float3(x*right.x,h,x*right.y);
    v.type=strip.surface.y>0?231u:2u;
    v.tex=float2(axis.w/max(1.f,strip.surface.y),strip.surface.z/max(1.f,strip.surface.y));
    paved(v,strip.surface.x,x);
    project(v,f);out.set_vertex(tid,v);
}

// Compare projected size against the normal 47 degree lens. Stagger the
// thresholds by site so rows of buildings do not all change in one frame.
inline float buildingLOD(float2 origin,constant Frame& f) {
    float cotHalf=length(float3(f.vp[0].y,f.vp[1].y,f.vp[2].y));
    float lens=clamp(2.3f/max(cotHalf,.01f),.65f,1.45f);
    return lens*(.92f+.16f*seed2(floor(origin*.5f)))/f.atmosphere.x;
}
struct UrbanEnvelope {float4 base,plan,profile;uint4 finish;};
struct BlockPacket {
  uint ids[32];
  float dist[32];
  uchar details[32];
  uchar entry[192]; // bits 3..7=slot, bits 0..2=local mesh group (0..5)
};
[[object,max_total_threads_per_threadgroup(32)]]
void blockObject(object_data BlockPacket& packet [[payload]],mesh_grid_properties grid,
 constant Frame& f [[buffer(0)]],device const UrbanEnvelope* stock [[buffer(1)]],
 constant uint4& countInfo [[buffer(2)]],uint lane [[thread_index_in_simdgroup]],
 uint3 id [[threadgroup_position_in_grid]]){
    uint idx=id.x*32u+lane;
    bool keep=false;
    uint detail=0u,mg=0u;
    float d=0.f;
    if(idx<countInfo.x){
        UrbanEnvelope b=stock[idx];
        float h=b.profile.x*.5f;
        float3 center=b.base.xyz+float3(0,h,0);
        float radius=h+15.f;
        bool inView=false;
        if(f.flags.x>0){
            inView=visibleLight(center,radius,f);
        } else {
            float3 delta=center-f.eyeTime.xyz;
            float d2=dot(delta,delta);
            if(d2<=13000.f*13000.f && visible(center,radius,f)){
                d=sqrt(d2);
                inView=true;
            }
        }
        if(inView){
            float lod=clamp(1400.f/max(f.size.y,1.f),.75f,1.7f)*buildingLOD(b.base.xz,f);
            bool decorate=f.flags.x==0 && d*lod<528;
            bool high=decorate && d*lod<310;
            detail=decorate?(high?2u:1u):0u;
            mg=b.finish.y==1u?2u:2u+detail*2u;
            keep=true;
        }
    }
    uint slot=simd_prefix_exclusive_sum(keep?1u:0u);
    uint meshAdd=keep?mg:0u;
    uint meshOffset=simd_prefix_exclusive_sum(meshAdd);
    uint meshTotal=simd_sum(meshAdd);
    if(keep){
        packet.ids[slot]=idx;
        packet.dist[slot]=d;
        packet.details[slot]=uchar(detail);
        for(uint k=0u;k<mg;++k) packet.entry[meshOffset+k]=uchar((slot<<3u)|k);
    }
    if(lane==0u) grid.set_threadgroups_per_grid(uint3(meshTotal,1,1));
}
__attribute__((always_inline)) inline float3 localVertex(float2 p,float h,UrbanEnvelope b) {
    float2 dir=b.plan.xy;
    float2 t=dir*p.x+float2(-dir.y,dir.x)*p.y;
    return b.base.xyz+float3(t.x,h,t.y);
}
__attribute__((always_inline)) inline float2 sidePt(uint face,float corner,float2 size){
    switch(face&3u){
        case 0:return float2(corner,-1)*size;
        case 1:return float2(1,corner)*size;
        case 2:return float2(-corner,1)*size;
        default:return float2(-1,-corner)*size;
    }
}
__attribute__((always_inline)) inline float2 sideNormal(uint face) {
    return sidePt(face,0,float2(1));
}
__attribute__((always_inline)) inline void urbanQuad(Quad16Mesh out,uint index,uint corner,uint tid,thread Surface& v,
                      constant Frame& f) {
    const uint begin=index<<2;
    if(corner==0)quadIndices(out,index*6,begin,begin+1,begin+2,begin+3);
    projectRelative(v,f);out.set_vertex(tid,v);
}
__attribute__((always_inline)) inline void facadeVertex(thread Surface& v,UrbanEnvelope b,float2 p,float h,uint shader,float2 uv) {
    v.world=localVertex(p,h,b);
    v.depth=h;v.type=shader;v.tex=uv;
}
__attribute__((always_inline)) inline void outerRing(thread Surface& v,UrbanEnvelope b,uint face,float u,float t,float2 extent,float2 inset,float floor,float roof,uint style,bool plane){
    float2 a=sidePt(face,u,extent),end=sidePt(face,u,inset);
    float2 p=plane?mix(a,end,t):a;
    float width=(face&1u)?extent.y:extent.x;
    float y=plane?floor:mix(floor,roof,t);
    facadeVertex(v,b,p,y,style,float2(width*u,y));
}
[[mesh,max_total_threads_per_threadgroup(64)]]
void blockMesh(object_data const BlockPacket& packet [[payload]],Quad16Mesh out,
 constant Frame& f [[buffer(0)]],device const UrbanEnvelope* stock [[buffer(1)]],
 uint tid [[thread_index_in_threadgroup]],uint3 group [[threadgroup_position_in_grid]]){
    uchar packed=packet.entry[group.x];
    uint slot=packed>>3u,localGroup=packed&7u;
    UrbanEnvelope b=stock[packet.ids[slot]];
    b.base.xyz=renderOrigin(b.base.xyz,f);
    const uint q=tid>>2,c=tid&3u,face=q&3u;
    float u=(c&1u)?1:-1,t=(c&2u)?1:0;
    float2 size=b.plan.zw*.5f;
    float2 platform=float2(10.97f,11.01f);
    float2 lobby=b.profile.y>0 ? float2(9.88f,9.64f):size;
    float height=b.profile.x,shoulder=b.profile.z,setback=b.profile.w;
    float2 crown=size-float2(setback,setback*.67f);
    uint use=b.finish.y,id=b.finish.z,pattern=160+b.finish.x;
    Surface v={};
    v.tint=b.finish.w>0 ? half3(float3((b.finish.w>>16)&255,(b.finish.w>>8)&255,b.finish.w&255)*(1.f/255.f))
                        : half3(float3(.68f+float(id%11u)*.027f,.65f+float((id/7u)%13u)*.024f,.625f+float((id/19u)%11u)*.021f));
    if(b.finish.w==0u && use<=1u) {
        // Keep masonry families chromatically coherent. Independent random
        // red, green and blue channels gave entire blocks a green cast.
        float tone=float((id*13u)%23u)/22.f;
        float3 lime=mix(float3(.79f,.765f,.722f),float3(.97f,.94f,.89f),tone);
        float3 brick=mix(float3(.70f,.535f,.455f),float3(.914f,.753f,.631f),tone);
        float3 cool=mix(float3(.665f,.681f,.702f),float3(.896f,.892f,.877f),tone);
        v.tint=half3(id%7u==2u?brick:id%3u==1u?cool:lime);
    }
    v.normal=half3(0.h,half(id%109u),half(use));
    if(localGroup==0u) {
        uint quads=b.profile.y>0 ? 16u:8u;
        if(!tid)out.set_primitive_count(quads*2);
        if(q>=quads)return;
        if(q<4)outerRing(v,b,face,u,t,platform,lobby,-1.6,0,172,false);
        else if(q<8)outerRing(v,b,face,u,t,platform,lobby,0,0,173,true);
        else if(q<12)outerRing(v,b,face,u,t,lobby,lobby,0,b.profile.y,170,false);
        else outerRing(v,b,face,u,t,lobby,size,b.profile.y,0,171,true);
    }else if(localGroup==1u){
        if(use==1){
            // Open gable roofs with two exterior triangular end faces.
            uint quads=8;
            if(!tid)out.set_primitive_count(14);
            if(q>=quads)return;
            if(q<4)outerRing(v,b,face,u,t,size,size,0,height,pattern,false);
            else if(q<6){
                float side=q==4?-1:1;
                float2 p=float2(size.x*side*(1-t),size.y*u);
                facadeVertex(v,b,p,height+t*3.24f,175,float2(u*size.y,t*size.x));
            }else{
                if(c==3)return;
                float2 p=float2(size.x*u*(1-t),q==6?-size.y:size.y);
                facadeVertex(v,b,p,height+t*3.24f,172,float2(p.x,height+t*3.24f));
                if(c==0){
                    const uint first=q*4,base=36+(q-6)*3;
                    out.set_index(base,first);out.set_index(base+1,first+1);out.set_index(base+2,first+2);
                }
                projectRelative(v,f);out.set_vertex(tid,v);return;
            }
        }else {
            bool step=setback>.01f;
            uint quads=step?13u:5u;
            if(!tid)out.set_primitive_count(quads*2);
            if(q>=quads)return;
            uint roofStyle=use==3?176u:171u;
            if(q<4)outerRing(v,b,face,u,t,size,size,b.profile.y,shoulder,pattern,false);
            else if(!step || q>=12) {
                float2 p=float2(u,t*2-1)*crown;
                facadeVertex(v,b,p,height,roofStyle,p);
            }
            else if(q<8)outerRing(v,b,face,u,t,size,crown,shoulder,0,171,true);
            else outerRing(v,b,face,u,t,crown,crown,shoulder,height,pattern,false);
        }
    }else if(localGroup==2u) {
        // Perimeter coping. Inset means the outside wall does not continue
        // through an opaque cap, leaving only exposed surfaces.
        if(!tid)out.set_primitive_count(24);
        if(q>=12)return;
        float2 at=sidePt(face,u,crown),inside=sidePt(face,u,crown-.24f);
        float ridge=.46f+float(id%4)*.108f;
        if(q<4)facadeVertex(v,b,at,height+t*ridge,172,float2(u*8,t));
        else if(q<8)facadeVertex(v,b,mix(at,inside,t),height+ridge,177,float2(u*8,t));
        else facadeVertex(v,b,inside,height+t*ridge,172,float2(u*8,t));
    }else if(localGroup==3u){
        // Outdoor equipment penthouse, screened louvres and roof access hut.
        if(!tid)out.set_primitive_count(30);
        if(q>=15)return;
        uint k=q/5,wall=q%5;
        float2 pos=k==0?float2(-1.8f,1.4f):k==1?float2(3.06f,-1.89f):float2(-1.8f,-2.64f);
        float2 extent=k==0?float2(2.1f,1.98f):float2(1.24f,1.24f);
        float high=k==0?2.73f:1.09f;
        float2 p=wall<4 ? sidePt(wall,u,extent):float2(u,2*t-1)*extent;
        facadeVertex(v,b,p+pos,height+(wall<4?t*high:high),wall<4 ? 178u:179u,
                     wall<4 ? float2(p.x+p.y,t*high):p);
    }else if(localGroup==4u) {
        if(!tid)out.set_primitive_count(32);
        // Shop awnings, exterior supports and recessed entrance blades.
        uint n=q/4;float side=(q&1)?1:-1;
        float offset=n==2?-4.8f:4.8f;
        float2 at=0;
        float h=3.02f*t;
        if(n<2) {
            float sign=n==0?1:-1;
            at=float2(u*lobby.x*.715f,sign*(lobby.y+mix(.02f,2.19f,t)));
            h=3.02f+.16f*t;
            if(face==1) {at.y=sign*(lobby.y+2.18f);h=2.88f+.30f*t;}
            if(face>=2) {at.x=side*lobby.x*.715f;h=2.9f+.28f*(u*.5f+.5f);}
        }else{at=float2(offset,lobby.y+1.72f)+sidePt(face,u,float2(.087f,.104f));}
        facadeVertex(v,b,at,h,177,at);
    }else{
        // Vertical exterior fins on alternate structural grid lines.
        if(!tid)out.set_primitive_count(32);
        float side=float(q>>2)/3.f;
        float along=mix(-.82f,.82f,side);
        float2 p=sidePt(face,along,size)+sideNormal(face)*(.122f+.122f*u);
        float h=mix(b.profile.y,shoulder,t);
        facadeVertex(v,b,p,h,177,float2(along,h));
    }
    urbanQuad(out,q,c,tid,v,f);
}
struct StreetPole {float4 base,axis;};
struct PolePacket {uint ids[32];};
[[object,max_total_threads_per_threadgroup(32)]]
void poleObject(object_data PolePacket& packet [[payload]],mesh_grid_properties grid,
  constant Frame& f [[buffer(0)]],device const StreetPole* poles [[buffer(1)]],
  constant uint4& countInfo [[buffer(2)]],uint lane [[thread_index_in_simdgroup]],
  uint3 i [[threadgroup_position_in_grid]]){
    uint idx=i.x*32u+lane;
    bool keep=false;
    if(idx<countInfo.x){
        float3 p=poles[idx].base.xyz;
        float3 delta=f.eyeTime.xyz-p;
        keep=dot(delta,delta)<810.f*810.f && (f.flags.x>0 ? visibleLight(p,12.f,f):visible(p,12.f,f));
    }
    uint slot=simd_prefix_exclusive_sum(keep?1u:0u);
    uint total=simd_sum(keep?1u:0u);
    if(keep) packet.ids[slot]=idx;
    if(lane==0u) grid.set_threadgroups_per_grid(uint3(total,1,1));
}
[[mesh,max_total_threads_per_threadgroup(64)]]
void poleMesh(object_data const PolePacket& info [[payload]],Quad16Mesh out,
  constant Frame& f [[buffer(0)]],device const StreetPole* poles [[buffer(1)]],
  uint tid [[thread_index_in_threadgroup]],uint3 group [[threadgroup_position_in_grid]]){
    StreetPole pole=poles[info.ids[group.x]];
    uint q=tid>>2,c=tid&3u;
    float u=float(c&1u),v=float((c>>1)&1u);
    uint quads=pole.axis.z>0?16:11;
    if(!tid)out.set_primitive_count(quads*2);
    if(q>=quads)return;
    float3 axis=float3(pole.axis.x,0,pole.axis.y);
    float3 up=float3(0,1,0),side=cross(axis,up);
    pole.base.xyz=renderOrigin(pole.base.xyz,f);
    float h=pole.base.w;
    Surface ver={};ver.tint=half3(.36,.39,.406);ver.type=2;
    if(q<6){
        float angle=(float(q)+u)*1.04719755f;
        ver.world=pole.base.xyz+up*(v*h)+(axis*cos(angle)+side*sin(angle))*(.104f-.046f*v);
    }else{
        uint face=(q-6)%5;
        float sign=q<11?-1:1;
        float3 arm=pole.base.xyz+up*h;
        if(face<2){
            ver.world=arm+axis*sign*1.7f*u+up*((u-1)*.29f+(v-.5f)*.086f)+side*(float(face)-.5f)*.086f;
        }else if(face<4) {
            ver.world=arm+axis*sign*(1.7f+u*.82f)+side*(v-.5f)*.31f+up*(face==2?-.063f:.064f);
            if(face==2){ver.type=253;ver.tint=half3(1,.851,.56);ver.depth=1-f.season.x;}
        }else{
            ver.world=arm+axis*sign*2.52f+side*(u-.5f)*.31f+up*(v-.5f)*.127f;
        }
    }
    urbanQuad(out,q,c,tid,ver,f);
}
// Shared studio lighting for the catalogue and translucent placement pass.
struct PortraitLens {
    float4x4 camera,sunVP;
    float4 eye,key,gain;
};
struct FloorPoint { float4 position [[position]]; float3 point; };
vertex FloorPoint portraitGround(constant PortraitLens& lens [[buffer(0)]],uint id [[vertex_id]]) {
    float2 p=kGroundCorners[id]*lens.gain.w*1.5f;
    float3 world=float3(p.x,lens.gain.z,p.y);
    float4 pos=lens.camera*float4(world,1);
    pos.z=.000001f;
    return {pos,world};
}
// Transparent shadow receiver. The blocker-to-plane distance determines the
// penumbra. Unoccluded pixels retain zero alpha over either showroom backdrop.
fragment half4 portraitContact(FloorPoint in [[stage_in]],constant PortraitLens& lens [[buffer(0)]],
                               constant LightAtlas& atlas [[buffer(1)]]) {
    float3 clip=(lens.sunVP*float4(in.point,1)).xyz;
    float2 uv=clip.xy*float2(.5f,-.5f)+.5f;
    float margin=.5f-max(abs(uv.x-.5f),abs(uv.y-.5f));
    if(margin<0.f || clip.z>=1)discard_fragment();
    constexpr sampler nearMap(coord::normalized,filter::nearest,address::clamp_to_zero);
    constexpr sampler pcf(coord::normalized,filter::linear,address::clamp_to_zero,compare_func::greater_equal);
    float z=max(.00001f,clip.z+.00003f);
    float blocker=atlas.shadow.sample(nearMap,uv);
    float spread=mix(.0016f,.021f,smoothstep(.0f,.365f,blocker-z));
    float visibility=0,soft=0;
    for(int j=0;j<24;j++){
        float angle=float(j)*2.39996323f;
        float2 pos=float2(cos(angle),sin(angle))*sqrt((float(j)+.5f)/24.f);
        visibility+=atlas.shadow.sample_compare(pcf,uv+pos*spread,z);
        soft+=atlas.shadow.sample_compare(pcf,uv+pos*.029f,z);
    }
    float strength=(1.f-visibility/24.f)*.32f+(1.f-soft/24.f)*.257f;
    strength*=smoothstep(.0f,.041f,margin);
    return half4(half3(.016h,.021h,.029h)*half(strength),half(strength));
}
vertex float4 studioShadow(constant PortraitLens& lens [[buffer(0)]],
                            device const float4* model [[buffer(1)]],uint id [[vertex_id]]) {
    return lens.sunVP*float4(model[id].xyz,1);
}
vertex Surface studioVertex(constant PortraitLens& lens [[buffer(0)]],
                            device const float4* model [[buffer(1)]],uint id [[vertex_id]]) {
    float4 a=model[id];
    Surface v=librarySurface(a,a.xyz);
    architecture(v,model,id-id%3u,float4(1,0,1,1),a.xyz,float2(0));
    v.pos=lens.camera*float4(a.xyz,1);
    return v;
}
fragment half4 studioLight(Surface in [[stage_in]],constant PortraitLens& lens [[buffer(0)]],
                            constant LightAtlas& atlas [[buffer(1)]]){
    float3 p=in.world;
    float3 V=normalize(lens.eye.xyz-p),L=lens.key.xyz;
    Coating coat=in.type>=vehicleSurface ? vehicleCoat(in,V,atlas,0,0):libraryCoat(in,V,atlas,lens.key.w<.5f);
    float3 n=coat.normal,a=coat.base;
    float4 q=lens.sunVP*float4(p+n*lens.gain.y,1);
    float2 uv=q.xy*float2(.5f,-.5f)+.5f;
    constexpr sampler comp(coord::normalized,filter::linear,address::clamp_to_edge,compare_func::greater_equal);
    float direct=0;
    for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++){
        direct+=atlas.shadow.sample_compare(comp,uv+float2(i,j)*.0012f,q.z+.00042f)*.04f;
    }
    float light=saturate(dot(n,L));
    float3 high=normalize(L+V);
    float gloss=pow(saturate(dot(n,high)),mix(140.f,4.f,coat.rough))*(1-coat.rough);
    float ao=coat.ao*(.83f+.17f*smoothstep(.02f,1.1f,p.y));
    float rim=saturate(dot(n,float3(.53,.77,-.34)));
    float3 indirect=(float3(.362,.442,.54)*(.87f+.31f*n.y)+float3(.197,.194,.18)*rim)*ao;
    float3 sun=float3(1.38,1.247,1.12)*light*direct;
    float3 result=a*a*(indirect+sun)+coat.spec*gloss*direct+coat.glow*.29+coat.indirect;
    result*=lens.gain.x;
    result=result*(2.29f*result+.08f)/(result*(2.09f*result+.72f)+.131f);
    result=pow(max(result,0.f),float3(.476));
    return half4(half3(saturate(result)),1);
}

struct LibrarySite { float4 origin,axis;uint4 spans; };
struct LibraryPacket {
  uint indices[32];
  uint lengths[32];
  ushort entry[1024]; // bits 10..14=slot, bits 0..9=local mesh group
};
inline float3 sitePosition(float3 p,LibrarySite site,constant Frame& f) {
    float2 x=site.axis.xy, z=float2(-x.y,x.x);
    float2 q=(x*p.x+z*p.z)*site.axis.z;
    return renderOrigin(site.origin.xyz,f)+float3(q.x,p.y*site.axis.w,q.y);
}
[[object,max_total_threads_per_threadgroup(32)]]
void civicObject(object_data LibraryPacket& data [[payload]],mesh_grid_properties grid,
  constant Frame& f [[buffer(0)]],device const LibrarySite* sites [[buffer(1)]],
  constant uint4& countInfo [[buffer(2)]],uint lane [[thread_index_in_simdgroup]],
  uint3 id [[threadgroup_position_in_grid]]){
    uint idx=id.x*32u+lane;
    bool keep=false;
    uint size=0u,mg=0u;
    bool farProxy=false;
    if(idx<countInfo.x){
        LibrarySite site=sites[idx];
        // Wide buildings pack their horizontal bounding radius as a negative
        // value, keeping a 48-byte record for every normal instance.
        float3 p=site.origin.xyz+float3(0,max(0.f,site.origin.w)*.5f,0);
        float r=site.origin.w<0.f ? -site.origin.w:site.origin.w*.52f+36;
        float d=length(p-f.eyeTime.xyz);
        bool shadow=f.flags.x>0;
        bool inView=shadow ? visibleLight(p,r,f):(d<=14000.f && visible(p,r,f));
        if(inView){
            float distance=d*clamp(1350.f/max(f.size.y,1.f),.74f,1.76f)*buildingLOD(site.origin.xz,f);
            farProxy=!shadow && distance>max(2400.f,65.f*r);
            size=farProxy ? (site.spans.y>>16u)&255u :
              ((shadow||distance>720) ? site.spans.y:distance>310 ? site.spans.z:site.spans.w)&65535u;
            mg=(size+59u)/60u;
            keep=mg>0u;
        }
    }
    uint slot=simd_prefix_exclusive_sum(keep?1u:0u);
    uint meshAdd=keep?mg:0u;
    uint meshOffset=simd_prefix_exclusive_sum(meshAdd);
    uint meshTotal=simd_sum(meshAdd);
    if(keep){
        data.indices[slot]=idx;
        data.lengths[slot]=size|(farProxy?0x80000000u:0u);
        for(uint k=0u;k<mg;++k) data.entry[meshOffset+k]=ushort((slot<<10u)|k);
    }
    if(lane==0u) grid.set_threadgroups_per_grid(uint3(meshTotal,1,1));
}
[[mesh,max_total_threads_per_threadgroup(64)]]
void civicMesh(object_data const LibraryPacket& data [[payload]],CivicMesh out,constant Frame& f [[buffer(0)]],
  device const LibrarySite* sites [[buffer(1)]],device const float4* model [[buffer(2)]],
  uint tid [[thread_index_in_threadgroup]],uint3 group [[threadgroup_position_in_grid]]){
    ushort packed=data.entry[group.x];
    uint slot=packed>>10u,localGroup=packed&0x3FFu;
    LibrarySite b=sites[data.indices[slot]];
    uint length=data.lengths[slot]&65535u;
    uint offset=b.spans.x-((data.lengths[slot]>>31u)!=0u ? length:0u);
    uint start=localGroup*60u,n=min(60u,length-start);
    if(tid==0)out.set_primitive_count(n/3u);
    if(tid>=n)return;
    float4 a=model[offset+start+tid];
    Surface v=librarySurface(a,sitePosition(a.xyz,b,f));
    architecture(v,model,offset+start+tid-tid%3u,b.axis,a.xyz,b.origin.xz);
    uint rgb=((b.spans.y>>24u)<<16u)|((b.spans.z>>24u)<<8u)|(b.spans.w>>24u);
    if(rgb && (v.type==181u || v.type==182u || v.type==183u || v.type==184u ||
               v.type==204u || v.type==205u || v.type==211u || v.type==218u))
        v.tint=half3(packedColor(rgb));
    projectRelative(v,f);out.set_vertex(tid,v);
    out.set_index(tid,tid);
}
vertex Surface siteVertex(constant Frame& f [[buffer(0)]],device const float4* model [[buffer(1)]],
                          constant LibrarySite& site [[buffer(2)]],uint id [[vertex_id]]) {
    float4 a=model[id];
    Surface v=librarySurface(a,sitePosition(a.xyz,site,f));
    architecture(v,model,id-id%3u,site.axis,a.xyz,site.origin.xz);
    projectRelative(v,f);
    return v;
}
fragment half4 sitePreview(Surface in [[stage_in]],constant Frame& f [[buffer(0)]],constant LightAtlas& atlas [[buffer(1)]]) {
    float3 V=normalize(-in.world);
    in.world+=f.eyeTime.xyz;
    Coating c=libraryCoat(in,V,atlas,f.englishSigns>.5f);
    float lum=.68f+.44f*saturate(dot(c.normal,f.sun.xyz));
    return half4(half3(c.base*lum+sqrt(c.indirect)),.92h);
}
vertex float4 carShadow(constant PortraitLens& lens [[buffer(0)]],device const CoachVertex* model [[buffer(1)]],
                         constant AutoInstance& pose [[buffer(2)]],uint id [[vertex_id]]) {
    if(!showKit(model[id].normal.w,uint(pose.motion.x)))return float4(0,0,-1,1);
    return lens.sunVP*float4(model[id].point.xyz,1);
}
vertex Surface carPortrait(constant PortraitLens& lens [[buffer(0)]],device const CoachVertex* model [[buffer(1)]],
                           constant AutoInstance& pose [[buffer(2)]],uint id [[vertex_id]]) {
    Surface v=roadVehicle(model[id],pose,true);
    v.pos=lens.camera*float4(v.world,1);
    if(!showKit(model[id].normal.w,uint(pose.motion.x))) v.pos=float4(0,0,-1,1);
    return v;
}
// Exercise the exact receiver math on synthetic grade-separated points.
kernel void samplePavement(device const TrafficClusters& lights [[buffer(0)]],
    device const float4* probes [[buffer(1)]],device float4* values [[buffer(2)]],uint id [[thread_position_in_grid]]) {
    float4 probe=probes[id];
    values[id]=pavementLight(lights,probe.xyz,float3(.5f,.707f,-.5f),float3(0,1,0),probe.w,.02f,11.f);
}
// World-space hydrometeors occupy four concentric volumes. Quantized drift
// periods keep the world anchored when the camera moves or the clock wraps.
// These translucent particles never write depth or replace solid motion.
struct DropVertex {
    float4 pos [[position]];
    float2 local;
    half4 light [[flat]];
    half snow [[flat]];
};
vertex DropVertex weatherDrop(constant Frame& f [[buffer(0)]],
                              uint id [[vertex_id]],uint i [[instance_id]]){
    DropVertex v={};
    const float layer=float(i&3u);
    float2 pair=float2(i&255u,i>>8u);
    float3 r=float3(seed2(pair+44.3f),seed2(pair+71.8f),seed2(pair+11.87f));
    float k=seed2(pair+100.7f);
    bool snow=f.weather.y>f.weather.x;
    float strength=max(f.weather.x,f.weather.y);
    float extent=8.f*exp2(layer);
    float3 velocity=float3(f.windSnow.x*(snow?.6f:.45f),snow?-(.72f+1.1f*k):-(7.6f+2.72f*k),f.windSnow.y*(snow?.6f:.45f));
    const float dt=f.current.x;
    float drift=6.2831853f*(r.x+r.z+floor(76.f+k*220.f)*dt/1024.f);
    float3 point=r*(2.f*extent)+dt*round(velocity*512.f/extent)*(extent/512.f);
    if(snow)point.xz+=(.13f+.27f*k)*float2(cos(drift),sin(drift));
    const float3 eye=f.eyeTime.xyz;
    float3 delta=fract(.5f+(point-eye)/(2.f*extent))*2.f-1.f;
    float d=length(delta);
    const float inner=smoothstep(layer<.5f?.124f:.28f,layer<.5f?.38f:.49f,d);
    float opacity=inner*(1.f-smoothstep(.75f,1.f,d));
    float3 p=delta*extent+eye;
    float4 q=f.vp*float4(p,1);
    if(opacity<=0.f || q.w<.9f || any(abs(q.xy)>q.w*1.07f)){
        v.pos=float4(0,0,-1,1);return v;
    }
    float4 motion=f.vp*float4(velocity,0);
    float2 streak=(motion.xy-q.xy*(motion.w/q.w))*(.5f*f.size.xy/q.w);
    float2 axis=streak/max(length(streak),.0001f);
    if(snow)axis=float2(cos(drift),sin(drift));
    float radius=snow?clamp((.0031f+.0072f*k)*f.size.y/q.w,.84f,3.24f):.63f+.24f*k;
    float tail=snow?radius*1.14f:clamp(length(streak)*.016f,.95f,17.f);
    float2 local=float2(id&1u,id>>1u)*2.f-1.f;
    float2 offset=local.x*radius*float2(-axis.y,axis.x)+local.y*tail*axis;
    v.local=local;
    v.pos=q;
    v.pos.xy+=(offset+f.size.zw*float2(1,-1))*2.f*q.w/f.size.xy;
    const float a=(snow?.68f:.285f)*opacity*(.57f+.43f*k)*(.4f+.6f*sqrt(strength));
    float3 diffuse=mix(float3(.09f,.144f,.212f),snow?float3(1.75f,1.85f,2.f):float3(.736f,.82f,.91f),f.season.x);
    v.light=half4(half3(diffuse*a),half(a));
    v.snow=half(snow);
    return v;
}
fragment half4 dropLight(DropVertex v [[stage_in]]){
    half2 r=half2(v.local);
    half falloff=max(0.h,1.h-dot(r,r));
    half profile=mix(falloff,falloff*(1.85h-.85h*falloff),v.snow);
    float4 out=float4(v.light*profile);
    return safeRGBA(out.rgb,out.a);
}
// Split the rotating ladder from the wheel/door archive while deployed.
// Positions here are already in the same world frame as the nozzle outlet.
vertex Surface fireGear(constant Frame& f [[buffer(0)]],device const CoachVertex* gear [[buffer(1)]],
                        uint id [[vertex_id]]){
    AutoInstance placement={float4(0),float4(1,0xbb2b21,0,0),float4(4,0,0,0)};
    Surface v=roadVehicle(gear[id],placement,true);
    project(v,f);
    return v;
}
// Transparent launch plume. Depth testing is read-only. Back and front
// banks of steam enclose the emissive slices and can obscure the tower.
struct RangeLight {float4 mount;float4 nozzle;};
struct LaunchSample {
    float4 pos [[position]];
    float2 uv;
    float4 local;
    float4 param [[flat]];
    float4 sun [[flat]];
};
vertex LaunchSample exhaustField(constant Frame& f [[buffer(0)]],constant RangeLight& e [[buffer(1)]],
                                uint id [[vertex_id]],uint ix [[instance_id]]) {
    LaunchSample v={};
    const float2 q=float2(id&1u,id>>1u)*2.f-1.f;
    const float t=e.nozzle.w,scale=e.mount.w;
    const float3 base=e.mount.xyz,engine=e.nozzle.xyz;
    const float h=(engine.y-base.y)/scale;
    const float ignite=smoothstep(.001f,.045f,t);
    const float heating=ignite*(1.f-smoothstep(32.f,124.f,h));
    float3 center=base;
    float3 toEye=f.eyeTime.xyz-engine;
    float2 front=toEye.xz*rsqrt(max(.00001f,dot(toEye.xz,toEye.xz)));
    float2 right=float2(front.y,-front.x);
    v.sun=float4(dot(f.sun.xz,right),f.sun.y,dot(f.sun.xz,front),f.season.x);
    v.uv=q;
    v.pos=float4(0,0,-1,1);
    if(ix==0u){
        // Reflected light over the table and apron.
        center.xz+=q*scale*28.f;
        center.y+=.61f;
        v.param=float4(2.f,t,heating,0.f);
    }else if(ix>192u && ix<=208u) {
        // Sixteen planes span the volume from the far to the near side.
        // Perspective, terrain, gantry and rocket all use scene depth.
        const float z=(float(ix-193u)+.5f)/8.f-1.f;
        const float down=(q.y*.5f+.5f)*min(92.f*ignite,h-.18f);
        const float span=6.6f+down*.214f;
        const float2 radial=(q.x*right+z*front)*span;
        center=engine+float3(radial.x,-down,radial.y)*scale;
        v.local=float4(radial,down,span);
        v.param=float4(1.f,t,ignite,h);
    }else{
        const bool nearBank=ix>208u;
        const uint j=nearBank?ix-209u:ix-1u;
        const float2 k=float2(float(j),13.23f);
        const float4 r=float4(seed2(k+.39f),seed2(k+5.826f),seed2(k+17.68f),seed2(k+9.2f));
        const float start=.011f+r.x*.319f;
        const float age=(t-start)/(.42f+.22f*r.z);
        if(age<=0.f || age>=1.f)return v;
        const float a=float(j)*2.399963f;
        const float2 axis=float2(cos(a),sin(a));
        const float ramp=sqrt(age);
        float run=(15.f+47.f*r.y)*ramp;
        float loft=age*(3.f+22.f*r.w)+3.f*ramp;
        const bool dense=(j%4u)!=0u;
        if(!dense){run*=.36f;loft*=1.32f;}
        const float span=(3.1f+ramp*13.f)*(.69f+.76f*r.z);
        const float2 wind=f.windSnow.xy*age*age*9.f;
        center.xz+=scale*(axis*run+wind);
        center.y+=scale*(loft+span*.09f);
        const float2 d=(center.xz-base.xz)/scale;
        if((dot(d,front)>0.f)!=nearBank)return v;
        const float alpha=smoothstep(0.f,.063f,age)*(1.f-smoothstep(.38f,1.f,age));
        v.param=float4(0,t,alpha,age);
        v.local=float4(17.f*r.y,(loft+span*.1f)/span,heating*exp(-run*.051f),r.w);
        float4 c=f.vp*float4(center,1);
        if(c.w<=.2f)return v;
        float focal=length(float3(f.vp[0].y,f.vp[1].y,f.vp[2].y));
        c.xy+=focal*scale*span*q*float2(1.27f*f.size.y/f.size.x,1.f);
        c.xy+=2.f*c.w*f.size.zw*float2(1,-1)/f.size.xy;
        v.pos=c;
        return v;
    }
    v.pos=f.vp*float4(center,1);
    v.pos.xy+=2.f*v.pos.w*f.size.zw*float2(1,-1)/f.size.xy;
    return v;
}
fragment half4 exhaustScatter(LaunchSample v [[stage_in]]) {
    const float t=v.param.y,a=v.param.z;
    if(v.param.x>1.5f){
        float reach=1.f-smoothstep(.13f,1.f,length(v.uv));
        return half4(half3(float3(2.7f,.93f,.24f)*a*reach*reach),0.h);
    }
    if(v.param.x>.5f){
        const float y=v.local.z;
        const float s=y/92.f;
        const float2 p=v.local.xy;
        const float sweep=y-770.f*t;
        float n0=fb(p*.18f+float2(sweep*.065f,t*25.f));
        float n1=fb(p*.42f+float2(n0*2.1f,sweep*.121f));
        float n2=fb(p*.972f+n1+float2(.067f,.217f)*sweep);
        float swirl=.57f*n0+.28f*n1+.15f*n2-.5f;
        float2 shift=(float2(n0,n1)-.5f)*(.88f+s*7.6f);
        float r=length(p+shift);
        float width=2.84f+y*.068f+swirl*(1.68f+y*.15f);
        // Resolve the separate bright streams close to the skirt, then
        // let them overlap and mix into a single unsteady column.
        float join=smoothstep(1.8f,13.5f,y);
        float az=atan2(p.y,p.x+.00001f);
        float spread=.22f+.036f*y;
        float ring=length(float2(r-2.21f-y*.015f,sin(7.f*az)*.87f));
        float inside=length(float2(r-1.16f,sin(4.f*az)*.75f));
        float jets=exp(-powr(min(r,min(ring,inside))/spread,2.f));
        float streak=fb(float2(az*9.f+.41f*n1,sweep*.082f));
        float threads=.68f+.64f*streak;
        float temperature=1.f-s+.47f*swirl;
        float radius=r/max(.35f,width);
        float shock=.86f+.14f*cos(y*(1.8f-.019f*min(y,38.f))+2.1f*n0);
        float hot=1.f-smoothstep(.24f,1.09f,radius);
        float flame=(1.f-smoothstep(.41f,1.41f,radius))*(1.f-smoothstep(.13f,.95f,s-.58f*swirl));
        float3 rgb=mix(float3(2.11f,.195f,.034f),float3(5.58f,2.78f,1.27f),
                       smoothstep(.28f,.92f,temperature)*hot);
        rgb=mix(rgb,float3(1.36f,.71f,1.46f),1.f-smoothstep(2.f,19.f,y));
        float edge=exp(-radius*radius*.61f)*(1.f-smoothstep(.29f,.98f,s));
        float taper=1.f-smoothstep(.74f,1.f,s);
        float fuel=mix(.077f*flame+.70f*jets,(.045f+.44f*n2)*flame*threads,join);
        float density=a*taper*fuel;
        float3 emission=rgb*shock*density+float3(.035f,.008f,.005f)*edge*a;
        emission+=a*float3(.78f,.57f,1.18f)*jets*(1.f-join);
        float opacity=density*.48f;
        return half4(half3(emission),half(opacity));
    }
    const float2 q=v.uv;
    float rr=dot(q,q);
    if(rr>=1.f)discard_fragment();
    float age=v.param.w,seed=v.local.x;
    float2 uv=q*float2(2.4f,1.94f)+seed+float2(.25f*age,-1.56f*age);
    float n=fb(uv*1.21f);
    float b=fb(uv*2.6f+n*1.94f);
    float w=.52f*n+.282f*b+.137f*fb(uv*7.3f+b*2.2f)+.061f*fb(uv*16.f+b);
    float a0=smoothstep(.01f,.83f,1.f-rr+(w-.5f)*1.6f)*(1.f-smoothstep(.61f,1.f,rr));
    float alpha=a*a0*(.43f+.29f*v.local.w)*smoothstep(-.09f,.19f,q.y+v.local.y);
    float3 normal=normalize(float3(q+float2(n,b)-.5f,sqrt(1.f-rr)));
    float light=.34f+.28f*dot(normal,v.sun.xyz)+.30f*q.y+.89f*(w-.5f)+.22f*(v.local.w-.5f);
    float3 color=mix(float3(.064f,.067f,.072f),float3(.96f,.94f,.90f),saturate(light));
    color*=.1f+.9f*v.sun.w;
    color+=float3(1.84f,.48f,.085f)*v.local.z*v.local.z*(.38f+.67f*w);
    return half4(half3(color*alpha),half(alpha));
}

struct BlazeEmitter {float4 base,spray,behaviour;};
struct Ember {
    float4 pos [[position]];
    float2 uv;
    float4 shape [[flat]];
    half4 light [[flat]];
};
inline float3 jetPosition(float3 p,float3 q,float t,float arch) {
    return mix(p,q,t)+float3(0,4.f*t*(1.f-t)*arch,0);
}
vertex Ember fireSprite(constant Frame& f [[buffer(0)]],device const BlazeEmitter* sites [[buffer(1)]],
                        uint id [[vertex_id]],uint ix [[instance_id]]) {
    Ember v={};
    const uint batch=ix/168u,k=ix%168u;
    const BlazeEmitter s=sites[batch];
    const float t=f.eyeTime.w;
    const float2 dist=float2(float(k),float(batch)+s.base.w*4.136f);
    const float4 rng=float4(seed2(dist+.615f),seed2(dist+2.753f),seed2(dist+34.89f),seed2(dist+19.962f));
    const float2 uv=float2(id&1u,id>>1u)*2.f-1.f;
    const float angle=rng.x*6.2831853f;
    const float2 shell=float2(cos(angle),sin(angle));
    float3 p=s.base.xyz,end=p;
    float3 rgb=1;
    float2 radial=1;
    float alpha=1;
    float seed=rng.x*8.f;
    float mode=0,age=0;
    if(s.base.w==0.f) {
        float scale=s.spray.x;
        float heat=s.spray.y;
        float strength=.243f+heat*.84f;
        float footprint=scale*(.34f+.77f*heat);
        float breath=t*(.72f+.47f*rng.y)+s.spray.w;
        if(k<52u) {
            // Smoke billows accelerate out of the hot column, expand and
            // follow the wind. A diminishing cool plume outlives the flame.
            mode=1;
            age=fract((t*(.102f+.062f*rng.z))+rng.w);
            float turbulence=sin(6.f*age+seed+t*.28f);
            p.xz+=shell*footprint*(.43f+age*1.72f)*sqrt(rng.z);
            p.xz+=f.windSnow.xy*(age*age*4.f+.07f)*(.22f+.06f*scale);
            p.y+=scale*(age*(2.7f+5.2f*strength)+.49f*heat);
            p.xz+=float2(turbulence,cos(7.32f*age+seed))*scale*age*.48f;
            radial=scale*(.36f+.168f*rng.y+age*.97f)*float2(1.1f,1);
            float shade=.037f+.085f*rng.y+.27f*age+.26f*(1.f-s.spray.z);
            rgb=float3(.955f,.957f,.949f)*shade*mix(.21f,1.f,f.season.x);
            rgb+=float3(.42f,.073f,.017f)*heat*(1.f-smoothstep(.0f,.34f,age));
            alpha=.535f*smoothstep(0.f,.129f,age)*(1.f-smoothstep(.56f,1.f,age))*s.spray.z;
        }else {
            age=fract(breath+rng.z);
            bool spark=k>145u;
            mode=spark?3:2;
            p.xz+=shell*footprint*sqrt(rng.z)*.95f;
            float lift=scale*strength*(spark?4.3f:1.67f)*(.56f+.77f*rng.x);
            p.y+=age*lift;
            p.xz+=f.windSnow.xy*age*age*scale*(spark?.078f:.017f);
            p.xz+=float2(sin(t*6.91f+seed),cos(t*4.49f+seed))*age*scale*.099f;
            radial=scale*(spark?float2(.0065f,.023f):float2(.32f,.51f)*strength*(1.34f-.89f*age))*(.698f+.622f*rng.z);
            alpha=saturate(heat*5.f)*smoothstep(.0f,.122f,age)*(1.f-smoothstep(.425f,1.f,age));
            rgb=float3(5.94f,1.52f,.108f);
        }
    }else{
        const uint kind=uint(s.base.w);
        const bool tanker=kind==3u || kind==4u;
        const bool drone=kind==5u;
        const bool spray=k>=117u;
        mode=4;
        float r=s.spray.w;
        float3 target=s.spray.xyz;
        float duration=tanker?sqrt(max(1.f,p.y-target.y)*.20387f):clamp(distance(target,p)/29.f,.3f,1.78f);
        float u=fract(s.behaviour.z/duration+(float(k)+rng.w)/117.f);
        float flow=clamp(s.behaviour.y*.51f,.17f,1.f);
        float3 mist=float3(shell.x,rng.y-.46f,shell.y);
        float3 source=p;
        if(spray){
            float plume=tanker?4.2f:drone?.75f:1.34f;
            p=target+float3(shell.x,.76f*(1.f-u),shell.y)*(u*plume*(.66f+rng.z));
            p.xz+=f.windSnow.xy*u*.093f;
            radial=(.193f+u*.63f)*plume;
            alpha=(1.f-u)*.26f*flow;mode=1;
        }else{
            if(tanker)u=.18f*u+.82f*u*u;
            float arc=s.behaviour.x;
            float3 shift=mist*r*sqrt(rng.y)*(.166f+u*u*(tanker?3.67f:drone?4.72f:2.07f));
            float3 wind=float3(f.windSnow.x,0,f.windSnow.y)*(tanker?.29f:.029f)*u*u;
            p=jetPosition(source,target,u,arc)+shift+wind;
            end=jetPosition(source,target,u+(tanker?.064f:drone?.042f:.032f),arc)+shift+wind;
            radial=float2(r*(tanker?.223f:drone?.315f:.615f)*(.592f+.65f*rng.y+u*.262f));
            alpha=(tanker?.297f:drone?.53f:.66f)*(1.f-.448f*u)*flow;
        }
        rgb=float3(.59f,.755f,.866f)*(.68f+.51f*rng.z)*(.57f+.43f*f.season.x);
    }
    float4 q=f.vp*float4(p,1);
    if(q.w<.21f || alpha<.001f) {v.pos=float4(0,0,-1,1);return v;}
    float2 axis=float2(0,1);
    float focal=length(float3(f.vp[0].y,f.vp[1].y,f.vp[2].y));
    if(mode==4) {
        float4 a=f.vp*float4(end,1);
        float2 d=(a.xy/max(.1f,a.w)-q.xy/q.w)*float2(f.size.x/f.size.y,1.f);
        if(dot(d,d)>.0000001f)axis=normalize(d);
        radial.y+=length(d)*q.w/focal;
    }
    float2 offset=axis*uv.y*radial.y+float2(axis.y,-axis.x)*uv.x*radial.x;
    v.pos=q;
    v.pos.xy+=focal*offset*float2(f.size.y/f.size.x,1)+2.f*q.w*f.size.zw*float2(1,-1)/f.size.xy;
    v.uv=uv;
    v.shape=float4(mode,age,seed,t);
    v.light=half4(half3(rgb),half(alpha));
    return v;
}
fragment half4 fireScatter(Ember v [[stage_in]]){
    float2 uv=v.uv;
    const float mode=v.shape.x,age=v.shape.y,seed=v.shape.z,t=v.shape.w;
    float radial=dot(uv,uv);
    float alpha=float(v.light.a);
    float3 rgb=float3(v.light.rgb);
    if(mode<2.5f) {
        bool flame=mode>1.5f;
        float2 air=uv*(flame?float2(1.793f,1.36f):float2(1.392f))+float2(seed,seed*1.23f-t*(flame?1.45f:.244f));
        float n=fb(air);
        n=.51f*n+.298f*fb(air*2.31f+n*1.44f)+.192f*fb(air*4.856f+n*.71f);
        if(flame){
            radial+=uv.x*uv.x*smoothstep(-.69f,.72f,uv.y)*1.227f;
            float center=saturate(1.f-radial*.55f-age*.78f-uv.y*.22f+(n-.5f)*.698f);
            rgb=mix(float3(1.457f,.049f,.001f),float3(5.74f,1.421f,.035f),smoothstep(.28f,.82f,center));
            rgb+=float3(1.25f,2.3f,.741f)*smoothstep(.71f,1.f,center);
            alpha*=smoothstep(.044f,.663f,(1.f-radial)*.91f+n-.53f)*.667f;
        }else{
            float fuel=smoothstep(.06f,1.06f,1.f-radial+.924f*(n-.5f));
            rgb*=.55f+.766f*n+.183f*uv.y;
            alpha*=fuel;
        }
    }else if(mode>3.5f) {
        float crack=fb(uv*float2(3.4f,7.41f)+seed+float2(0,-t*27.f));
        rgb*=.62f+.61f*crack;
        alpha*=saturate(1-radial)*smoothstep(.13f,.76f,crack);
    }else alpha*=saturate(1-radial);
    return safeRGBA(rgb*alpha,alpha);
}
