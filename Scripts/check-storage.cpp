// Standalone C++20 storage invariants, built independently of the UI.
#include "RouteColumns.hpp"
#include "SnapshotSlab.hpp"
#include <array>
#include <cassert>
#include <cstdio>
#include <numeric>
#include <random>

using namespace mobility;

static void columns() {
    std::vector<uint16_t> input(65536);
    std::iota(input.begin(),input.end(),0);
    std::mt19937 rng(0xacedface);
    size_t checks=0,bytes=0;
    RouteColumn encoded;
    for(int width=1;width<=16;width++) {
        uint32_t unavailable=(1u<<width)-1;
        std::vector<uint16_t> raw(input);
        for(auto& v:raw) v=v==None || v==unavailable?None:uint16_t(v%unavailable);
        std::shuffle(raw.begin(),raw.end(),rng);
        // Exhaust every bit offset, the largest finite duration, and the sentinel.
        raw[0]=unavailable-1;raw[1]=None;
        for(int tail=0;tail<16;tail++) {
            auto part=std::span(raw).first(raw.size()-tail);
            encoded.encode(part);
            auto view=encoded.view();
            assert(view.stride==uint32_t(width));
            assert(encoded.bytes()==(width*part.size()+7)/8+3);
            for(size_t i=0;i<part.size();i++)assert(view[i]==part[i]);
            checks+=part.size();bytes+=encoded.bytes();
        }
    }
    encoded.encode(input);
    for(size_t i=0;i<input.size();i++)assert(encoded.view()[i]==i);
    std::printf("Exact half-second fields: %zu values, all 65536 codes, 1...16 bits, %zu payload bytes\n",
                checks+input.size(),bytes);
    struct Edge {int x,y;};
    std::vector<Edge> arcs{{0,2},{2,5},{0,3},{4,0},{2,3}};
    Neighbors<int> adj;
    adj.install(6,arcs,[](Edge e){return e.x;},[](Edge e){return e.y;});
    assert(adj[0].size()==2 && adj[0][1]==3 && adj[1].empty() && adj[5].empty());
    assert(adj[2].size()==2 && adj[2][0]==5);
}

static void snapshots() {
    struct Account {std::array<uint64_t,16> fields;};
    static_assert(sizeof(Account)==128);
    using Accounts=felicity::SnapshotSlab<Account>;
    constexpr size_t n=1'246'507;
    Accounts data;
    data.reserve(n+n/32);
    data.resize(n);
    for(size_t i=0;i<n;i++)data[i].fields[i%16]=1+i;
    Accounts copy=data;
    for(size_t i=0;i<n;i+=997)copy[i].fields.fill(200);
    for(size_t i=0;i<n;i++)assert(data[i].fields[i%16]==i+1);
    for(size_t i=0;i<n;i+=83)data[i].fields.fill(0);
    for(size_t i=0;i<n;i++)assert(copy[i].fields[i%16]==(i%997==0?200:i+1));
    const size_t reduced=n-4361;
    data.resize(reduced);data.shrink_to_fit();data.resize(n);
    for(size_t i=0;i<reduced;i++)assert(data[i].fields[i%16]==(i%83==0?0:i+1));
    for(size_t i=reduced;i<n;i++)for(auto v:data[i].fields)assert(v==0);
    data.resize(0);data.shrink_to_fit();assert(data.capacity()==0);
    std::printf("Snapshot isolation: %zu independent accounts, unaligned tail, copy/grow/shrink passed\n",n);
}
int main(){columns();snapshots();}
