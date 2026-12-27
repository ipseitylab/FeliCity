#include "CivicCore.h"
#include <algorithm>
#include <cstdint>
#include <cmath>
#include <limits>
#include <new>
#include <vector>

namespace {
struct Edge {
    int64_t free;
    int to,next;
};
struct Routing {
    const int n,src,dst;
    std::vector<int> heads,level,queue,cursor,walk,parent;
    std::vector<Edge> arcs;
    int iterations=0;
    explicit Routing(int count,size_t maximum):n(count+2),src(count),dst(count+1),
        heads(n,-1),level(n),queue(n),cursor(n),walk(n),parent(n){arcs.reserve(maximum*2);}
    int link(int u,int v,int64_t cap,bool both=false) {
        if(cap<=0 || u==v)return -1;
        int i=int(arcs.size());
        arcs.push_back({cap,v,heads[u]});heads[u]=i;
        arcs.push_back({both?cap:0,u,heads[v]});heads[v]=i+1;
        return i;
    }
    bool bfs() {
        std::fill(level.begin(),level.end(),-1);
        int head=0,tail=1;level[src]=0;queue[0]=src;
        while(head<tail) {
            int node=queue[head++];
            if(level[dst]>=0 && level[node]>=level[dst])break;
            for(int j=heads[node];j>=0;j=arcs[j].next){
                const auto& e=arcs[j];
                if(e.free>0 && level[e.to]==-1){level[e.to]=level[node]+1;queue[tail++]=e.to;}
            }
        }
        return level[dst]!=-1;
    }
    // Iterative blocking flow. No recursion in long radial feeder networks.
    int64_t distribute(int64_t target) {
        int64_t sent=0;
        for(int attempt=0;sent<target && attempt<96 && bfs();attempt++) {
            ++iterations;cursor=heads;
            int step=0;
            walk[0]=src;
            while(step>=0){
                const int u=walk[step];
                if(u==dst){
                    int64_t q=target-sent;
                    for(int k=0;k<step;k++)q=std::min(q,arcs[parent[k]].free);
                    int retreat=0;
                    for(int k=step-1;k>=0;k--){
                        int id=parent[k];arcs[id].free-=q;arcs[id^1].free+=q;
                        if(arcs[id].free==0)retreat=k;
                    }
                    sent+=q;
                    if(sent>=target)break;
                    step=retreat;continue;
                }
                int& j=cursor[u];
                while(j>=0 && !(arcs[j].free>0 && level[arcs[j].to]==level[u]+1))j=arcs[j].next;
                if(j<0){level[u]=-1;--step;continue;}
                parent[step]=j;walk[++step]=arcs[j].to;
            }
        }
        return sent;
    }
    int64_t used(int k,int64_t cap)const{return k<0?0:cap-arcs[k].free;}
};
struct Ports {int high=-1,station=-1,local=-1,imported=-1,essential=-1,regular=-1,sale=-1;};
inline int64_t capacity(const FelConduit &e,int type) {
    switch(type){
        case 0:return e.low;
        case 1:return e.water;
        case 2:return e.sewer;
        case 3:return e.heat;
        default:return e.data;
    }
}
inline int64_t needed(int64_t n,int bps){return n+(n*bps+9999)/10000;}
inline int64_t delivered(int64_t n,int bps){return n*10000/(10000+bps);}
}
extern "C" int32_t fel_utility(const FelConduit *lines,int32_t m,FelSupply *points,int32_t n,
                               int32_t type,int64_t *load,FelServiceAudit *audit) try {
    if(m<0 || m>1048576 || n<=0 || n>524288 || !points || !audit || (m && (!lines || !load)) || type<0 || type>4)return 0;
    const bool electric=type==0;
    *audit={};
    Routing flow(electric?2*n:n,size_t(m)*(electric?2:1)+size_t(n)*5);
    std::vector<Ports> sockets(n);
    std::vector<int> ordinary(m),high(electric?m:0);
    int64_t critical=0,regular=0,offers=0,backstop=0,exports=0;
    for(int i=0;i<m;i++){
        const auto& e=lines[i];
        if(unsigned(e.u)>=unsigned(n) || unsigned(e.v)>=unsigned(n) || e.u==e.v)return 0;
        // The residual on a bidirectional edge can reach twice capacity.
        for(const auto q:{e.high,e.low,e.water,e.sewer,e.heat,e.data})
            if(q<0 || q>INT64_MAX/2)return 0;
        ordinary[i]=flow.link(e.u,e.v,capacity(e,type),true);
        if(electric)high[i]=flow.link(e.u+n,e.v+n,e.high,true);
        load[i]=0;
    }
    for(int i=0;i<n;i++){
        auto &p=points[i];auto &v=sockets[i];
        p.peak=p.pressure=0;
        p.injected=p.sourced=p.imported=p.transformed=p.served=p.priorityMet=p.exported=0;
        if(std::min({p.generation,p.local,p.external,p.essential,p.ordinary,p.transformer,p.exportCap})<0 ||
            std::max({p.generation,p.local,p.external,p.essential,p.ordinary,p.transformer,p.exportCap})>1000000000000LL)return 0;
        if(electric) {
            v.high=flow.link(flow.src,i+n,p.generation);
            v.station=flow.link(i+n,i,p.transformer);
        }
        v.local=flow.link(flow.src,i,p.local);
        offers+=p.local+(electric?p.generation:0);backstop+=p.external;exports+=p.exportCap;
        audit->requested+=p.ordinary+p.essential;
    }
    audit->capacity=offers;
    if(!offers && !backstop){
        for(int i=0;i<n;i++)if(points[i].essential || points[i].ordinary)audit->blocked++;
        return 1;
    }
    // Resolve nearest feasible supplier and reserve extra production for pipe and
    // transformer losses. A branch without a source gets no pressure.
    if(backstop)for(int i=0;i<n;i++) {
        auto &p=points[i];sockets[i].imported=flow.link(flow.src,electric?i+n:i,p.external);
    }
    flow.bfs();
    std::vector<int> factor(n);
    for(int i=0;i<n;i++){
        const int hops=flow.level[i];auto& p=points[i];auto& v=sockets[i];
        if(hops<0){audit->blocked+=p.essential+p.ordinary>0;continue;}
        audit->shortestSupply=std::max(hops,audit->shortestSupply);
        const int rate=type==0?14:type==1?5:type==3?46:0;
        int cost=std::min(1600,rate*std::max(0,hops-1));
        factor[i]=cost;
        p.pressure=std::max(0.18f,1.f-.011f*std::max(0,hops-1));
        const int64_t k=needed(p.essential,cost);
        if(k)v.essential=flow.link(i,flow.dst,k);
        critical+=k;regular+=needed(p.ordinary,cost);
    }
    // Local supply first, utility imports only cover actual shortfalls.
    auto imports=[&](bool enabled) {
        if(!backstop)return;
        for(int i=0;i<n;i++){
            const int k=sockets[i].imported;
            if(k<0)continue;
            flow.arcs[k].free=enabled?points[i].external-flow.arcs[k^1].free:0;
        }
    };
    imports(false);
    int64_t sent=critical?flow.distribute(critical):0;
    if(sent<critical && backstop){imports(true);sent+=flow.distribute(critical-sent);imports(false);}
    for(int i=0;i<n;i++)if(points[i].ordinary)
        sockets[i].regular=flow.link(i,flow.dst,needed(points[i].ordinary,factor[i]));
    int64_t supplied=regular?flow.distribute(regular):0;
    if(supplied<regular && backstop){imports(true);supplied+=flow.distribute(regular-supplied);imports(false);}
    int64_t sold=0;
    // Imports are closed here. Demand served by another island's imports
    // says nothing about the local capacity still connected to an exit.
    if(exports && offers && (backstop || offers>supplied+sent)){
        for(int i=0;i<n;i++)if(points[i].exportCap)
            sockets[i].sale=flow.link(electric?i+n:i,flow.dst,points[i].exportCap);
        sold=flow.distribute(exports);
    }
    imports(true);
    for(int i=0;i<n;i++){
        auto &p=points[i];const auto& v=sockets[i];const int loss=factor[i];
        p.injected=flow.used(v.high,p.generation);
        p.transformed=flow.used(v.station,p.transformer);
        p.sourced=flow.used(v.local,p.local);
        p.imported=flow.used(v.imported,p.external);
        p.priorityMet=delivered(flow.used(v.essential,needed(p.essential,loss)),loss);
        p.served=delivered(flow.used(v.regular,needed(p.ordinary,loss)),loss);
        p.exported=flow.used(v.sale,p.exportCap);
        audit->injected+=p.injected+p.sourced;
        audit->imported+=p.imported;audit->exported+=p.exported;
        audit->consumed+=p.served+p.priorityMet;
        if(p.ordinary+p.essential>0)p.pressure*=std::min(1.f,float(p.served+p.priorityMet)/float(p.ordinary+p.essential));
    }
    for(int i=0;i<m;i++){
        auto &e=lines[i];
        int64_t cap=capacity(e,type);
        int64_t actual=flow.used(ordinary[i],cap);
        float peak=cap>0?float(std::abs(actual))/float(cap):0;
        if(electric && e.high>0){
            int64_t power=flow.used(high[i],e.high);
            peak=std::max(peak,float(std::abs(power))/float(e.high));
            actual+=power;
        }
        load[i]=actual;
        points[e.u].peak=std::max(points[e.u].peak,peak);points[e.v].peak=std::max(points[e.v].peak,peak);
        if(peak>.99999f)++audit->saturated;
    }
    audit->iterations=flow.iterations;
    audit->networkLoss=audit->injected+audit->imported-audit->consumed-audit->exported;
    return audit->networkLoss>=0 && audit->consumed<=audit->requested && audit->injected+audit->imported==sent+supplied+sold?1:-1;
} catch(const std::bad_alloc&) {
    return 0;
}
