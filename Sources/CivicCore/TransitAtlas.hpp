#pragma once
#include <queue>
#include <cstdio>
#include <cstdlib>
#include "RouteColumns.hpp"
#include "WalkLabels.hpp"

// Destination-rooted distance fields are shared by everyone whose trip ends in the
// same block. Costs are integer half-seconds, never straight-line reachability.
namespace mobility {
using Item=std::pair<int,int>;
// Bound intermediate spatial bins, half-second costs and integer conversions.
inline bool coordinate(float v){return std::abs(v)<=1000000.f;}
inline bool duration(float v){return v>=0 && v<=1000000.f;}
inline bool validLane(const FelLaneState& l){
    return coordinate(l.x) && coordinate(l.z) && duration(l.seconds) && duration(l.length)
        && l.toll>=0 && l.toll<=1000000 && l.capacity>=0;
}
inline bool validConnection(const FelConnection& c){
    return duration(c.seconds) && duration(c.distance) && std::isfinite(c.green);
}
struct Label {
    int state, seconds, arc;
};
struct Kernel {
    struct Result {
        int cost=None,start=-1;
    };
    std::vector<FelLaneState> lane;
    struct Arc {int from,to,seconds,link;};
    struct ReverseLabel {int state,seconds;};
    std::vector<Arc> construction;
    Neighbors<ReverseLabel> reverse;
    Neighbors<Label> next;
    std::vector<std::vector<int>> portals;
    std::vector<int> runZone;
    std::vector<int> components;
    std::vector<RouteColumn> metric;
    WalkLabels hub;
    size_t compressedBytes=0;
    std::vector<int> targets;
    std::vector<int> row;
    std::vector<int> nearest;
    std::vector<int> requested;
    bool foot=false;
    size_t capacity=0;
    size_t footprint()const{
        size_t bytes=hub.bytes()+compressedBytes+metric.capacity()*sizeof(RouteColumn)+lane.capacity()*sizeof(FelLaneState);
        bytes+=reverse.bytes()+next.bytes()+portals.capacity()*sizeof(std::vector<int>);
        for(const auto& v:portals)bytes+=v.capacity()*sizeof(int);
        bytes+=sizeof(int)*(runZone.capacity()+components.capacity()+targets.capacity()+row.capacity()+nearest.capacity()+requested.capacity());
        return bytes;
    }
    static bool closed(const FelStream *flow,const FelLaneState &lane,uint32_t fuel=0) {
        return flow && (!flow[lane.run].open || (flow[lane.run].fuelMask & fuel) || (flow[lane.run].blocked & (UINT64_C(1)<<(unsigned(lane.lane)&63u))));
    }
    int key(int run,int passing)const{return foot?run*2+(passing>0):run;}
    void reset(int runs,bool walking) {
        foot=walking;
        const int slots=runs*(walking?2:1);
        row.assign(slots,-1);portals.resize(slots);nearest.assign(slots,-1);requested.resize(slots);
    }
    int append(FelLaneState state){
        const int i=int(lane.size());lane.push_back(state);
        if(state.access!=2)portals[key(state.run,state.side)].push_back(i);
        return i;
    }
    void connect(int a,int b,int link,const FelConnection& data){
        if(a<0 || b<0)return;
        const float duration=data.seconds+(foot?0:lane[a].seconds)+
            (foot?0:(lane[a].road==lane[b].road?0:float(lane[b].toll)*1.42f));
        const int time=std::clamp(int(duration*2+.5f),1,65520);
        construction.push_back({a,b,time,link});
    }
    void setLimit(int64_t bytes){
        capacity=std::min<size_t>(portals.size(),size_t(bytes)/std::max<size_t>(2,lane.size()*sizeof(uint16_t)));
        next.install(lane.size(),construction,[](const Arc& e){return e.from;},
                     [](const Arc& e){return Label{e.to,e.seconds,e.link};});
        reverse.install(lane.size(),construction,[](const Arc& e){return e.to;},
                        [](const Arc& e){return ReverseLabel{e.from,e.seconds};});
        std::vector<Arc>().swap(construction);
        lane.shrink_to_fit();
        if(foot){
            components.assign(lane.size(),-1);
            std::vector<int> work;
            for(size_t k=0;k<lane.size();k++)if(components[k]==-1){
                work.clear();work.push_back(int(k));components[k]=int(k);
                while(!work.empty()){
                    int n=work.back();work.pop_back();
                    for(const auto& a:next[n])if(components[a.state]==-1){
                        components[a.state]=int(k);work.push_back(a.state);
                    }
                }
            }
        }
    }
    int chooseKey(int run,int side)const{
        if(run<0)return -1;
        int v=key(run,side);
        if(unsigned(v)>=portals.size())return -1;
        if(portals[v].empty() && foot)v^=1;
        return portals[v].empty()?-1:v;
    }
    void mark(int run,int side) {
        const int field=chooseKey(run,side);
        if(field>=0 && requested[field]<INT_MAX)++requested[field];
    }
    std::vector<uint16_t> reverseCosts(int target)const{
        std::vector<uint16_t> out(lane.size(),None);
        // Dial buckets over integral half-seconds, with a binary overflow heap
        // only for unusually long or high-toll connections.
        struct Local {
            std::array<std::vector<Item>,256> bins;
            std::priority_queue<Item,std::vector<Item>,std::greater<Item>> far;
        };
        thread_local Local space;
        // A failed push can strand lane IDs in this worker's buckets.
        // A subsequent query may belong to a much smaller network.
        struct ResetOnFailure {
            Local& scratch;
            bool complete=false;
            ~ResetOnFailure(){
                if(!complete){
                    for(auto& bin:scratch.bins)bin.clear();
                    while(!scratch.far.empty())scratch.far.pop();
                }
            }
        } reset{space};
        int active=0,now=0;
        auto put=[&](int t,int k) {
            if(t>=out[k] || t>=None)return;
            out[k]=uint16_t(t);
            if(t-now<256){space.bins[t&255].push_back({t,k});++active;}
            else space.far.push({t,k});
        };
        for(int k:portals[target])put(0,k);
        while(active || !space.far.empty()) {
            if(!active && !space.far.empty())now=std::max(now,space.far.top().first);
            while(!space.far.empty() && space.far.top().first<=now){
                auto z=space.far.top();space.far.pop();
                if(out[z.second]==z.first){space.bins[now&255].push_back(z);++active;}
            }
            auto& work=space.bins[now&255];
            while(!work.empty()){
                auto item=work.back();work.pop_back();--active;
                if(out[item.second]!=item.first)continue;
                for(const auto &edge:reverse[item.second])put(item.first+edge.seconds,edge.state);
            }
            ++now;
        }
        reset.complete=true;
        return out;
    }
    void expand(int target,int position){
        auto out=reverseCosts(target);
        metric[position].encode(out);
    }
    void prepare(){
        if(lane.empty() || hub)return;
        std::vector<int> pending;
        for(int dest=0;dest<int(portals.size());dest++)if(row[dest]<0 && requested[dest]>0)pending.push_back(dest);
        if(pending.empty() || targets.size()>=capacity)return;
        if(targets.size()+pending.size()>capacity){
            // Reserve the most in-demand exact columns first. Sparse maps fall back
            // to the bidirectional per-query search below and never get a fake link.
            std::stable_sort(pending.begin(),pending.end(),[&](int a,int b){return requested[a]>requested[b];});
            pending.resize(capacity-targets.size());
        }
        // Do not expose an index until every worker has encoded its column.
        // A retry can overwrite unused slots after an allocation failure.
        const size_t start=targets.size();
        targets.reserve(start+pending.size());
        metric.resize(start+pending.size());
        struct Job { Kernel* kernel;const int* keys;size_t start; };
        Job job={this,pending.data(),start};
        parallelApply(pending.size(),&job,[](void *p,size_t k){
            auto& task=*static_cast<Job*>(p);
            task.kernel->expand(task.keys[k],int(task.start+k));
        });
        for(int key:pending){
            row[key]=int(targets.size());
            compressedBytes+=metric[targets.size()].bytes();
            targets.push_back(key);
        }
    }
    RouteColumn::View column(int target)const{
        return target<0 || row[target]<0 ? RouteColumn::View{}:metric[row[target]].view();
    }
    // Bounded deterministic sparse fallback for huge maps or a temporary closure.
    Result path(int source,int target,const FelStream *stream,std::vector<int>* via,uint32_t fuel=0)const{
        if(source<0 || target<0)return {};
        struct Node {int state;int previous;int cost;};
        // A reused dense index for normal city graphs avoids tens of
        // thousands of tiny hash allocations per uncached or blocked trip.
        // Reset only touched entries. Large regional graphs stay sparse.
        struct Workspace {
            std::vector<Node> nodes;
            std::vector<uint64_t> heap;
            std::vector<int> index;
            std::vector<int> touched;
            std::unordered_map<int,int> large;
        };
        thread_local Workspace w;
        auto& records=w.nodes;auto& q=w.heap;
        records.clear();q.clear();
        const bool dense=lane.size()<=131072;
        if(!dense)w.large.clear();
        for(int v:w.touched)w.index[v]=-1;
        w.touched.clear();
        if(dense && lane.size()>w.index.size())w.index.resize(lane.size(),-1);
        auto admit=[&](int k,int previous,int cost,int){
            if(closed(stream,lane[k],fuel))return;
            int& prev=dense?w.index[k]:w.large.try_emplace(k,-1).first->second;
            if(prev>=0 && records[prev].cost<=cost)return;
            if(dense && prev<0)w.touched.push_back(k);
            prev=int(records.size());
            const uint64_t item=(uint64_t(uint32_t(cost))<<32)|uint32_t(prev);
            size_t pos=q.size();
            q.push_back(item);
            while(pos>0){
                const size_t par=(pos-1)>>2;
                if(q[par]<=item)break;
                q[pos]=q[par];pos=par;
            }
            q[pos]=item;
            records.push_back({k,previous,cost});
        };
        for(int k:portals[source])admit(k,-1,0,-1);
        while(!q.empty() && records.size()<65536){
            const uint64_t top=q[0];
            const uint64_t last=q.back();
            q.pop_back();
            const size_t sz=q.size();
            if(sz){
                size_t pos=0;
                while(true){
                    const size_t c=(pos<<2)+1;
                    if(c>=sz)break;
                    size_t best=c;uint64_t bestVal=q[c];
                    const size_t lim=std::min(c+4,sz);
                    for(size_t j=c+1;j<lim;++j){
                        if(q[j]<bestVal){bestVal=q[j];best=j;}
                    }
                    if(last<=bestVal)break;
                    q[pos]=bestVal;pos=best;
                }
                q[pos]=last;
            }
            const int distance=int(top>>32);
            const int index=int(uint32_t(top));
            const auto v=records[index];
            if((dense?w.index[v.state]:w.large[v.state])!=index)continue;
            if(lane[v.state].access!=2 && key(lane[v.state].run,lane[v.state].side)==target){
                int begin=v.state;
                for(int j=index;j>=0;j=records[j].previous){
                    begin=records[j].state;
                    if(via)via->push_back(begin);
                }
                if(via)std::reverse(via->begin(),via->end());
                return {distance,begin};
            }
            for(const auto& e:next[v.state])admit(e.state,index,distance+e.seconds,e.arc);
        }
        return {};
    }
    Result distance(int source,int target)const{
        if(source<0 || target<0)return {};
        if(hub)return {hub.distance(source,target),-1};
        const auto dist=column(target);
        if(!dist)return path(source,target,nullptr,nullptr);
        Result r;
        for(int k:portals[source]){
            int cost=dist[k];
            if(cost<r.cost)r={cost,k};
        }
        return r;
    }
};
struct StopAccess {
    int stop;
    float walk;
};
struct Leg {
    int a=-1,b=-1;
    int64_t start=0;
    float wait=0,spent=0;
};
struct Trip {
    int on=-1,off=-1,change=-1,end=-1;
    float seconds=0,score=1e9f;
    int fare=0,secondFare=0;
    Leg first,second;
};
struct SearchParking {
    int site=-1,stall=-1;
    float walk=0;
    int price=0,scans=0;
    float circling=0;
};
struct Reservation {
    float ready=0;
    int next=0;
    std::vector<float> spaces;
};
struct PathUse {
    std::vector<int> states,turns;
    int fare=0,meters=0,layer=0;
    float time=0;
    void clear(){states.clear();turns.clear();fare=meters=0;time=0;}
};
struct VisitPrep {
    int actorIdx,from,to;
    uint16_t foot,pedal;
};
struct ScheduleMap {
    std::vector<uint64_t> keys;
    std::vector<int32_t> vals;
    std::vector<uint32_t> touched;
    size_t mask=0,count=0;
    static uint64_t mix(uint64_t x) noexcept {
        x^=x>>33;x*=0xff51afd7ed558ccdULL;x^=x>>33;x*=0xc4ceb9fe1a85ec53ULL;return x^(x>>33);
    }
    void ensure(size_t cap) {
        if(cap<=keys.size())return;
        size_t n=1024;
        while(n<cap)n<<=1;
        std::vector<uint64_t> nk(n);
        std::vector<int32_t> nv(n,-1);
        const size_t nm=n-1;
        touched.clear();
        for(size_t i=0;i<keys.size();i++)if(vals[i]>=0){
            size_t s=size_t(mix(keys[i]))&nm;
            while(nv[s]>=0)s=(s+1)&nm;
            nk[s]=keys[i];nv[s]=vals[i];
            touched.push_back(uint32_t(s));
        }
        keys.swap(nk);vals.swap(nv);mask=nm;
    }
    void clear() {
        if(touched.size()*4<vals.size()){
            for(uint32_t s:touched)vals[s]=-1;
        }else{
            std::fill(vals.begin(),vals.end(),-1);
        }
        touched.clear();count=0;
    }
    int find(uint64_t k) const noexcept {
        if(vals.empty())return -1;
        size_t s=size_t(mix(k))&mask;
        while(vals[s]>=0){
            if(keys[s]==k)return vals[s];
            s=(s+1)&mask;
        }
        return -1;
    }
    std::pair<int,bool> emplace(uint64_t k,int v) {
        if(vals.empty() || (count+1)*10>=vals.size()*6)ensure(std::max<size_t>(1024,vals.size()*2));
        size_t s=size_t(mix(k))&mask;
        while(vals[s]>=0){
            if(keys[s]==k)return {vals[s],false};
            s=(s+1)&mask;
        }
        keys[s]=k;vals[s]=int32_t(v);touched.push_back(uint32_t(s));++count;
        return {v,true};
    }
    size_t bytes() const noexcept {
        return keys.capacity()*8+vals.capacity()*4+touched.capacity()*4;
    }
};
struct FullMaskMap {
    std::vector<uint64_t> keys;
    std::vector<uint64_t> masks;
    std::vector<uint32_t> touched;
    size_t mask=0,count=0;
    void ensure(size_t cap) {
        if(cap<=keys.size())return;
        size_t n=256;
        while(n<cap)n<<=1;
        std::vector<uint64_t> nk(n),nm(n,0);
        const size_t nmask=n-1;
        touched.clear();
        for(size_t i=0;i<keys.size();i++)if(masks[i]){
            size_t s=size_t(ScheduleMap::mix(keys[i]))&nmask;
            while(nm[s])s=(s+1)&nmask;
            nk[s]=keys[i];nm[s]=masks[i];
            touched.push_back(uint32_t(s));
        }
        keys.swap(nk);masks.swap(nm);mask=nmask;
    }
    void clear() {
        if(touched.size()*4<masks.size()){
            for(uint32_t s:touched)masks[s]=0;
        }else{
            std::fill(masks.begin(),masks.end(),0);
        }
        touched.clear();count=0;
    }
    uint64_t find(uint64_t k) const noexcept {
        if(masks.empty())return 0;
        size_t s=size_t(ScheduleMap::mix(k))&mask;
        while(masks[s]){
            if(keys[s]==k)return masks[s];
            s=(s+1)&mask;
        }
        return 0;
    }
    void orBit(uint64_t k,uint64_t bit) {
        if(masks.empty() || (count+1)*10>=masks.size()*6)ensure(std::max<size_t>(256,masks.size()*2));
        size_t s=size_t(ScheduleMap::mix(k))&mask;
        while(masks[s]){
            if(keys[s]==k){masks[s]|=bit;return;}
            s=(s+1)&mask;
        }
        keys[s]=k;masks[s]=bit;touched.push_back(uint32_t(s));++count;
    }
    size_t bytes() const noexcept {
        return keys.capacity()*8+masks.capacity()*8+touched.capacity()*4;
    }
};
}
struct FelAtlas {
    mobility::Kernel car,walk,electricCycle,pedal,motorcycle;
    bool installed[5]={};
    std::vector<FelLaneState> physical;
    std::array<std::vector<int>,5> locationMap;
    mobility::Kernel& layer(int kind){
        switch(kind){case 1:return walk;case 2:return electricCycle;case 3:return pedal;case 4:return motorcycle;default:return car;}
    }
    int runs=0;
    std::vector<FelConnection> turns;
    std::vector<int> location;
    std::vector<int> signs;
    std::vector<std::vector<int>> search;
    std::vector<std::vector<mobility::StopAccess>> catchment;
    std::vector<float> rides;
    std::unordered_map<uint64_t,std::vector<mobility::Item>> interchanges;
    std::vector<int> ready;
    std::vector<int> group;
    std::vector<int> spaces;
    std::vector<int> cursors;
    std::vector<int> tickets;
    std::vector<FelCall> calls;
    std::vector<FelRadioTrip> phoneTrips;
    mobility::ScheduleMap schedule;
    mobility::FullMaskMap fullTrainMasks;
    std::vector<int> stopLineIdx;
    std::vector<uint8_t> lineContiguous;
    std::vector<uint8_t> lineHasFull;
    std::vector<uint32_t> interchangeOffsets;
    std::vector<mobility::Item> interchangeData;
    int numLines=0;
    bool anyFull=false;
    int minStopFare=0;
    size_t totalBudget=0;
    std::vector<int> links;
    std::vector<int> cap;
    std::vector<int> serial;
    std::vector<int> first;
    std::vector<int> headroom;
    std::vector<int> driverPos;
    std::vector<mobility::VisitPrep> visitPrep;
    std::vector<mobility::Reservation> roads;
    std::vector<double> pressures;
    uint64_t stamp=0;
    int nstops=0;
    size_t stored=0;
    size_t bytes()const{
        size_t total=car.footprint()+walk.footprint()+electricCycle.footprint()+pedal.footprint()+motorcycle.footprint()+turns.capacity()*sizeof(FelConnection);
        total+=physical.capacity()*sizeof(FelLaneState);
        for(auto &v:locationMap)total+=v.capacity()*sizeof(int);
        for(auto& v:search)total+=v.capacity()*4;
        for(auto& v:catchment)total+=v.capacity()*sizeof(mobility::StopAccess);
        for(auto& v:roads)total+=v.spaces.capacity()*sizeof(float);
        return total+phoneTrips.capacity()*sizeof(FelRadioTrip)+calls.capacity()*sizeof(FelCall)+schedule.bytes()+fullTrainMasks.bytes()+interchangeOffsets.capacity()*4+interchangeData.capacity()*sizeof(mobility::Item)+spaces.capacity()*4+rides.capacity()*sizeof(float)+cap.capacity()*4;
    }
    void install(const FelLaneState *lanes,int n,const FelConnection *arc,int m,int64_t limit) {
        totalBudget=limit>0 ? size_t(limit) : 0;
        for(int i=0;i<n;i++)installed[lanes[i].kind]=true;
        installed[0]=installed[1]=true;
        for(int kind=0;kind<5;kind++)if(installed[kind])layer(kind).reset(runs,kind==1);
        std::vector<int> index(n,-1);
        // Co-located vehicles see one physical queue even when their legal
        // turn graphs differ. A protected cycle track has its own queue.
        std::unordered_map<int,int> position;
        for(int i=0;i<n;i++){
            auto &k=lanes[i];
            if(!k.access)continue;
            index[i]=layer(k.kind).append(k);
            if(k.kind!=1){
                auto entry=position.emplace(k.lane,int(physical.size()));
                if(entry.second)physical.push_back(k);
                locationMap[k.kind].push_back(entry.first->second);
            }
        }
        for(int j=0;j<m;j++) {
            const auto &e=arc[j];
            if(index[e.from]<0 || index[e.to]<0)continue;
            auto &part=layer(lanes[e.from].kind);
            part.connect(index[e.from],index[e.to],int(turns.size()),e);
            if(lanes[e.from].kind!=1)turns.push_back(e);
        }
        // The tide of new users must not increase the cache budget.
        for(int kind=2;kind<=4;kind++)if(installed[kind]){
            auto &route=layer(kind);
            int64_t size=std::min<int64_t>(int64_t(route.portals.size())*route.lane.size()*2,limit/8);
            route.setLimit(size);limit-=size;
        }
        int64_t need=int64_t(car.portals.size())*car.lane.size()*2;
        int64_t available=std::min<int64_t>(need,limit*48/100);
        car.setLimit(available);walk.setLimit(limit-available);
        if(walk.lane.size()>=128 && walk.hub.install(walk,size_t(limit/3))) {
            const auto free=std::max<int64_t>(0,limit-int64_t(walk.hub.bytes()));
            car.capacity=std::min<size_t>(car.portals.size(),size_t(free)/std::max<size_t>(2,car.lane.size()*2));
        }
        roads.resize(physical.size());
        for(size_t i=0;i<physical.size();i++){
            auto& reservation=roads[i];
            int stock=std::clamp(int(physical[i].length/(physical[i].kind==2 || physical[i].kind==3 ? 2.8f:6.0f)),1,1200);
            reservation.spaces.resize(stock,0);
        }
    }
};
extern "C" FelAtlas *fel_atlas_create(const FelLaneState *lanes,int32_t n,const FelConnection *turns,
                                       int32_t m,int32_t runs,int64_t limit)  try {
    if(n<0 || n>1500000 || m<0 || m>5000000 || (n && !lanes) || (m && !turns) || runs<0 || runs>400000 || limit<0 || limit>600000000)return nullptr;
    for(int j=0;j<n;j++)if(unsigned(lanes[j].run)>=unsigned(runs) || unsigned(lanes[j].kind)>=5 || !mobility::validLane(lanes[j]))return nullptr;
    for(int j=0;j<m;j++)if(!mobility::validConnection(turns[j]) || unsigned(turns[j].to)>=unsigned(n) || unsigned(turns[j].from)>=unsigned(n) || lanes[turns[j].to].kind!=lanes[turns[j].from].kind)return nullptr;
    auto a=std::make_unique<FelAtlas>();a->runs=runs;a->install(lanes,n,turns,m,limit);
    return a.release();
} catch(const std::bad_alloc&) { return nullptr; }
extern "C" void fel_atlas_destroy(FelAtlas *a){delete a;}
extern "C" int64_t fel_atlas_resident(const FelAtlas *a){return a?int64_t(a->bytes()):0;}
extern "C" int32_t fel_atlas_cost(FelAtlas *atlas,int32_t kind,int32_t source,int32_t target) try {
    if(!atlas || unsigned(source)>=unsigned(atlas->runs) || unsigned(target)>=unsigned(atlas->runs))return -1;
    if(unsigned(kind)>=5 || !atlas->installed[kind])return -1;
    auto &k=atlas->layer(kind);
    int result=k.distance(k.chooseKey(source,1),k.chooseKey(target,1)).cost;
    return result>=mobility::None?-1:(result+1)/2;
} catch(const std::bad_alloc&) {return -1;}
namespace mobility {
inline int tile(float x,float y){
    return int(std::floor(x/112.f))+int(std::floor(y/112.f))*1024;
}
inline uint64_t pairKey(int a,int b){return (uint64_t(uint32_t(a))<<32)|uint32_t(b);}
inline float euclidean(float x,float y,float x1,float y1){
    return std::sqrt((x-x1)*(x-x1)+(y-y1)*(y-y1));
}
}
extern "C" int32_t fel_atlas_prepare(FelAtlas *atlas,const FelDoor *sites,int32_t n,const FelStop *stops,int32_t m,const FelPortal *doors,int32_t doorCount)  try {
    if(!atlas || n<0 || n>65536 || (n && !sites) || m<0 || m>4096 || (m && !stops))return 0;
    auto &a=*atlas;uint64_t stamp=0xcbf29ce484222325ULL;
    auto fold=[&](uint32_t word){stamp=(stamp^word)*0x100000001b3ULL;};
    fold(n);fold(m);
    int64_t slots=0;
    for(int i=0;i<n;i++) {
        auto& s=sites[i];if(s.spaces<0 || s.spaces>512 || s.run>=a.runs || !mobility::coordinate(s.x) || !mobility::coordinate(s.z) || !mobility::duration(s.access))return 0;
        fold(s.id);fold(s.run);fold(s.side);fold(s.spaces);fold(int(s.x*2));fold(int(s.z*2));fold(s.restricted);
        slots+=s.spaces;
    }
    if(slots>8388608)return 0;
    for(int i=0;i<m;i++){
        if(stops[i].run>=a.runs || stops[i].entranceSide < -1 || stops[i].entranceSide>1)return 0;
        const auto& stop=stops[i];
        if(!mobility::coordinate(stop.x) || !mobility::coordinate(stop.z) ||
           !mobility::duration(stop.access) || !mobility::duration(stop.seconds) ||
           !mobility::duration(stop.serviceSeconds) || !std::isfinite(stop.wear) ||
           !std::isfinite(stop.reliability) || stop.seats<0 || stop.fare<0 ||
           unsigned(stop.firstHour)>24 || unsigned(stop.lastHour)>24)return 0;
        fold(stop.fare);fold(stop.transfers);fold(stop.seats);
        fold(stops[i].entranceSide);
        fold(stops[i].line);fold(stops[i].concourse);fold(int(stops[i].access*10));fold(stops[i].run);fold(stops[i].stop);fold(int(stops[i].x*2));fold(int(stops[i].z*2));
    }
    if(doorCount<0 || doorCount>32768 || (doorCount && !doors))return 0;
    fold(doorCount);
    for(int i=0;i<doorCount;i++){
        auto &p=doors[i];
        if(p.platform<0 || p.platform>=m || p.run<0 || p.run>=a.runs ||
           !mobility::coordinate(p.x) || !mobility::coordinate(p.z) || !mobility::duration(p.seconds))return 0;
        fold(p.platform);fold(p.run);fold(p.side);fold(int(p.x*4));fold(int(p.z*4));fold(int(p.seconds*10));
    }
    if(stamp && stamp==a.stamp)return 1;
    a.stamp=0;a.nstops=m;
    a.search.clear();a.search.resize(n);
    a.catchment.clear();a.catchment.resize(n);
    a.spaces.assign(slots,0);
    a.cursors.resize(n);a.first.resize(n);a.headroom.resize(n);
    int at=0;
    std::unordered_map<int,std::vector<int>> grid,stations;
    for(int i=0;i<n;i++){
        auto& e=sites[i];a.first[i]=at;at+=e.spaces;
        if(e.run<0)continue;
        a.car.mark(e.run,e.side);
        for(int k=2;k<=4;k++)if(a.installed[k])a.layer(k).mark(e.run,e.side);
        a.walk.mark(e.run,e.side);
        if(e.spaces && !e.restricted)grid[mobility::tile(e.x,e.z)].push_back(i);
    }
    for(int j=0;j<m;j++){
        auto& s=stops[j];if(s.run<0)continue;
        if(s.entranceSide!=0)a.walk.mark(s.run,s.entranceSide);
        else{a.walk.mark(s.run,1);a.walk.mark(s.run,-1);}
        stations[mobility::tile(s.x,s.z)].push_back(j);
    }
    for(int i=0;i<doorCount;i++){
        const auto &p=doors[i];
        a.walk.mark(p.run,p.side);
        stations[mobility::tile(p.x,p.z)].push_back(-i-1);
    }
    a.car.prepare();a.walk.prepare();
    {
        size_t used=a.car.footprint()+a.walk.footprint();
        for(int kind=2;kind<=4;kind++)if(a.installed[kind])used+=a.layer(kind).footprint();
        for(int kind=2;kind<=4;kind++)if(a.installed[kind]){
            auto &k=a.layer(kind);
            const size_t before=k.footprint();
            if(a.totalBudget>used){
                const size_t avail=a.totalBudget-used;
                const size_t roomCols=avail/std::max<size_t>(2,k.lane.size()*2);
                k.capacity=std::min(k.portals.size(),std::max(k.capacity,k.targets.size()+roomCols));
            }
            k.prepare();
            const size_t after=k.footprint();
            if(after>before)used+=(after-before);
        }
    }
#ifndef FELICITY_PLAYER
    if(std::getenv("FEL_ROUTE_STATS")){
        for(int kind=0;kind<5;++kind)if(a.installed[kind]){
            auto& g=a.layer(kind);
            std::fprintf(stderr,"Kernel %d: lanes=%zu, unique=%zu, max=%zu, sites=%ld footprint=%zu\n",kind,
                g.lane.size(),g.targets.size(),g.capacity,long(std::count_if(g.requested.begin(),g.requested.end(),[](int n){return n>0;})),g.footprint());
        }
    }
    if(std::getenv("FEL_ROUTE_VERIFY") && a.walk.hub) {
        // Release diagnostic only. Reverse each requested destination
        // independently, compare all usable origins, including unreachable
        // islands. Visit order and traffic reservations are left untouched.
        struct Check {mobility::Kernel *g;std::vector<uint64_t> count,errors;};
        Check trial{&a.walk,{},{}};
        size_t n=a.walk.portals.size();
        trial.count.resize(n);trial.errors.resize(n);
        parallelApply(n,&trial,[](void* context,size_t dst){
            auto &verify=*static_cast<Check*>(context);const auto& walk=*verify.g;
            if(!walk.requested[dst])return;
            auto cost=walk.reverseCosts(int(dst));
            for(size_t src=0;src<walk.portals.size();++src)if(walk.requested[src]){
                int best=mobility::None;
                for(int j:walk.portals[src])best=std::min(best,int(cost[j]));
                verify.errors[dst]+=best!=walk.distance(int(src),int(dst)).cost;
                ++verify.count[dst];
            }
        });
        auto count=std::accumulate(trial.count.begin(),trial.count.end(),uint64_t(0));
        auto errors=std::accumulate(trial.errors.begin(),trial.errors.end(),uint64_t(0));
        std::fprintf(stderr,"Walking checked %llu pairs, %llu disagreements\n",static_cast<unsigned long long>(count),static_cast<unsigned long long>(errors));
        if(errors)return 0;
    }
#endif
    // Only real sidewalk paths are allowed to reach a stop or cross an interchange.
    auto connect=[&](int source,int run){
        return std::min(a.walk.distance(source,a.walk.chooseKey(run,-1)).cost,a.walk.distance(source,a.walk.chooseKey(run,1)).cost);
    };
    struct FlatTileMap {
        std::vector<int> keys;
        std::vector<uint32_t> off,len;
        std::vector<int> items;
        size_t mask=0;
        static size_t mixKey(int k) noexcept {
            uint64_t x=uint64_t(uint32_t(k))*0x9e3779b97f4a7c15ULL;
            return size_t((x>>32)^(x>>48));
        }
        void build(const std::unordered_map<int,std::vector<int>>& src) {
            if(src.empty())return;
            size_t cap=64;
            while(cap<src.size()*3)cap<<=1;
            mask=cap-1;
            keys.assign(cap,0);
            off.assign(cap,0);
            len.assign(cap,0);
            size_t total=0;
            for(const auto& [k,v]:src)total+=v.size();
            items.reserve(total);
            for(const auto& [k,v]:src){
                if(v.empty())continue;
                size_t s=mixKey(k)&mask;
                while(len[s]!=0)s=(s+1)&mask;
                keys[s]=k;
                off[s]=uint32_t(items.size());
                len[s]=uint32_t(v.size());
                items.insert(items.end(),v.begin(),v.end());
            }
        }
        std::span<const int> find(int k) const noexcept {
            if(len.empty())return {};
            size_t s=mixKey(k)&mask;
            while(len[s]!=0){
                if(keys[s]==k)return std::span<const int>(items.data()+off[s],len[s]);
                s=(s+1)&mask;
            }
            return {};
        }
    };
    FlatTileMap flatGrid,flatStations;
    flatGrid.build(grid);
    if(m)flatStations.build(stations);
    a.stopLineIdx.assign(m,0);
    a.lineContiguous.clear();
    a.interchangeOffsets.clear();
    a.interchangeData.clear();
    a.numLines=0;
    a.minStopFare=m>0 ? stops[0].fare : 0;
    for(int i=1;i<m;i++)a.minStopFare=std::min(a.minStopFare,stops[i].fare);
    {
        std::unordered_map<int,int> lineMap;
        std::vector<int> firstStop,expectedNext;
        for(int i=0;i<m;i++){
            auto [it,ins]=lineMap.emplace(stops[i].line,a.numLines);
            int li=it->second;
            if(ins){
                ++a.numLines;
                firstStop.push_back(i);
                expectedNext.push_back(0);
                a.lineContiguous.push_back(1);
            }
            a.stopLineIdx[i]=li;
            if(stops[i].stop!=expectedNext[li] || i!=firstStop[li]+stops[i].stop)a.lineContiguous[li]=0;
            expectedNext[li]++;
        }
        a.lineHasFull.assign(a.numLines,0);
    }
    std::vector<int> siteComp(n,-1),siteWalkKey(n,-1);
    for(int i=0;i<n;i++){
        const auto& e=sites[i];
        if(e.run<0)continue;
        const int key=a.walk.chooseKey(e.run,e.side);
        siteWalkKey[i]=key;
        if(key>=0)siteComp[i]=a.walk.components[a.walk.portals[key][0]];
    }
    struct PrepCtx {
        FelAtlas* a;
        const FelDoor* sites;
        const FelStop* stops;
        const FelPortal* doors;
        const FlatTileMap* grid;
        const FlatTileMap* stations;
        const int* siteComp;
        const int* siteWalkKey;
        int n,m;
    };
    PrepCtx pctx{&a,sites,stops,doors,&flatGrid,&flatStations,siteComp.data(),siteWalkKey.data(),n,m};
    auto buildSites=[](void* context,size_t chunk){
        auto& ctx=*static_cast<PrepCtx*>(context);
        auto& a=*ctx.a;
        const int beg=int(chunk*64),end=std::min(ctx.n,beg+64);
        std::vector<std::pair<float,int>> choices;
        std::vector<int> lineSlot(ctx.a->numLines,-1);
        std::vector<int> touchedLines;
        choices.reserve(512);
        for(int i=beg;i<end;i++){
            const auto& e=ctx.sites[i];if(e.run<0)continue;
            const int center=mobility::tile(e.x,e.z);
            const int src=ctx.siteWalkKey[i];
            const int myComp=ctx.siteComp[i];
            choices.clear();
            for(int li:touchedLines)lineSlot[li]=-1;
            touchedLines.clear();
            auto& routes=a.catchment[i];
            for(int y=-4;y<=4;y++)for(int x=-4;x<=4;x++){
                const int key=center+x+1024*y;
                const auto bucket=ctx.grid->find(key);
                for(int j:bucket){
                    if(j==i)continue;
                    const auto& d=ctx.sites[j];
                    const float dx=e.x-d.x,dz=e.z-d.z;
                    const float d2=dx*dx+dz*dz;
                    if(d2>=211600.f)continue;
                    const float meters=std::sqrt(d2);
                    if(meters<460.f)choices.emplace_back(meters,j);
                }
                if(!ctx.m)continue;
                const auto st=ctx.stations->find(key);
                for(int entrance:st){
                    const FelPortal *p=entrance<0 ? &ctx.doors[-entrance-1]:nullptr;
                    const int j=p?p->platform:entrance;
                    const auto& stop=ctx.stops[j];
                    const bool station=stop.concourse>0;
                    const float px=p?p->x:stop.x,pz=p?p->z:stop.z;
                    const float dx=px-e.x,dz=pz-e.z;
                    const float maxM=station?650.f:445.f;
                    const float d2=dx*dx+dz*dz;
                    if(d2>maxM*maxM+1.f)continue;
                    const float meters=std::sqrt(d2);
                    if(meters>maxM)continue;
                    const int halfSeconds=p
                        ? a.walk.distance(src,a.walk.chooseKey(p->run,p->side)).cost
                        : stop.entranceSide ? a.walk.distance(src,a.walk.chooseKey(stop.run,stop.entranceSide)).cost
                        : std::min(a.walk.distance(src,a.walk.chooseKey(stop.run,-1)).cost,
                                   a.walk.distance(src,a.walk.chooseKey(stop.run,1)).cost);
                    if(halfSeconds>=mobility::None)continue;
                    const float walk=std::max(meters/1.4f,halfSeconds*.5f)+(p?p->seconds:stop.access);
                    if(walk>(station?630.f:500.f))continue;
                    const int li=a.stopLineIdx[j];
                    const int slot=lineSlot[li];
                    if(slot>=0){
                        auto &prior=routes[slot];
                        if(walk<prior.walk)prior={j,walk};
                    } else {
                        lineSlot[li]=int(routes.size());
                        touchedLines.push_back(li);
                        routes.push_back({j,walk});
                    }
                }
            }
            auto &park=a.search[i];
            const size_t length=std::min<size_t>(36,choices.size());
            std::partial_sort(choices.begin(),choices.begin()+length,choices.end());
            if(myComp>=0){
                for(size_t k=0;k<length;k++){
                    const int j=choices[k].second;
                    if(ctx.siteComp[j]==myComp)park.push_back(j);
                }
            }
            std::sort(routes.begin(),routes.end(),[](auto x,auto y){return x.walk<y.walk;});
            if(routes.size()>8)routes.resize(8);
        }
    };
    const size_t pChunks=(size_t(n)+63)/64;
    if(pChunks>2)parallelApply(pChunks,&pctx,buildSites);
    else for(size_t c=0;c<pChunks;++c)buildSites(&pctx,c);
    a.interchanges.clear();
    for(int i=0;i<m;i++)for(int j=i+1;j<m;j++){
        const auto& s=stops[i];const auto& t=stops[j];
        if(s.line==t.line || !s.transfers || !t.transfers)continue;
        const bool same=s.concourse>0 && s.concourse==t.concourse;
        if(!same && mobility::euclidean(s.x,s.z,t.x,t.z)>268)continue;
        int half=connect(a.walk.chooseKey(s.run,1),t.run);
        if(same || half<480) {
            a.interchanges[mobility::pairKey(s.line,t.line)].emplace_back(i,j);
            a.interchanges[mobility::pairKey(t.line,s.line)].emplace_back(j,i);
        }
    }
    if(a.numLines>0 && a.numLines<=256){
        const size_t cells=size_t(a.numLines)*size_t(a.numLines);
        a.interchangeOffsets.assign(cells+1,0);
        for(const auto& [k,vec]:a.interchanges){
            if(vec.empty())continue;
            const int la=a.stopLineIdx[vec[0].first],lb=a.stopLineIdx[vec[0].second];
            a.interchangeOffsets[size_t(la)*a.numLines+lb+1]=uint32_t(vec.size());
        }
        for(size_t c=1;c<=cells;c++)a.interchangeOffsets[c]+=a.interchangeOffsets[c-1];
        a.interchangeData.resize(a.interchangeOffsets[cells]);
        for(const auto& [k,vec]:a.interchanges){
            if(vec.empty())continue;
            const int la=a.stopLineIdx[vec[0].first],lb=a.stopLineIdx[vec[0].second];
            const uint32_t off=a.interchangeOffsets[size_t(la)*a.numLines+lb];
            std::copy(vec.begin(),vec.end(),a.interchangeData.begin()+off);
        }
        a.interchanges.clear();
    }
    a.stamp=stamp; // Publish only a completely constructed routing table.
    return 1;
} catch(const std::bad_alloc&) { return 0; }

extern "C" int32_t fel_roll_offer(const FelRoll *r,int32_t modulus,int32_t maximum,FelVisit *output) {
    if(!r || !output || maximum<=0 || modulus<1)return 0;
    int n=0;
    const size_t vn=r->visits.size();
    const FelVisit* vd=r->visits.data();
    const int lim=maximum/3;
    if(lim>0 && !r->keys.empty()){
        const int mask=int(r->keys.size()-1);
        for(size_t j=0;j<vn;++j){
            const auto &v=vd[j];
            if(v.mode!=0)continue;
            if(j+8<vn && vd[j+8].mode==0 && vd[j+8].actor>0){
                __builtin_prefetch(&r->keys[int(hash32(uint32_t(vd[j+8].actor)))&mask],0,1);
            }
            int i=r->position(v.actor);
            if(i>=0 && r->cards[i].parked<0){
                output[n++]=v;
                if(n>=lim)break;
            }
        }
    }
    for(size_t j=0;j<vn;++j){
        if(n>=maximum)break;
        const auto &v=vd[j];
        if(hash32(uint32_t(v.actor)*8971u)%uint32_t(modulus))continue;
        int i=r->position(v.actor);
        if(i<0 || (r->cards[i].parked<0 && v.mode==0))continue;
        output[n++]=v;
        if(n==maximum)break;
    }
    return n;
}

extern "C" int32_t fel_seed_calls(FelAtlas *a,const FelCall *p,int32_t n) try {
    if(!a || n<0 || n>1048576 || (n && !p))return 0;
    a->calls.reserve(n);
    a->calls.clear();a->schedule.clear();a->fullTrainMasks.clear();a->anyFull=false;
    if(n)a->calls.assign(p,p+n);
    return 1;
} catch(const std::bad_alloc&) {return 0;}
extern "C" const FelRadioTrip *fel_radio_trips(const FelAtlas *a,int32_t *n) {
    if(!n || !a)return nullptr;
    *n=int32_t(a->phoneTrips.size());
    return a->phoneTrips.empty()?nullptr:a->phoneTrips.data();
}
extern "C" const FelCall *fel_read_calls(FelAtlas *a,int32_t *n) {
    if(!n || !a)return nullptr;
    *n=int32_t(a->calls.size());return a->calls.empty()?nullptr:a->calls.data();
}
namespace mobility {
struct Hour {
    FelAtlas &atlas;
    FelRoll &r;
    const FelDoor *sites;
    const FelStop *stops;
    FelBoard *boards;
    FelStream *flow;
    FelFlowResult &report;
    const int n;
    int stock(int i,int searchFrom) {
        if(unsigned(i)>=unsigned(n))return -1;
        const int count=sites[i].spaces;
        if(!count || !atlas.headroom[i])return -1;
        const int* base=atlas.spaces.data()+atlas.first[i];
        int j=searchFrom>=count ? (searchFrom%count) : searchFrom;
        for(int k=0;k<count;k++){
            if(!base[j])return j;
            if(++j==count)j=0;
        }
        return -1;
    }
    bool occupy(int site,int number,int val){
        if(unsigned(site)>=unsigned(n) || unsigned(number)>=unsigned(sites[site].spaces))return false;
        int k=atlas.first[site]+number;
        if(atlas.spaces[k] && val)return false;
        atlas.spaces[k]=val;atlas.headroom[site]+=val?-1:1;
        return true;
    }
    int findSite(int64_t bay)const{
        if(bay<4096 || bay>>12>INT32_MAX)return -1;
        return r.lookup(int(bay>>12));
    }
    void parked() {
        std::fill(atlas.spaces.begin(),atlas.spaces.end(),0);
        for(int i=0;i<n;i++){atlas.cursors[i]=0;atlas.headroom[i]=sites[i].spaces;r.members[i].clearBays();}
        const size_t dn=r.drivers.size();
        atlas.driverPos.resize(dn);
        struct DriverLookup { const FelRoll* r; int* pos; size_t n; };
        DriverLookup dl{&r,atlas.driverPos.data(),dn};
        auto resolveDrivers=[](void* ctx,size_t g){
            auto& d=*static_cast<DriverLookup*>(ctx);
            const size_t beg=g*1024,end=std::min(d.n,beg+1024);
            const int* actors=d.r->drivers.data();
            for(size_t idx=beg;idx<end;++idx)d.pos[idx]=d.r->position(actors[idx]);
        };
        const size_t dGroups=(dn+1023)/1024;
        if(dGroups>2)parallelApply(dGroups,&dl,resolveDrivers);
        else for(size_t g=0;g<dGroups;++g)resolveDrivers(&dl,g);
        const int* pos=atlas.driverPos.data();
        const int* actors=r.drivers.data();
        size_t k=0;
        for(size_t idx=0;idx<dn;++idx){
            if(idx+16<dn){
                const int p16=pos[idx+16];
                if(p16>=0){
                    __builtin_prefetch(&r.cards[p16],1,1);
                    __builtin_prefetch(&r.refs[p16],0,1);
                }
            }
            const int actor=actors[idx];
            const int i=pos[idx];
            if(i<0)continue;
            auto& a=r.cards[i];
            if(!a.homeBay)continue;
            if(a.parked<0){r.drivers[k++]=actor;continue;}
            int destination=findSite(a.parked),home=r.refs[i].home;
            bool held=occupy(destination,int(a.parked&4095),actor);
            if(!held){
                int bay=stock(home,0);
                if(bay>=0) {
                    a.parked=a.homeBay=(int64_t(sites[home].id)<<12)+bay;
                    occupy(home,bay,actor);
                    report.evictions++;
                }else {
                    a.parked=a.homeBay=0;report.evictions++;continue;
                }
            }
            if(!r.book(a.parked,true)){report.failed++;continue;}
            r.drivers[k++]=actor;
        }
        r.drivers.resize(k);
        report.drivers=int(k);report.parked=int(k);
    }
    SearchParking select(int goal,int home,const felicity::Account& card,float value) {
        SearchParking winner;
        float best=1e8f;
        const auto& p=sites[goal];
        const float px=p.x,pz=p.z;
        const float radius=float(report.radius);
        const float radius2=radius*radius;
        auto trySite=[&](int j,bool own,float d2,float dist)->void {
            const auto& d=sites[j];
            const float freeRatio=float(atlas.headroom[j])/float(d.spaces);
            const float busy=1.f-freeRatio;
            const float price=own?0.f:float(d.price);
            const float cost=dist*(1.f/1.34f)+price*value+busy*busy*49.f+(own?0.f:8.f);
            if(cost>=best)return;
            int slot=stock(j,own?int(card.homeBay&4095):atlas.cursors[j]);
            if(slot>=0){
                winner.site=j;winner.stall=slot;winner.walk=dist*(1.f/1.34f);winner.price=int(price);
                winner.circling=own?3.f:(9.f+busy*busy*48.f+dist*.10f);
                best=cost;
            }
            (void)d2;
        };
        {
            const bool own=(goal==home);
            const auto& d=sites[goal];
            if(d.run>=0 && d.spaces>0 && (own || !d.restricted)){
                ++winner.scans;
                if(atlas.headroom[goal]>0){
                    trySite(goal,own,0.f,0.f);
                    if(own && winner.site==home)return winner;
                }
            }
        }
        const auto& list=atlas.search[goal];
        const size_t ln=list.size();
        const int* ld=list.data();
        for(size_t k=0;k<ln;++k){
            const int j=ld[k];
            const auto& d=sites[j];
            const float dx=d.x-px,dz=d.z-pz;
            const float d2=dx*dx+dz*dz;
            if(d2>radius2)break;
            if(winner.site>=0){
                const float bound=best*1.34f;
                if(d2>=bound*bound)break;
            }
            ++winner.scans;
            if(atlas.headroom[j]<1)continue;
            trySite(j,j==home,d2,std::sqrt(d2));
        }
        return winner;
    }
    static uint64_t frameKey(int64_t start,int index,int dir) {
        return (uint64_t(start)<<13) | uint64_t(index*2+dir);
    }
    void markFull(int64_t start,int stopIdx,int reverse) {
        const int li=atlas.stopLineIdx[stopIdx];
        const int localStop=stops[stopIdx].stop;
        atlas.anyFull=true;
        if(atlas.lineContiguous[li] && unsigned(localStop)<64u && atlas.lineHasFull[li]!=2){
            atlas.lineHasFull[li]=1;
            const uint64_t tKey=(uint64_t(start)<<14)|uint64_t(li*2+reverse);
            atlas.fullTrainMasks.orBit(tKey,UINT64_C(1)<<localStop);
        } else {
            atlas.lineHasFull[li]=2;
        }
    }
    void priorCalls(){
        atlas.anyFull=false;
        atlas.lineHasFull.assign(atlas.numLines,0);
        atlas.fullTrainMasks.clear();
        std::unordered_map<int,int> index;
        for(int k=0;k<atlas.nstops;k++)if(stops[k].stop==0)index[stops[k].line]=k;
        size_t count=0;
        const int64_t clock=int64_t(report.hour)*3600;
        for(const auto &call:atlas.calls){
            const auto it=index.find(call.line);
            if(it==index.end() || call.stop<0 || call.stop>=32 || (call.back&~1))continue;
            const int i=it->second+call.stop;
            if(i>=atlas.nstops || stops[i].line!=call.line || stops[i].stop!=call.stop)continue;
            const auto& line=stops[i];
            if(call.start+int64_t(line.serviceSeconds)+1<clock || call.start>clock+14400)continue;
            uint64_t id=frameKey(call.start,i,call.back);
            if(!atlas.schedule.emplace(id,int(count)).second)continue;
            atlas.calls[count]=call;
            atlas.calls[count].waited=0;
            if(call.aboard>=line.seats)markFull(call.start,i,call.back);
            ++count;
        }
        atlas.calls.resize(count);
    }
    float offset(int a,bool back)const{
        const auto& p=stops[a];
        return back?std::max(0.f,p.serviceSeconds-p.seconds):p.seconds;
    }
    bool room(int a,int b,int64_t service)const {
        if(stops[a].seats<=0 || stops[b].seats<=0)return false;
        if(!atlas.anyFull)return true;
        const int li=atlas.stopLineIdx[a];
        const uint8_t state=atlas.lineHasFull[li];
        if(!state)return true;
        if(state==1){
            const int sa=stops[a].stop,sb=stops[b].stop;
            if(unsigned(sa)<64u && unsigned(sb)<64u){
                const uint64_t tKey=(uint64_t(service)<<14)|uint64_t(li*2+(a>b));
                const uint64_t mask=atlas.fullTrainMasks.find(tKey);
                if(!mask)return true;
                const int lo=a<b ? sa : sb+1;
                const int hi=a<b ? sb : sa+1;
                const uint64_t range=((hi>=64 ? ~UINT64_C(0) : (UINT64_C(1)<<hi)-1)) & ~((UINT64_C(1)<<lo)-1);
                return (mask & range)==0;
            }
        }
        const int direction=a<b?1:-1;
        for(int i=a;i!=b;i+=direction) {
            const int idx=atlas.schedule.find(frameKey(service,i,a>b));
            if(idx>=0 && atlas.calls[idx].aboard>=stops[i].seats)return false;
        }
        return true;
    }
    Leg findTrain(int a,int b,double earliest,bool *full)const {
        if(a==b || stops[a].line!=stops[b].line || stops[a].seats<=0 || stops[b].seats<=0)return {};
        const auto &p=stops[a];
        const int headway=std::max(45,p.every);
        const bool reverse=a>b;
        const int phase=reverse?p.back:p.phase;
        if(phase<0)return {}; // no through movement in this direction
        const float seconds=offset(a,reverse);
        const double first=earliest-double(seconds)-double(phase);
        int64_t train=int64_t(std::ceil(first/headway))*headway+phase;
        // Count only actual departures against the four-train seat search.
        // For a downstream stop the first candidate may precede opening by
        // many headways. Jump to the next open hour, preserving the phase.
        for(int attempts=0;attempts<4;){
            const float wait=float(double(train)+seconds-earliest);
            if(wait>4500.f)return {};
            if(p.firstHour!=p.lastHour) {
                const int daySecond=int((train%86400+86400)%86400);
                const int hour=daySecond/3600;
                const bool valid=p.firstHour<p.lastHour?(hour>=p.firstHour && hour<p.lastHour):
                                     (hour>=p.firstHour || hour<p.lastHour);
                if(!valid){
                    const int64_t delay=(int64_t(p.firstHour)*3600-daySecond+86400)%86400;
                    train+=std::max<int64_t>(1,(delay+headway-1)/headway)*headway;
                    continue;
                }
            }
            if(full && !room(a,b,train)){
                *full=true;
                ++attempts;
                train+=headway;
                continue;
            }
            const float spent=wait+std::abs(p.seconds-stops[b].seconds);
            return {a,b,train,std::max(0.f,wait),spent};
        }
        return {};
    }
    Trip matchImpl(int source,int target,float value,double clock,bool ignoreRoom,int& busyOut)const{
        Trip best;
        busyOut=-1;
        const bool discounted=sites[source].discounted!=0;
        const bool useFlat=!atlas.interchangeOffsets.empty();
        const float minFareTerm=discounted ? 0.f : float(std::max(0,atlas.minStopFare))*value;
        const auto& srcStops=atlas.catchment[source];
        const auto& dstStops=atlas.catchment[target];
        if(srcStops.empty() || dstStops.empty())return best;
        const float b0Walk=dstStops[0].walk;
        for(auto a:srcStops){
            if(a.walk+b0Walk+minFareTerm>=best.score)break;
            const auto& first=stops[a.stop];
            const int fare=discounted?0:first.fare;
            const float fareTerm=float(fare)*value;
            const float aBase=a.walk+fareTerm;
            if(aBase+b0Walk>=best.score)continue;
            const float firstDisrupt=first.wear*20.f+(1.f-first.reliability)*96.f;
            const int la=useFlat ? atlas.stopLineIdx[a.stop] : 0;
            for(auto b:dstStops){
                if(aBase+b.walk>=best.score)break;
                const auto& last=stops[b.stop];
                if(a.stop==b.stop)continue;
                const float base=a.walk+b.walk;
                const float disruption=firstDisrupt+last.wear*20.f+(1.f-last.reliability)*96.f;
                const bool sameLine=first.line==last.line;
                if(best.on>=0 && (sameLine || last.fare>=0) && base+fareTerm+(sameLine?0.f:62.f)+disruption>=best.score+0.01f)continue;
                auto tryTrip=[&](int p,int q){
                    bool full=false;
                    const auto leg=findTrain(a.stop,p,clock+a.walk,ignoreRoom ? nullptr:&full);
                    if(full)busyOut=a.stop;
                    if(leg.a<0)return;
                    float t=base+leg.spent;
                    Leg change;
                    int supplement=0;
                    if(q>=0){
                        const auto &x=stops[p],&y=stops[q];
                        bool hub=x.concourse!=0 && x.concourse==y.concourse;
                        float walk=hub?26+std::abs(x.access-y.access)*.78f+euclidean(x.x,x.z,y.x,y.z)/1.55f:
                            euclidean(x.x,x.z,y.x,y.z)/1.35f+x.access+y.access;
                        supplement=discounted?0:(hub?last.fare/4:last.fare/2);
                        if(best.on>=0 && t+walk+(fare+supplement)*value+62.f+disruption>=best.score+0.01f)return;
                        bool queued=false;
                        change=findTrain(q,b.stop,clock+a.walk+leg.spent+walk,ignoreRoom ? nullptr:&queued);
                        if(queued)busyOut=q;
                        if(change.a<0)return;
                        t+=walk+change.spent;
                    }
                    const float score=t+(fare+supplement)*value+(q>=0?62:0)+disruption;
                    if(score<best.score)best={a.stop,p,q,q>=0?b.stop:-1,t,score,fare+supplement,supplement,leg,change};
                };
                if(sameLine)tryTrip(b.stop,-1);
                else if(useFlat){
                    const int lb=atlas.stopLineIdx[b.stop];
                    const uint32_t off0=atlas.interchangeOffsets[size_t(la)*atlas.numLines+lb];
                    const uint32_t off1=atlas.interchangeOffsets[size_t(la)*atlas.numLines+lb+1];
                    for(uint32_t idx=off0;idx<off1;++idx){
                        const auto [exit,entry]=atlas.interchangeData[idx];
                        if(exit!=a.stop && entry!=b.stop)tryTrip(exit,entry);
                    }
                }else {
                    auto it=atlas.interchanges.find(pairKey(first.line,last.line));
                    if(it==atlas.interchanges.end())continue;
                    for(auto [exit,entry]:it->second) {
                        if(exit!=a.stop && entry!=b.stop)tryTrip(exit,entry);
                    }
                }
            }
        }
        return best;
    }
    Trip match(int source,int target,float value,double clock){
        int busy=-1;
        Trip best=matchImpl(source,target,value,clock,false,busy);
        if(busy>=0 && best.on<0){boards[busy].denied++;report.full++;}
        return best;
    }
    FelCall &visit(const Leg& leg,int k){
        const int reverse=leg.a>leg.b;
        const auto key=frameKey(leg.start,k,reverse);
        auto [idx,inserted]=atlas.schedule.emplace(key,int(atlas.calls.size()));
        if(inserted) {
            FelCall call={};
            call.start=leg.start;call.back=reverse;call.line=stops[k].line;call.stop=stops[k].stop;
            atlas.calls.push_back(call);
            if(0>=stops[k].seats)markFull(leg.start,k,reverse);
        }
        return atlas.calls[idx];
    }
    void board(const Leg &leg,int fare,bool change){
        const int a=leg.a,b=leg.b,d=a<b?1:-1;
        ++boards[a].board;++boards[b].alight;
        boards[a].income+=fare;
        auto &on=visit(leg,a);
        on.boarded++;on.changing+=change;on.earned=capMoney(int64_t(on.earned)+fare);
        on.waited=capMoney(int64_t(on.waited)+int(leg.wait));
        visit(leg,b).alighted++;
        for(int k=a;k!=b;k+=d){
            auto& platform=boards[k];
            auto& call=visit(leg,k);
            ++call.aboard;platform.load++;platform.peak=std::max(platform.peak,call.aboard);
            if(call.aboard>=stops[k].seats){
                markFull(leg.start,k,a>b);
                if(call.aboard>stops[k].seats)report.failed++;
            }
        }
    }
    void begin() {
        priorCalls();
        parked();
        for(auto& state:atlas.roads){
            state.ready=0;state.next=0;std::fill(state.spaces.begin(),state.spaces.end(),0);
        }
        for(int i=0;i<atlas.runs;i++){
            auto& f=flow[i];
            f.volume=f.wait=f.passes=f.turns=f.standing=0;f.peak=0;f.seconds=0;
        }
        for(size_t i=0;i<atlas.physical.size();i++){
            const auto& l=atlas.physical[i];
            const float delay=float(flow[l.run].queued+l.capacity/1800)*3600.f/std::max(1,l.capacity);
            atlas.roads[i].ready=std::min(3600.f,std::max(0.f,delay*.5f));
        }
    }
    bool drive(int origin,int destination,int actor,PathUse& p) {
        const uint32_t type=fel_owner_model(uint32_t(actor));
        p.layer=type==9 && atlas.installed[2]?2:type==8 && atlas.installed[4]?4:0;
        auto& graph=atlas.layer(p.layer);
        const int src=graph.chooseKey(origin,1),dst=graph.chooseKey(destination,1);
        if(src<0 || dst<0 || !flow[origin].open || !flow[destination].open)return false;
        const uint32_t fuel=fel_owner_fuel(uint32_t(actor)) | (type==8 ? 0x1000u:0u);
        if(fuel&(flow[origin].fuelMask|flow[destination].fuelMask)) {
            report.policyConflicts++;
            return false;
        }
        bool restricted=false;
        const auto dist=graph.column(dst);
        p.clear();
        const float envFriction=1.f+report.ice*.2f+report.rain*.05f;
        if(dist){
            Kernel::Result result;
            for(int k:graph.portals[src]){
                const int c=dist[k];
                if(c<result.cost)result={c,k};
            }
            if(result.start<0)return false;
            int current=result.start;
            uint16_t costHere=uint16_t(result.cost);
            int prevRoad=-1,fare=0,meters=0;
            float totalTime=0.f;
            while(p.states.size()<512){
                const auto& here=graph.lane[current];
                if(Kernel::closed(flow,here,fuel)){p.clear();break;}
                const bool isFirst=p.states.empty();
                p.states.push_back(current);
                if(!isFirst && here.road!=prevRoad)fare+=here.toll;
                prevRoad=here.road;
                const bool isDest=(here.run==destination);
                const float fraction=(isFirst || isDest)?.5f:1.f;
                meters+=int(here.length*fraction);
                const float travel=type==9?std::max(here.seconds,here.length/6.94f):here.seconds;
                totalTime+=travel*fraction*(envFriction+.3f*flow[here.run].friction);
                if(isDest)break;
                float best=1e12f;int next=-1,turn=-1;uint16_t nextCost=None;
                for(const auto& e:graph.next[current]){
                    const auto remaining=dist[e.state];
                    if(remaining>=costHere)continue;
                    const auto& exit=graph.lane[e.state];
                    const auto& meter=flow[exit.run];
                    if(meter.fuelMask&fuel) {restricted=true;continue;}
                    if(!meter.open || (meter.blocked & (UINT64_C(1)<<(unsigned(exit.lane)&63u))))continue;
                    const float load=std::min(3.f,.58f*meter.density+.42f*float(meter.volume)/std::max(60,exit.capacity));
                    const float l2=load*load;
                    float score=remaining+float(e.seconds)*(1+l2*l2*.15f+meter.friction*.31f);
                    score+=random01(uint32_t(actor)*9137U+uint32_t(e.arc))*.97f;
                    if(score<best){next=e.state;best=score;turn=e.arc;nextCost=remaining;}
                }
                if(next<0){p.clear();break;}
                totalTime+=atlas.turns[turn].seconds;
                p.turns.push_back(turn);current=next;costHere=nextCost;
            }
            if(!p.states.empty()){
                if(graph.lane[p.states.back()].run==destination){
                    p.fare=fare;p.meters=meters;p.time=totalTime;
                    if(restricted)report.policyConflicts++;
                    return true;
                }
                p.clear();
            }
        }
        if(restricted)report.policyConflicts++;
        report.reroutes++;
        if(graph.path(src,dst,flow,&p.states,fuel).start<0 || p.states.size()>512)return false;
        for(size_t k=1;k<p.states.size();k++){
            int edge=-1;
            for(const auto &e:graph.next[p.states[k-1]])if(e.state==p.states[k]){edge=e.arc;break;}
            if(edge<0)return false;
            p.turns.push_back(edge);
        }
        const size_t sn=p.states.size(),tn=p.turns.size();
        int prevRoad=-1;
        for(size_t j=0;j<sn;j++){
            const auto& e=graph.lane[p.states[j]];
            const float fraction=(j==0 || j+1==sn)?.5f:1.f;
            if(j>0 && e.road!=prevRoad)p.fare+=e.toll;
            prevRoad=e.road;
            p.meters+=int(e.length*fraction);
            const auto& counter=flow[e.run];float impedance=envFriction+.3f*counter.friction;
            float travel=type==9?std::max(e.seconds,e.length/6.94f):e.seconds;
            float time=travel*fraction*impedance;
            if(j<tn)time+=atlas.turns[p.turns[j]].seconds;
            p.time+=time;
        }
        return true;
    }
    float reserve(const PathUse& p,float start){
        float at=start;
        const size_t sn=p.states.size(),tn=p.turns.size();
        if(!sn)return 0.f;
        const auto& layer=atlas.layer(p.layer);
        const int* locMap=atlas.locationMap[p.layer].data();
        const float envFriction=1.f+report.ice*.2f+report.rain*.05f;
        const int* stData=p.states.data();
        const int* turnData=p.turns.data();
        auto* roads=atlas.roads.data();
        int roadIdx=locMap[stData[0]];
        for(size_t j=0;j<sn;j++){
            const int k=stData[j];
            auto &state=roads[roadIdx];
            const auto& segment=layer.lane[k];
            auto& f=flow[segment.run];
            const float fraction=(j==0 || j+1==sn)?.5f:1;
            const float friction=envFriction+.3f*f.friction;
            const bool gate=j<tn;
            const auto* step=gate ? &atlas.turns[turnData[j]]:nullptr;
            float traverse=segment.seconds*fraction*friction+(gate?step->seconds:0.f);
            const float green=gate?std::max(.06f,step->green):1;
            const float gap=3600.f*friction/std::max(48.f,float(segment.capacity)*green);
            const int sNext=state.next;
            const float room=state.spaces[sNext];
            float leave=std::max(std::max(at,room)+traverse,state.ready);
            int nextRoadIdx=-1;
            if(gate) {
                nextRoadIdx=locMap[stData[j+1]];
                const auto& downstream=roads[nextRoadIdx];
                leave=std::max(leave,downstream.spaces[downstream.next]);
                f.turns++;
                if(step->green<.99f && step->seconds>=3.f)report.signalStops++;
            }
            state.spaces[sNext]=leave;
            const int sz=int(state.spaces.size());
            state.next=(sNext+1==sz)?0:(sNext+1);
            state.ready=leave+gap;
            float delay=std::max(0.f,leave-at-traverse);
            f.wait=capMoney(int64_t(f.wait)+int(delay));f.seconds+=leave-at;
            f.volume++;if(delay>2.f)f.standing++;else f.passes++;
            f.peak=std::max(f.peak,std::min(1.f,delay/(gap*float(sz))));
            at=leave;report.steps++;
            roadIdx=nextRoadIdx;
        }
        return at-start;
    }
    void account(int i,int cents,int arg) {
        if(!cents)return;
        auto& a=r.cards[i];auto& old=r.at(i,Cash);
        int money=capMoney(int64_t(old)-cents);
        int64_t cost=int64_t(old)-money;
        r.funds-=cost;old=money;
        a.travel=capMoney(int64_t(a.travel)+cost);
        report.charged+=cost;
        if(arg>0)r.record(i,report.hour/24,11,std::min(127,int(cost/100)));
    }
    void reject(int i){
        auto& a=r.cards[i];
        report.invalid++;a.flags=(a.flags&~(6|FEL_CARD_STAY))|4;
        a.goal=a.due=a.status=0;
        a.happiness=std::max(0,a.happiness-18);r.at(i,Destination)=0;
    }
    bool preRoomOk(const Trip& t)const {
        if(t.on<0)return true;
        if(!room(t.first.a,t.first.b,t.first.start))return false;
        if(t.change>=0 && !room(t.second.a,t.second.b,t.second.start))return false;
        return true;
    }
    void resolve(const FelVisit& v,PathUse& path,const VisitPrep& prep,const Trip* preMatch=nullptr){
        const int actor=v.actor,i=prep.actorIdx;
        report.requested++;
        if(i<0){report.invalid++;return;}
        auto &card=r.cards[i];
        if(card.flags&2){report.promoted++;return;}
        const int from=prep.from,to=prep.to;
        if(from<0 || to<0 || from==to){reject(i);return;}
        const auto &a=sites[from],&b=sites[to];
        if(a.run<0 || b.run<0){reject(i);return;}
        const float value=3600.f/std::max(850.f,float(v.income)*.154f+300.f);
        const float meters=euclidean(a.x,a.z,b.x,b.z);
        const int passage=prep.foot;
        float foot=passage==None?1e9f:std::max(float(passage)*.5f,meters/1.4f);
        if(a.run==b.run && a.side==b.side)foot=meters/1.4f;
        const bool canCycle=(r.at(i,Age)>=10*365 && r.at(i,Age)<74*365 && report.ice<.73f);
        float ride=canCycle && foot<1e8f ? foot*.39f+42+report.rain*117:1e9f;
        int mode=1;
        float cost=foot*(1+report.rain*.36f+report.ice*.43f),duration=foot;
        int fee=0;
        if(canCycle && atlas.installed[3] && (v.mode==3 || meters>1250)){
            if(prep.pedal<None)ride=std::min(ride,std::max(prep.pedal*.5f,meters/5.8f)+24+report.rain*74);
        }
        const float cyclingCost=ride*(v.mode==3 ? .86f:1.27f);
        if(cyclingCost<cost && (v.mode==3 || meters>1250)){mode=3;cost=cyclingCost;duration=ride;}
        const float leaving=float(v.leaveMinute*60)+(hash32(actor+1723U)%60);
        Trip matchLine;
        if(atlas.nstops && !atlas.catchment[from].empty() && !atlas.catchment[to].empty()) {
            if(preMatch && (!atlas.anyFull || preRoomOk(*preMatch)))matchLine=*preMatch;
            else matchLine=match(from,to,value,double(report.hour)*3600.0+leaving);
            float score=matchLine.score*(v.mode==2?.75f:.98f);
            if(matchLine.on>=0 && score<cost){
                mode=2;cost=score;duration=matchLine.seconds;fee=matchLine.fare;
            }
        }
        int old=findSite(card.parked);SearchParking parking;
        if(old>=0 && (v.mode==0 || foot>1080 || v.purpose==5) && meters>65) {
            float access=euclidean(a.x,a.z,sites[old].x,sites[old].z);
            if(access<=report.radius+70) {
                parking=select(to,r.refs[i].home,card,value);
                report.searches+=parking.scans;
                if(parking.site>=0 && drive(sites[old].run,sites[parking.site].run,actor,path)){
                    float circulate=parking.circling+parking.walk;
                    float price=float(path.fare+parking.price)*value;
                    float fuel=path.meters*.009f*value;
                    float score=(path.time+circulate+access/1.4f+fuel+price)*(v.mode==0?.91f:1.09f);
                    if(score<cost){
                        mode=0;duration=path.time+circulate+access/1.4f;
                        cost=score;fee=parking.price+path.fare;
                    }
                }else if(parking.site<0)report.full++;
            }
        }
        if(cost>=1e8f || !std::isfinite(cost)) {reject(i);return;}
        report.reachable++;
        const float start=leaving;
        if(mode==0) {
            int slot=parking.site;
            const float travel=reserve(path,start);
            float delay=std::max(0.f,travel-path.time);duration+=delay;
            report.delay+=int(delay);
            occupy(old,int(card.parked&4095),0);
            if(!occupy(slot,parking.stall,actor)){report.failed++;reject(i);return;}
            r.book(card.parked,false);
            card.parked=(int64_t(sites[slot].id)<<12)+parking.stall;
            if(!r.book(card.parked,true)){report.failed++;return;}
            atlas.cursors[slot]=(parking.stall+1)%std::max(1,sites[slot].spaces);
            report.privateTrips++;report.metres+=path.meters;
            report.parking+=parking.price;report.tolls+=path.fare;
        } else if(mode==2) {
            int other=matchLine.secondFare;
            board(matchLine.first,fee-other,false);
            if(matchLine.change>=0){
                ++report.transfers;boards[matchLine.change].changing++;
                board(matchLine.second,other,true);
            }
            report.riding++;report.fares+=fee;report.metres+=int(meters);
        } else if(mode==3){report.cycle++;report.metres+=int(meters);}
        else{report.walk++;report.metres+=int(meters);}
        account(i,fee,mode==0 && fee>300);
        report.cost+=int(duration);
        r.at(i,Route)=mode+1;
        // A settled trip can already have credited its destination while
        // the civil clock is still before departure. Keep the actual window.
        float x=(a.x+b.x)*.5f,z=(a.z+b.z)*.5f;
        if(mode==0 && !path.states.empty()){
            const auto &mid=atlas.layer(path.layer).lane[path.states[path.states.size()/2]];
            x=mid.x;z=mid.z;
        }else if(mode==2){
            x=stops[matchLine.first.a].x;z=stops[matchLine.first.a].z;
        }
        FelRadioTrip trace={actor,a.id,b.id,int(start),int(start+duration),mode,x,z,{},{}};
        if(mode==2){
            auto journey=[&](const Leg& l)->FelRadioRide {
                const auto& entry=stops[l.a];
                return {entry.line,int32_t(l.start-int64_t(report.hour)*3600),uint16_t(l.wait),
                        uint8_t(entry.stop),uint8_t(stops[l.b].stop)};
            };
            trace.first=journey(matchLine.first);
            if(matchLine.change>=0)trace.second=journey(matchLine.second);
        }
        atlas.phoneTrips.push_back(trace);
        card.flags&=~(6|FEL_CARD_STAY);
        const int delay=int((start+duration)/3600);
        if(delay>0) {
            card.due=report.hour+delay;card.goal=b.id;card.flags|=2;
            card.status=mode+1;r.travelling.push_back(actor);
            ++report.pending;if(delay>1)++report.late;
        }else{
            card.location=b.id;card.goal=0;card.due=0;card.status=0;
            r.at(i,Destination)=0;report.arrived++;
        }
    }
    void run() {
        atlas.phoneTrips.clear();
        begin();
        // Stable minute buckets ensure identical reservation order across core counts.
        std::array<size_t,61> offsets={};
        for(const auto& v:r.visits)++offsets[v.leaveMinute+1];
        for(int i=1;i<=60;i++)offsets[i]+=offsets[i-1];
        atlas.tickets.resize(r.visits.size());
        for(size_t j=0;j<r.visits.size();j++){
            atlas.tickets[offsets[r.visits[j].leaveMinute]++]=int(j);
        }
        atlas.visitPrep.resize(r.visits.size());
        const bool doPreMatch=(atlas.nstops>0 && !atlas.anyFull);
        std::vector<Trip> preMatches(doPreMatch ? r.visits.size() : 0);
        struct MeasureCtx { Hour* h; VisitPrep* out; Trip* pre; bool doPreMatch; };
        MeasureCtx mctx{this,atlas.visitPrep.data(),preMatches.data(),doPreMatch};
        // Only immutable lookups and distance queries run concurrently. Queue order,
        // transfers, charging, lane use and occupancy remain sequential.
        auto measure=[](void* context,size_t group){
            auto &mc=*static_cast<MeasureCtx*>(context);
            auto &h=*mc.h;
            const auto& walk=h.atlas.walk;
            const auto& pedal=h.atlas.pedal;
            const bool hasPedal=h.atlas.installed[3] && h.report.ice<.73f;
            const double hourSec=double(h.report.hour)*3600.0;
            size_t end=std::min(h.r.visits.size(),(group+1)*384);
            for(size_t j=group*384;j<end;++j) {
                const auto& v=h.r.visits[j];
                const int actorIdx=h.r.position(v.actor);
                const int from=h.r.lookup(v.origin),to=h.r.lookup(v.destination);
                uint16_t foot=None,bike=None;
                if(actorIdx>=0 && !(h.r.cards[actorIdx].flags&2) && from>=0 && to>=0 && from!=to) {
                    const auto &a=h.sites[from],&b=h.sites[to];
                    if(a.run>=0 && b.run>=0) {
                        int start=walk.chooseKey(a.run,a.side),goal=walk.chooseKey(b.run,b.side);
                        foot=uint16_t(std::min(int(None),walk.distance(start,goal).cost));
                        if(hasPedal) {
                            const int age=h.r.at(actorIdx,Age);
                            if(age>=10*365 && age<74*365) {
                                if(v.mode==3 || euclidean(a.x,a.z,b.x,b.z)>1250) {
                                    int pb=pedal.chooseKey(a.run,1),pe=pedal.chooseKey(b.run,1);
                                    if(pb>=0 && pe>=0)bike=uint16_t(std::min(int(None),pedal.distance(pb,pe).cost));
                                }
                            }
                        }
                        if(mc.doPreMatch && !h.atlas.catchment[from].empty() && !h.atlas.catchment[to].empty()) {
                            const float value=3600.f/std::max(850.f,float(v.income)*.154f+300.f);
                            const float leaving=float(v.leaveMinute*60)+(hash32(v.actor+1723U)%60);
                            int busyDummy=-1;
                            mc.pre[j]=h.matchImpl(from,to,value,hourSec+leaving,true,busyDummy);
                        }
                    }
                }
                mc.out[j]={actorIdx,from,to,foot,bike};
            }
        };
        const size_t groups=(r.visits.size()+383)/384;
        if(groups>2)parallelApply(groups,&mctx,measure);
        else for(size_t j=0;j<groups;++j)measure(&mctx,j);
        PathUse path;
        const size_t tn=atlas.tickets.size();
        const int* tData=atlas.tickets.data();
        const auto* vp=atlas.visitPrep.data();
        const Trip* preData=doPreMatch ? preMatches.data() : nullptr;
        for(size_t t=0;t<tn;++t){
            if(t+8<tn){
                const int nextIdx=vp[tData[t+8]].actorIdx;
                if(nextIdx>=0){
                    __builtin_prefetch(&r.cards[nextIdx],1,1);
                    __builtin_prefetch(&r.refs[nextIdx],0,1);
                }
            }
            const int idx=tData[t];
            resolve(r.visits[idx],path,vp[idx],preData ? &preData[idx] : nullptr);
        }
        for(int k=0;k<atlas.runs;k++){
            auto &f=flow[k];f.queued=0;
            if(f.volume)f.seconds/=f.volume;
        }
        atlas.cap.assign(atlas.runs,0);
        for(size_t i=0;i<atlas.physical.size();i++){
            const auto& l=atlas.physical[i];auto& f=flow[l.run];
            if(!Kernel::closed(flow,l))atlas.cap[l.run]+=l.capacity;
            const auto& lane=atlas.roads[i];
            if(lane.ready>3600){
                int count=int(std::ceil((lane.ready-3600)*l.capacity/3600));
                f.queued+=std::min(count,4096);
            }
            report.peakQueue=std::max(report.peakQueue,f.queued);
        }
        for(int k=0;k<atlas.runs;k++){
            auto& f=flow[k];
            float load=float(f.volume+f.microVehicles*3+f.queued)/float(std::max(atlas.cap[k],1));
            f.density=std::min(6.f,.61f*f.density+.39f*load);
            if(f.queued>0 && !f.passes && !f.open)report.trapped++;
        }
        report.active=int(r.travelling.size());report.arrived+=r.released;
        report.abandoned=r.cancelled;
    }
};
}
extern "C" int32_t fel_atlas_assign(FelAtlas *atlas,FelRoll *r,const FelDoor *doors,int32_t n,
                                    FelStream *flow,int32_t runs,const FelStop *stops,FelBoard *reports,
                                    int32_t m,FelFlowResult *out) try {
    // Regional rail can carry passengers in a city with no local register.
    // A nonempty or partially rebuilt roll must have complete indexes.
    if(!atlas || !atlas->stamp || !r || !out || (n && !doors) || (m && !stops) ||
       (!r->bound && (n || r->size || !r->visits.empty() || !r->drivers.empty())) ||
       runs!=atlas->runs || n!=int(r->members.size()) || (runs && !flow) ||
       (m && !reports) || n!=int(atlas->search.size()) || m!=atlas->nstops)return 0;
    mobility::Hour h={*atlas,*r,doors,stops,reports,flow,*out,n};
    h.run();
    const int ledger=out->walk+out->cycle+out->privateTrips+out->riding+out->invalid+out->promoted;
    return ledger==out->requested && out->failed==0 && atlas->calls.size()<=1048576?1:-1;
} catch(const std::bad_alloc&) { return 0; }
