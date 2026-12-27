#pragma once
#include <algorithm>
#include <array>
#include <numeric>
#include <queue>
#include <vector>
#include <span>
#include <cstdint>

namespace mobility {
// A directed two-hop cover of the pedestrian graph. A label (hub,d)
// describes an actual shortest path, in the same integer half-seconds
// as RouteColumn. A graph may have asymmetric crossing delays. Distinct
// inbound and outbound labels preserve those delays.
class WalkLabels {
    struct Entry {uint16_t hub,cost;};
    struct Side {
        std::vector<uint32_t> offsets;
        std::vector<uint16_t> hubs;
        std::vector<uint16_t> costs;
        size_t bytes()const{return offsets.capacity()*4+hubs.capacity()*2+costs.capacity()*2;}
        void pack(const std::vector<std::vector<Entry>>& src,const std::vector<std::vector<int>>& groups){
            offsets.reserve(groups.size()+1);offsets.push_back(0);
            // A sidewalk entrance may cover several equivalent end states.
            // Collapse their sorted labels by taking the exact per-hub
            // minimum at this portal. No per-trip Cartesian product remains.
            std::vector<Entry> tmp;
            for(const auto& group:groups) {
                tmp.clear();
                for(int i:group)tmp.insert(tmp.end(),src[i].begin(),src[i].end());
                if(group.size()>1)std::sort(tmp.begin(),tmp.end(),[](Entry a,Entry b) {return a.hub<b.hub;});
                const uint32_t base=offsets.back();
                for(auto e:tmp){
                    if(hubs.size()>base && hubs.back()==e.hub){
                        costs.back()=std::min(costs.back(),e.cost);
                    }else{hubs.push_back(e.hub);costs.push_back(e.cost);}
                }
                offsets.push_back(uint32_t(hubs.size()));
            }
            hubs.shrink_to_fit();
            costs.shrink_to_fit();
        }
    };
    Side from,to;
    // Choose likely shared hubs first. Spatial partitioning changes only
    // construction cost, never the reachability or cost of a path.
    template<class G>
    static std::vector<int> separators(const G& g) {
        int n=int(g.lane.size());
        std::vector<int> work(n),order,member(n);
        std::iota(work.begin(),work.end(),0);
        order.reserve(n);
        auto degree=[&](int a){return g.next[a].size()+g.reverse[a].size();};
        auto byDegree=[&](int a,int b){return degree(a)==degree(b)?a<b:degree(a)>degree(b);};
        auto divide=[&](auto&& self,int start,int end,int depth)->void{
            if(end<=start)return;
            auto lo=work.begin()+start,hi=work.begin()+end;
            if(end-start<23){
                std::sort(lo,hi,byDegree);
                order.insert(order.end(),lo,hi);return;
            }
            auto value=[&](int k){return (depth&1)?g.lane[k].z:g.lane[k].x;};
            int mid=(start+end)/2;
            std::nth_element(lo,work.begin()+mid,hi,[&](int a,int b){
                return value(a)==value(b)?a<b:value(a)<value(b);
            });
            for(int j=mid;j<end;++j)member[work[j]]=1;
            auto cut=std::partition(lo,work.begin()+mid,[&](int a) {
                for(auto e:g.next[a])if(member[e.state])return false;
                for(auto e:g.reverse[a])if(member[e.state])return false;
                return true;
            });
            for(int j=mid;j<end;++j)member[work[j]]=0;
            std::sort(cut,work.begin()+mid,byDegree);
            order.insert(order.end(),cut,work.begin()+mid);
            self(self,start,int(cut-work.begin()),depth+1);
            self(self,mid,end,depth+1);
        };
        divide(divide,0,n,0);
        return order;
    }
public:
    explicit operator bool()const noexcept {return !from.offsets.empty();}
    size_t bytes()const{return from.bytes()+to.bytes();}
    int distance(int source,int target)const noexcept{
        if(source==target)return 0;
        const uint32_t a0=from.offsets[source],a1=from.offsets[source+1];
        const uint32_t b0=to.offsets[target],b1=to.offsets[target+1];
        const uint16_t *ah=from.hubs.data()+a0,*ac=from.costs.data()+a0;
        const uint16_t *bh=to.hubs.data()+b0,*bc=to.costs.data()+b0;
        const size_t na=a1-a0,nb=b1-b0;
        size_t i=0,j=0;
        int best=None;
        while(i<na && j<nb) {
            const uint16_t ha=ah[i],hb=bh[j];
            if(ha==hb){
                const int sum=int(ac[i])+int(bc[j]);
                if(sum<best)best=sum;
            }
            i+=(ha<=hb);
            j+=(hb<=ha);
        }
        return best;
    }
    template<class G>
    bool install(const G& g,size_t limit) {
        const int n=int(g.lane.size());
        if(n==0 || n>=None || size_t(n)*16>limit)return false;
        using Book=std::vector<std::vector<Entry>>;
        Book outgoing(n),incoming(n);
        const auto order=separators(g);
        size_t count=0;
        std::vector<uint16_t> costs(n,None),prior(n,None);
        std::vector<int> dirty;
        dirty.reserve(std::min(n,4096));
        using Pair=std::pair<int,int>;
        std::array<std::vector<Pair>,256> bins;
        std::priority_queue<Pair,std::vector<Pair>,std::greater<Pair>> far;
        auto scan=[&](int hub,const auto& graph,Book& labels,const Book& opposite) {
            const int root=order[hub];
            const auto& opp=opposite[root];
            int minPrior=None;
            for(auto e:opp){
                prior[e.hub]=e.cost;
                if(int(e.cost)<minPrior)minPrior=int(e.cost);
            }
            const bool hasOpp=!opp.empty();
            dirty.clear();
            int active=0,now=0;
            auto relax=[&](int v,int t) {
                if(t>=costs[v] || t>=None)return;
                if(costs[v]==None)dirty.push_back(v);
                costs[v]=uint16_t(t);
                if(t-now<256){bins[t&255].emplace_back(t,v);++active;}
                else far.emplace(t,v);
            };
            relax(root,0);
            bool ok=true;
            while(active || !far.empty()){
                if(!active)now=std::max(now,far.top().first);
                while(!far.empty() && far.top().first<=now){
                    auto z=far.top();far.pop();
                    if(costs[z.second]==z.first){bins[now&255].push_back(z);++active;}
                }
                auto& work=bins[now&255];
                while(!work.empty()){
                    auto [t,k]=work.back();work.pop_back();--active;
                    if(t!=costs[k])continue;
                    // Labels are inserted in a stable rank order. Prune a
                    // path only when a previous exact witness exists.
                    if(hasOpp && t>=minPrior){
                        bool visited=false;
                        for(auto e:labels[k])if(int(prior[e.hub])+int(e.cost)<=t){visited=true;break;}
                        if(visited)continue;
                    }
                    labels[k].push_back({uint16_t(hub),uint16_t(t)});
                    if((++count)*4+8*(n+1)>limit){ok=false;break;}
                    for(auto e:graph[k])relax(e.state,t+e.seconds);
                }
                if(!ok)break;
                ++now;
            }
            if(!ok){
                for(auto& b:bins)b.clear();
                while(!far.empty())far.pop();
            }
            for(auto e:opp)prior[e.hub]=None;
            for(int k:dirty)costs[k]=None;
            return ok;
        };
        for(int hub=0;hub<n;hub++){
            if(!scan(hub,g.next,incoming,outgoing))return false;
            if(!scan(hub,g.reverse,outgoing,incoming))return false;
        }
        from.pack(outgoing,g.portals);to.pack(incoming,g.portals);
        return true;
    }
};
}
