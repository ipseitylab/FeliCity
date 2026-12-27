#pragma once
// One directed lane kernel per fleet class. A vehicle may use the quick reverse
// search only when all of its turns, including any weaving, remain attainable.
struct FelCarrier {
    mobility::Kernel network;
    std::vector<FelConnection> edges;
    int runs=0;
    bool ready=true;
};
extern "C" FelCarrier *fel_carrier_create(const FelLaneState *lanes,int32_t n,const FelConnection *arcs,int32_t m,int32_t runs,int64_t limit)  try {
    if((n && !lanes) || (m && !arcs) || n<0 || n>1500000 || m<0 || m>5000000 || runs<0 || runs>400000 || limit<0 || limit>320000000)return nullptr;
    for(int i=0;i<n;i++)if(!mobility::validLane(lanes[i]) || unsigned(lanes[i].run)>=unsigned(runs))return nullptr;
    for(int i=0;i<m;i++)if(!mobility::validConnection(arcs[i]) || unsigned(arcs[i].to)>=unsigned(n) || unsigned(arcs[i].from)>=unsigned(n))return nullptr;
    auto c=std::make_unique<FelCarrier>();
    auto &k=c->network;
    c->runs=runs;k.reset(runs,false);
    std::vector<int> key(n,-1);
    for(int i=0;i<n;i++)if(lanes[i].access)key[i]=k.append(lanes[i]);
    for(int i=0;i<m;i++) {
        auto &e=arcs[i];
        if(key[e.from]<0 || key[e.to]<0)continue;
        k.connect(key[e.from],key[e.to],int(c->edges.size()),e);
        c->edges.push_back(e);
    }
    k.setLimit(limit);
    return c.release();
} catch(const std::bad_alloc&) { return nullptr; }
extern "C" void fel_carrier_destroy(FelCarrier *p){delete p;}
extern "C" int64_t fel_carrier_size(const FelCarrier *p) {
    return p?int64_t(p->network.footprint()+p->edges.capacity()*sizeof(FelConnection)):0;
}
extern "C" void fel_carrier_warm(FelCarrier *c,const int32_t *goals,int32_t n)  try {
    if(!c || !goals || n<1 || n>65536)return;
    for(int i=0;i<n;i++)if(unsigned(goals[i])<unsigned(c->runs))c->network.mark(goals[i],1);
    c->network.prepare();
} catch(const std::bad_alloc&) { if(c)c->ready=false; }
extern "C" int32_t fel_carrier_route(const FelCarrier *c,const FelStream *flow,int32_t start,int32_t finish,uint32_t fuel,
                                      int32_t *out,int32_t capacity,FelRoadCost *summary)  try {
    if(!out || !c || !c->ready || !summary || capacity<1 || capacity>1024 ||
       unsigned(start)>=unsigned(c->runs) || unsigned(finish)>=unsigned(c->runs))return 0;
    if(flow && (!flow[start].open || !flow[finish].open || ((flow[start].fuelMask|flow[finish].fuelMask)&fuel)))return 0;
    const auto& k=c->network;
    const int first=k.chooseKey(start,1),last=k.chooseKey(finish,1);
    if(first<0 || last<0)return 0;
    thread_local std::vector<int> states;
    states.clear();
    const auto metric=k.column(last);
    if(metric) {
        int cursor=k.distance(first,last).start;
        if(cursor<0)return 0;
        while(cursor>=0 && int(states.size())<capacity){
            const auto &l=k.lane[cursor];
            if(mobility::Kernel::closed(flow,l,fuel))break;
            states.push_back(cursor);
            if(l.run==finish && l.access!=2)break;
            float best=1e12f;int chosen=-1;
            for(const auto &e:k.next[cursor]){
                auto &exit=k.lane[e.state];
                if(metric[e.state]>=metric[cursor] || mobility::Kernel::closed(flow,exit,fuel))continue;
                float impedance=1;
                if(flow){
                    const auto &v=flow[exit.run];
                    float load=std::min(2.4f,v.density);
                    impedance+=.15f*load*load*load*load+.36f*v.friction;
                }
                float cost=float(metric[e.state])+float(e.seconds)*impedance;
                if(cost<best){best=cost;chosen=e.state;}
            }
            cursor=chosen;
        }
        if(!states.empty() && (k.lane[states.back()].run!=finish || k.lane[states.back()].access==2))states.clear();
    }
    if(states.empty() && k.path(first,last,flow,&states,fuel).start<0)return 0;
    if(states.empty() || int(states.size())>capacity)return 0;
    FelRoadCost result={};
    for(int i=0;i<int(states.size());i++){
        const auto &l=k.lane[states[i]];
        out[i]=l.run;
        const float fraction=(i==0 || i+1==int(states.size()))?.5f:1.f;
        float impedance=1;
        if(flow){
            const auto &v=flow[l.run];float load=std::min(2.4f,v.density);
            impedance+=.15f*load*load*load*load+.36f*v.friction;
        }
        result.seconds+=l.seconds*impedance*fraction;
        result.metres+=int(l.length*fraction);
        if(i+1<int(states.size())) {
            const auto &b=k.lane[states[i+1]];
            if(b.road!=l.road)result.toll+=b.toll;
            const FelConnection *best=nullptr;
            for(const auto &e:k.next[states[i]])if(e.state==states[i+1]) {
                const auto &arc=c->edges[e.arc];
                if(!best || arc.seconds<best->seconds)best=&arc;
            }
            if(!best)return 0;
            result.metres+=int(best->distance);result.seconds+=best->seconds;
        }
    }
    result.count=int(states.size());*summary=result;
    return result.count;
} catch(const std::bad_alloc&) { return 0; }
