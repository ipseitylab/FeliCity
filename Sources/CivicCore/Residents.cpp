#include "CivicCore.h"
#include "SnapshotSlab.hpp"
#include "Accounts.hpp"
#include <algorithm>
#include <atomic>
#include <memory>
#include <new>
#include <array>
#include <climits>
#include <cmath>
#include <cstring>
#include <dispatch/dispatch.h>
#include <numeric>
#include <vector>
#include <unordered_map>
#include <unordered_set>
#include <utility>

namespace {
// Exceptions may not unwind through libdispatch. Finish the synchronous
// group, then signal failure on the caller's C++ stack.
void parallelApply(size_t count,void *context,void (*work)(void*,size_t)) {
    struct Batch {void *context;void (*work)(void*,size_t);std::atomic_bool failed{false};};
    Batch job{context,work};
    dispatch_apply_f(count,DISPATCH_APPLY_AUTO,&job,[](void *p,size_t i) noexcept {
        auto& batch=*static_cast<Batch*>(p);
        if(batch.failed.load(std::memory_order_relaxed))return;
        try {batch.work(batch.context,i);}
        catch(...) {batch.failed.store(true,std::memory_order_relaxed);}
    });
    if(job.failed.load())throw std::bad_alloc();
}
constexpr int Rows=256, MaxPeople=FEL_POPULATION_LIMIT;
static_assert(MaxPeople%Rows==0 && MaxPeople<=(INT_MAX-64)/3);
enum Column { ID, Household, Home, Job, Age, Cash, Health, Degree, Activity, Destination, Route, Day, Tile, Local, Log };
struct alignas(64) Page {
    int32_t header[256]={};
    int32_t column[15][Rows]={};
};
static_assert(sizeof(Page)==16384 && offsetof(Page,column)==1024);
static_assert(sizeof(FelCard)==128 && sizeof(FelVisit)==32);
constexpr Column wire[8]={ID,Home,Job,Age,Cash,Degree,Health,Day};
using ResidentRow=std::array<int32_t,std::size(wire)>;
static_assert(sizeof(ResidentRow)==32);

inline uint32_t hash32(uint32_t a) noexcept {
    a=(a^(a>>16))*0x7feb352dU;
    a=(a^(a>>15))*0x846ca68bU;
    return a^(a>>16);
}
inline float random01(uint32_t v) noexcept {
    return float(hash32(v)>>8)*0x1p-24f;
}
inline int capMoney(int64_t n) noexcept {
    return int(std::clamp<int64_t>(n,INT32_MIN,INT32_MAX));
}
struct Club {
    std::vector<int> homes,employees;
    bool reorderHomes=false,reorderStaff=false;
    int code=0,capacity=0,used=0;
    // Actual adult qualifications by home. Kept with the member index,
    // never recomputed by walking the entire city to draw a heat map.
    std::array<int,5> educationBands{};
    int eBikes=0,workforce=0;
    std::array<uint64_t,8> reserved={};
    bool taken(int bay) const {
        return unsigned(bay)>=unsigned(capacity) || (reserved[bay>>6] & (UINT64_C(1)<<(bay&63)));
    }
    bool book(int k,bool value){
        if(unsigned(k)>=unsigned(capacity) || taken(k)==value)return false;
        auto &word=reserved[k>>6];const uint64_t bit=UINT64_C(1)<<(k&63);
        if(value){word|=bit;++used;}else{word&=~bit;--used;}
        return true;
    }
    void clearBays() {used=0;reserved.fill(0);}
    int vacancy(int first) const {
        if(used>=capacity || !capacity)return -1;
        for(int i=0;i<capacity;i++){
            int k=(first+i)%capacity;
            if(!taken(k))return k;
        }
        return -1;
    }
};
struct Reference {
    // 65,536 sites, at most 10,000 residents or staff per site.
    // Each signed field also admits the detached sentinel (-1).
    int home:17=-1;
    int domestic:15=-1;
    int worker:17=-1;
    int payroll:15=-1;
};
static_assert(sizeof(Reference)==8);
struct Settlement {
    int home,work,degree,wage,tax,shopping,lease,purchasing,morale,wellness;
    uint8_t cover;
};
struct alignas(64) Result {
    std::vector<int> expired,retired,expecting,seeking,patients;
    std::vector<FelVisit> visits;
    std::vector<Settlement> settlements;
    struct Change {int home,before,after,bike,workforce;};
    std::vector<Change> credentials;
    FelCycle stats={};
    void clear(){
        expired.clear();patients.clear(); retired.clear(); expecting.clear(); seeking.clear(); visits.clear();settlements.clear();credentials.clear();
        stats={};
    }
};
struct Employment {
    int component;
    std::vector<int> available;
};
}

struct FelRoll {
    felicity::SnapshotSlab<Page> pages;
    felicity::SnapshotSlab<felicity::Account> cards;
    felicity::SnapshotSlab<felicity::LifeEvents> events;
    felicity::SnapshotSlab<FelStudy> studies;
    felicity::SnapshotSlab<Reference> refs;
    std::vector<Club> members;
    std::vector<int> fast;
    // A dense serial range fits in the same table as the hash index.
    // Address it directly until a sparse ID requires probing. No saved
    // identifier can force an allocation proportional to its value.
    felicity::SnapshotSlab<int> keys;
    bool directKeys=true;
    std::unordered_map<int,int> sparse;
    // Negative keys belong to the street network, outside building bitmaps.
    // This index is derived from resident cards and follows the snapshot.
    std::unordered_set<int64_t> curbBays;
    std::vector<Result> results;
    std::vector<FelVisit> visits;
    std::vector<FelDeparture> leaving;
    int size=0,sick=0,skilled=0,displaced=0,workingAge=0;
    std::vector<int> travelling,drivers,onDuty;
    int released=0,cancelled=0;
    int64_t funds=0;
    bool bound=false,checkConnectivity=false,restoreNeedsRepair=false;

    FelRoll()=default;
    // Frame snapshots do not duplicate job queues or capacity retained by workers.
    FelRoll(const FelRoll& other):pages(other.pages),cards(other.cards),events(other.events),studies(other.studies),refs(other.refs),members(other.members),
        fast(other.fast),keys(other.keys),directKeys(other.directKeys),sparse(other.sparse),curbBays(other.curbBays),size(other.size),sick(other.sick),
        skilled(other.skilled),displaced(other.displaced),workingAge(other.workingAge),travelling(other.travelling),drivers(other.drivers),onDuty(other.onDuty),funds(other.funds),bound(other.bound),checkConnectivity(other.checkConnectivity),
        restoreNeedsRepair(other.restoreNeedsRepair){}
    int32_t& at(int i,Column column) {return pages[i>>8].column[column][i&255];}
    int32_t at(int i,Column column) const {return pages[i>>8].column[column][i&255];}
    int program(int i) const {return studies.empty()?0:studies[i].program;}
    FelCard card(int i)const noexcept {
        return cards[i].card(at(i,Household),at(i,Route),at(i,Log),events[i]);
    }
    void loadCard(int i,const FelCard& a) noexcept {
        cards[i]=felicity::Account::from(a);
        std::copy_n(a.events,8,events[i].begin());
        at(i,Household)=a.household;at(i,Route)=a.recentMode;at(i,Log)=a.historyHead;
    }
    void record(int i,int day,int type,int value=0) noexcept {
        auto& head=at(i,Log);
        const auto bits=uint32_t(day&0xfffff)|(uint32_t(type&31)<<20)|(uint32_t(value&127)<<25);
        events[i][(head++)&7]=bits;
        if(head>=0x3fffffff)head=15;
    }
    int position(int id) const {
        if(id<=0 || keys.empty())return -1;
        if(directKeys)return size_t(id)<keys.size()?keys[id]:-1;
        const int mask=int(keys.size()-1);
        int slot=int(hash32(id))&mask;
        while(keys[slot]>=0){
            if(at(keys[slot],ID)==id)return keys[slot];
            slot=(slot+1)&mask;
        }
        return -1;
    }
    int lookup(int id) const {
        if(unsigned(id)<fast.size())return fast[id];
        auto it=sparse.find(id);return it==sparse.end() ? -1:it->second;
    }
    bool book(int64_t bay,bool value){
        if(bay<0)return value?curbBays.insert(bay).second:curbBays.erase(bay)!=0;
        if(bay<4096 || (bay>>12)>INT_MAX)return false;
        int j=lookup(int(bay>>12));
        return j>=0 && members[j].book(int(bay&4095),value);
    }
    bool insert(int i) {
        const int id=at(i,ID);
        if(directKeys) {
            if(size_t(id)>=keys.size() || keys[id]>=0)return false;
            keys[id]=i;
            return true;
        }
        const int mask=int(keys.size()-1);
        int slot=int(hash32(id))&mask;
        while(keys[slot]>=0){
            if(at(keys[slot],ID)==id)return false;
            slot=(slot+1)&mask;
        }
        keys[slot]=i;return true;
    }
    bool makeKeys(int n,int incoming=0){
        int capacity=64;
        while(capacity<n*3/2+2)capacity*=2;
        keys.assign(capacity,-1);
        directKeys=incoming<capacity;
        for(int i=0;directKeys && i<size;i++)directKeys=at(i,ID)<capacity;
        for(int i=0;i<size;i++)if(!insert(i))return false;
        return true;
    }
    void removeKey(int id){
        if(directKeys){keys[id]=-1;return;}
        const int mask=int(keys.size()-1);
        int slot=int(hash32(id))&mask;
        while(keys[slot]>=0 && at(keys[slot],ID)!=id)slot=(slot+1)&mask;
        if(keys[slot]<0)return;
        keys[slot]=-1;
        int next=(slot+1)&mask;
        while(keys[next]>=0){
            const int moved=keys[next];keys[next]=-1;insert(moved);
            next=(next+1)&mask;
        }
    }
    void reserve(int count) {
        if(count<=0)return;
        const size_t n=(count+255)>>8;
        if(n>pages.capacity())pages.reserve(n+n/32+1);
        count=int(std::max(n,pages.size())*Rows);
        if(size_t(count)>cards.capacity())cards.reserve(count+count/32+256);
        if(size_t(count)>events.capacity())events.reserve(count+count/32+256);
        if(size_t(count)>refs.capacity())refs.reserve(count+count/32+256);
        // Reserve all arrays before publishing any new logical row.
        if(!studies.empty() && size_t(count)>studies.capacity())studies.reserve(count);
        if(n>pages.size())pages.resize(n);
        if(size_t(count)>cards.size()){cards.resize(count);events.resize(count);refs.resize(count);}
        if(!studies.empty() && size_t(count)>studies.size())studies.resize(count);
    }
    // Couriers, shoppers and school admissions select a member by ordinal.
    // A swap removal must not silently change those choices on reload. Keep
    // the reverse indexes canonical without scanning every resident per hour.
    void orderMembers(int site){
        auto& club=members[site];
        auto byID=[&](int a,int b){return at(a,ID)<at(b,ID);};
        if(club.reorderHomes){
            auto& rows=club.homes;
            std::sort(rows.begin(),rows.end(),byID);
            for(size_t k=0;k<rows.size();++k)refs[rows[k]].domestic=int(k);
            club.reorderHomes=false;
        }
        if(club.reorderStaff){
            auto& rows=club.employees;
            std::sort(rows.begin(),rows.end(),byID);
            for(size_t k=0;k<rows.size();++k)refs[rows[k]].payroll=int(k);
            club.reorderStaff=false;
        }
    }
    bool suppliesLabor(int i) const {
        return at(i,Age)>=18*365 && at(i,Age)<66*365 && !(cards[i].flags&FEL_OWNER_OPERATOR);
    }
    void setShift(int i,int flags){
        const bool before=suppliesLabor(i);
        cards[i].flags=(cards[i].flags&~(FEL_ON_SHIFT|FEL_OWNER_OPERATOR)) | flags;
        if(bound && refs[i].home>=0)members[refs[i].home].workforce+=suppliesLabor(i)-before;
    }
    void detach(int i,bool employee){
        Reference& ref=refs[i];
        if(employee && ref.worker<0)return;
        if(!employee && ref.home<0)return;
        if(!employee)members[ref.home].workforce-=suppliesLabor(i);
        if(!employee && at(i,Age)>=18*365 && unsigned(at(i,Degree))<5)members[ref.home].educationBands[at(i,Degree)]--;
        if(!employee && at(i,Age)>=18*365 && fel_owner_model(at(i,ID))==9)--members[ref.home].eBikes;
        auto& club=members[employee?ref.worker:ref.home];
        auto& group=employee?club.employees:club.homes;
        int index=employee?ref.payroll:ref.domestic;
        int old=group.back();
        if(old!=i)(employee?club.reorderStaff:club.reorderHomes)=true;
        group[index]=old;
        if(employee)refs[old].payroll=index;
        else refs[old].domestic=index;
        group.pop_back();
        if(employee){ref.worker=-1;ref.payroll=-1;at(i,Job)=0;}
        else{ref.home=-1;ref.domestic=-1;}
    }
    void attachHome(int i,int place,const FelPlace &h,bool indexing=false) {
        auto& dwellers=members[place].homes;
        auto& r=refs[i];r.home=place;r.domestic=int(dwellers.size());
        if(!dwellers.empty() && at(dwellers.back(),ID)>at(i,ID))members[place].reorderHomes=true;
        dwellers.push_back(i);
        members[place].workforce+=suppliesLabor(i);
        if(at(i,Age)>=18*365 && unsigned(at(i,Degree))<5)members[place].educationBands[at(i,Degree)]++;
        if(at(i,Age)>=18*365 && fel_owner_model(at(i,ID))==9)++members[place].eBikes;
        // These columns are derived. Recover them with the address index,
        // without filling in missing persistent fields in a legacy save.
        at(i,Activity)=int(hash32(at(i,ID)*71u)&0xffff);
        at(i,Tile)=h.zone;
        at(i,Local)=int32_t(uint32_t(std::clamp((h.x+16384)*2,0.f,65535.f)) |
                           (uint32_t(std::clamp((h.z+16384)*2,0.f,65535.f))<<16u));
        auto& a=cards[i];
        auto& family=at(i,Household);
        if(indexing){
            if(family<=0 || !a.residence || !a.location)restoreNeedsRepair=true;
            return;
        }
        at(i,Home)=h.id;
        if(family<=0) {
            int n=r.domestic;
            family=n%3 && n>0 ? at(dwellers[n-1],Household):at(i,ID);
        }
        if(!a.residence)a.residence=h.id;
        if(!a.location)a.location=h.id;
    }
    void hire(int i,int site,int place){
        auto &employees=members[site].employees;
        auto &r=refs[i];r.worker=site;r.payroll=int(employees.size());
        if(!employees.empty() && at(employees.back(),ID)>at(i,ID))members[site].reorderStaff=true;
        employees.push_back(i);at(i,Job)=place;
    }
    void erase(int i) {
        book(cards[i].parked,false);
        detach(i,false);detach(i,true);
        workingAge-=(at(i,Age)>=18*365 && at(i,Age)<66*365);
        sick-=at(i,Health)<45;skilled-=at(i,Degree)>=3;displaced-=cards[i].flags&1;
        funds-=at(i,Cash);
        removeKey(at(i,ID));
        int end=size-1;
        if(i!=end) {
            removeKey(at(end,ID));
            for(int c=0;c<15;c++)at(i,Column(c))=at(end,Column(c));
            cards[i]=cards[end];events[i]=events[end];refs[i]=refs[end];
            if(!studies.empty())studies[i]=studies[end];
            auto &r=refs[i];
            if(r.home>=0)members[r.home].homes[r.domestic]=i;
            if(r.worker>=0)members[r.worker].employees[r.payroll]=i;
            insert(i);
        }
        size--;
    }
    // Retain valid destinations first. A remodel, clinic closure or a
    // changed parking module may have shortened one of the stall ranges.
    // Do not let displaced drivers take the slot of a later, valid booking.
    void reassignBays(const std::vector<int>& lost) {
        for(int i:lost) {
            auto& a=cards[i];
            const int h=refs[i].home;
            const int k=h<0?-1:members[h].vacancy(int(a.homeBay&4095));
            if(k>=0 && members[h].book(k,true))
                a.parked=a.homeBay=(int64_t(members[h].code)<<12)+k;
            else a.parked=a.homeBay=0;
        }
    }
    bool rebind(const FelPlace *sites,int n,bool indexing=false) {
        std::vector<int> displacedDrivers;
        std::unordered_set<int64_t> missingBays;
        bound=false;
        curbBays.clear();
        fast.assign(size_t(n)*2+4,-1);sparse.clear();
        members.clear();members.resize(n);
        sick=skilled=displaced=workingAge=0;funds=0;onDuty.clear();
        travelling.clear();drivers.clear();
        restoreNeedsRepair=false;
        int remainingHomes=indexing?size:MaxPeople,remainingPosts=remainingHomes;
        for(int i=0;i<n;i++){
            int id=sites[i].id;
            if(id<=0 || lookup(id)>=0)return false;
            if(unsigned(id)<fast.size())fast[id]=i;
            else sparse[id]=i;
            auto &m=members[i];m.code=id;m.capacity=std::clamp(sites[i].spaces,0,512);
            // Reserve at most one home and one post per person. Counts in
            // a candidate file must not multiply the allocation by n.
            const int homes=std::min(remainingHomes,sites[i].target),posts=std::min(remainingPosts,sites[i].staff);
            m.homes.reserve(homes+4);m.employees.reserve(posts+3);
            remainingHomes-=homes;remainingPosts-=posts;
        }
        for(int i=0;i<size;i++){
            auto& r=refs[i];r={};
            int h=lookup(at(i,Home)),job=lookup(at(i,Job));
            if(h>=0 && members[h].homes.size()>=16384)return false;
            if(job>=0 && members[job].employees.size()>=16384)return false;
            if(h>=0)attachHome(i,h,sites[h],indexing);
            if(job>=0 && (indexing || (h>=0 && sites[job].component==sites[h].component && sites[h].component>0)))
                hire(i,job,sites[job].id);
            else if(!indexing)at(i,Job)=0;
            workingAge+=(at(i,Age)>=18*365 && at(i,Age)<66*365);
            if(cards[i].flags&(FEL_ON_SHIFT|FEL_OWNER_OPERATOR))onDuty.push_back(at(i,ID));
            if(cards[i].due>0)travelling.push_back(at(i,ID));
            if(cards[i].homeBay){
                auto& car=cards[i];
                if(!book(car.parked,true)){
                    // A missing garage or reduced capacity is repairable.
                    // A shared claim on a nonzero key is ambiguous, even
                    // when the original site no longer has a bitmap.
                    if(car.parked<0)return false;
                    if(indexing && car.parked){
                        const int lot=lookup(int(car.parked>>12));
                        if(lot>=0 && (car.parked&4095)<members[lot].capacity)return false;
                        if(!missingBays.insert(car.parked).second)return false;
                    }
                    displacedDrivers.push_back(i);
                }
                drivers.push_back(at(i,ID));
            }
            sick+=at(i,Health)<45;skilled+=at(i,Degree)>=3;displaced+=cards[i].flags&1;funds+=at(i,Cash);
        }
        for(int j=0;j<n;++j)orderMembers(j);
        // Owner sampling uses an offset into this list. New owners append
        // increasing IDs and removals preserve order, but compacted resident
        // rows no longer follow ID order when rebuilding these indexes.
        if(!std::is_sorted(drivers.begin(),drivers.end()))
            std::sort(drivers.begin(),drivers.end());
        // A saved city may be between a street edit and a payroll pass.
        // Leave the wire state untouched until real network components and
        // current parking capacities are supplied in the next planning pass.
        if(!indexing)reassignBays(displacedDrivers);
        else if(!displacedDrivers.empty())restoreNeedsRepair=true;
        checkConnectivity=indexing;
        bound=true;
        return true;
    }
    int make(FelCycle &s,int index,const FelPlace& h,bool baby) {
        if(size>=s.populationCap || s.serial>=INT_MAX-1)return -1;
        if(size_t(size)>=cards.size())reserve(size+1);
        if(size_t(size*3/2+3)>=keys.size() || (directKeys && size_t(s.serial+1)>=keys.size()))
            makeKeys(size+2,s.serial+1);
        const int id=++s.serial,i=size++;
        auto &a=cards[i];a={};events[i]={};refs[i]={};
        if(!studies.empty())studies[i]={};
        int days=baby?0:int(random01(id*12347U)*29000);
        int degree=std::min(std::max(0,days/365-6)/4,int(random01(id*17U)*5));
        int money=baby?0:250000;
        const bool invited=!baby && s.advance && h.sponsored>0;
        if(invited) {
            days=24*365+int(random01(id*971U)*23*365);
            degree=3+int(hash32(uint32_t(id)*733U)&1u);
            money+=std::clamp<int>(h.grant,0,500000);
        }
        for(int c=0;c<15;c++)at(i,Column(c))=0;
        workingAge+=days>=18*365 && days<66*365;
        at(i,ID)=id;at(i,Age)=days;at(i,Health)=95;at(i,Degree)=degree;
        at(i,Cash)=money;at(i,Day)=std::max(0,s.hour/24-1);
        a.happiness=int(1000*h.quality);a.nextDay=s.hour/24;
        attachHome(i,index,h);
        if(days/365>=18 && days/365<=80 && h.spaces>0 && hash32(uint32_t(id))%8u<5u){
            auto& club=members[index];
            int slot=club.vacancy(refs[i].domestic);
            if(slot>=0 && club.book(slot,true)){
                a.homeBay=(int64_t(h.id)<<12)+slot;a.parked=a.homeBay;drivers.push_back(id);
            }
        }
        record(i,s.hour/24,baby?1:2,days/365);
        if(invited)record(i,s.hour/24,19,degree);
        insert(i);skilled+=degree>=3;funds+=money;s.migrantBalance+=money;
        if(baby)s.births++;else s.arrivals++;
        return i;
    }
    void trim(){
        const size_t needed=size_t((size+255)/256);
        if(pages.size()>needed+64) {
            pages.resize(needed);
            cards.resize(needed*Rows);events.resize(needed*Rows);refs.resize(needed*Rows);
            if(!studies.empty())studies.resize(needed*Rows);
            pages.shrink_to_fit();cards.shrink_to_fit();events.shrink_to_fit();refs.shrink_to_fit();
            if(!studies.empty())studies.shrink_to_fit();
        }
        if(keys.size()>size_t(size)*5+1024)makeKeys(size);
        for(size_t i=0;i<pages.size();i++) {
            auto& h=pages[i].header;
            const int used=std::clamp(size-int(i*Rows),0,Rows);
            if(h[0]!=0x52455332 || h[2]!=used){
                h[0]=0x52455332;h[1]=2;h[2]=used;h[3]=int(i);
            }
        }
    }
};

extern "C" FelRoll *fel_roll_create(void) try {return new FelRoll;} catch(const std::bad_alloc&) {return nullptr;}
extern "C" FelRoll *fel_roll_copy(const FelRoll *r) try {return r?new FelRoll(*r):nullptr;} catch(const std::bad_alloc&) {return nullptr;}
extern "C" void fel_roll_destroy(FelRoll *r){delete r;}
extern "C" int32_t fel_roll_count(const FelRoll *r){return r?r->size:0;}
extern "C" int32_t fel_roll_pos(const FelRoll *r,int32_t id){return r?r->position(id):-1;}
extern "C" int32_t fel_roll_card_size(void){return sizeof(FelCard);}
extern "C" int32_t fel_roll_card(const FelRoll *r,int32_t i,FelCard *a){
    if(!r || !a || unsigned(i)>=unsigned(r->size))return 0;
    *a=r->card(i);return 1;
}
extern "C" int64_t fel_roll_bytes(const FelRoll *r){
    if(!r)return 0;
    size_t total=sizeof(FelRoll)+sizeof(Page)*r->pages.capacity()+sizeof(felicity::Account)*r->cards.capacity()+
        sizeof(felicity::LifeEvents)*r->events.capacity()+
        sizeof(Reference)*r->refs.capacity()+sizeof(Club)*r->members.capacity()+sizeof(int)*(r->fast.capacity()+r->keys.capacity())+
        sizeof(int64_t)*r->curbBays.size()+sizeof(void*)*r->curbBays.bucket_count();
    for(auto &c:r->members)total+=sizeof(int)*(c.homes.capacity()+c.employees.capacity());
    for(auto &a:r->results)total+=sizeof(Result)+sizeof(Result::Change)*a.credentials.capacity()+sizeof(Settlement)*a.settlements.capacity()+sizeof(int)*(a.expired.capacity()+a.retired.capacity()+
        a.expecting.capacity()+a.seeking.capacity()+a.patients.capacity())+sizeof(FelVisit)*a.visits.capacity();
    return int64_t(total+sizeof(FelStudy)*r->studies.capacity()+sizeof(FelDeparture)*r->leaving.capacity()+sizeof(FelVisit)*r->visits.capacity()+sizeof(int)*(r->travelling.capacity()+r->drivers.capacity()+r->onDuty.capacity()));
}
extern "C" int32_t fel_roll_read(const FelRoll *r,int32_t i,int32_t n,void *out){
    if(!r || i<0 || n<0 || !out || int64_t(i)+n>r->size)return 0;
    auto *bytes=static_cast<std::byte*>(out);
    for(int j=i;j<i+n;j++){
        ResidentRow row;
        for(size_t k=0;k<row.size();k++)row[k]=r->at(j,wire[k]);
        std::memcpy(bytes+size_t(j-i)*sizeof(row),row.data(),sizeof(row));
    }
    return 1;
}
extern "C" int32_t fel_roll_write(FelRoll *r,int32_t i,int32_t n,const void *data)try {
    if(!r || i<0 || n<0 || !data || i>r->size || int64_t(i)+n>MaxPeople)return 0;
    if(!n)return 1;
    const int count=i+n;
    const int rows=std::max(count,r->size);
    int highest=0;
    bool ordered=true;
    const auto *bytes=static_cast<const std::byte*>(data);
    auto idAt=[&](int j) {
        int32_t id;
        std::memcpy(&id,bytes+size_t(j-i)*sizeof(ResidentRow),sizeof(id));
        return id;
    };
    // Validate every ID before changing the register, including duplicates
    // within this part. The usual increasing case needs no scratch table.
    for(int j=i;j<count;j++) {
        const int id=idAt(j);
        if(id<=0)return 0;
        int previous=r->position(id);
        if(previous>=0 && (previous<i || previous>j))return 0;
        if(id<=highest)ordered=false;
        highest=std::max(highest,id);
    }
    if(!ordered){
        std::vector<int> ids;
        ids.reserve(n);
        for(int j=i;j<count;j++)ids.push_back(idAt(j));
        std::sort(ids.begin(),ids.end());
        if(std::adjacent_find(ids.begin(),ids.end())!=ids.end())return 0;
    }
    r->reserve(count);
    if((size_t(rows*3/2+2)>r->keys.size() || (r->directKeys && size_t(highest)>=r->keys.size()))
       && !r->makeKeys(rows,highest))return 0;
    for(int j=i;j<count;j++) {
        ResidentRow row;
        std::memcpy(row.data(),bytes+size_t(j-i)*sizeof(row),sizeof(row));
        int old=j<r->size?r->at(j,ID):-1;
        if(old>0 && old!=row[0])r->removeKey(old);
        if(j>=r->size)r->size++;
        for(size_t k=0;k<row.size();k++)r->at(j,wire[k])=row[k];
        if(old!=r->at(j,ID)){
            r->insert(j);r->cards[j]={};r->events[j]={};
            if(!r->studies.empty())r->studies[j]={};
            r->at(j,Household)=r->at(j,Route)=r->at(j,Log)=0;
        }
    }
    r->bound=false;
    return 1;
}catch(const std::bad_alloc&){return 0;}
extern "C" int32_t fel_roll_cards(FelRoll *r,int32_t i,int32_t n,void *bytes,int32_t writing)try {
    if(!r || !bytes || i<0 || n<0 || int64_t(i)+n>r->size)return 0;
    auto *data=static_cast<std::byte*>(bytes);
    if(writing) {
        // The Swift archive supplies byte buffers, not necessarily aligned
        // FelCard objects. Validate the whole part before changing any row.
        size_t extra=0;
        for(int k=0;k<n;k++) {
            FelCard candidate;
            std::memcpy(&candidate,data+sizeof(FelCard)*k,sizeof(FelCard));
            if(!felicity::Account::valid(candidate))return 0;
            if(candidate.flags&(FEL_ON_SHIFT|FEL_OWNER_OPERATOR))++extra;
        }
        const size_t need=r->onDuty.size()+extra;
        if(need>r->onDuty.capacity())r->onDuty.reserve(std::max(need,2*r->onDuty.capacity()));
        r->bound=false;
        for(int k=0;k<n;k++) {
            FelCard a;
            std::memcpy(&a,data+sizeof(FelCard)*k,sizeof(FelCard));
            const int row=i+k;
            const bool active=r->cards[row].flags&(FEL_ON_SHIFT|FEL_OWNER_OPERATOR);
            if(!active && (a.flags&(FEL_ON_SHIFT|FEL_OWNER_OPERATOR)))r->onDuty.push_back(r->at(row,ID));
            r->loadCard(row,a);
        }
    }else {
        for(int k=0;k<n;k++) {
            const auto a=r->card(i+k);
            std::memcpy(data+sizeof(FelCard)*k,&a,sizeof(a));
        }
    }
    return 1;
}catch(const std::bad_alloc&){return 0;}
// Credit, supervised work, earliest defence, final deadline. Time in the
// programme counts registered days. A zero deadline allows a retake.
extern "C" FelStudyGoal fel_study_requirements(int32_t program,int32_t researchMasters){
    constexpr FelStudyGoal goals[]={
        {},{240,12,112,0},{120,24,56,0},{60,8,28,0},{240,48,112,168},
        {120,10,56,0},{120,24,56,0}
    };
    if(program==FEL_DOCTORATE && researchMasters)return {180,36,84,140};
    return unsigned(program)<=FEL_PROGRAMS ? goals[program]:FelStudyGoal{};
}
static bool hasResearchMaster(const FelStudy& v){
    return v.award==FEL_RESEARCH_MASTERS || (v.history&FEL_HAS_RESEARCH_MASTERS);
}
static FelStudyGoal requirements(const FelStudy& v){
    return fel_study_requirements(v.program,hasResearchMaster(v));
}
// A player-initiated lookup, never part of the simulation loop. Avoid
// building a second permanent roster of all students for the UI.
extern "C" int32_t fel_roll_classmate(const FelRoll *r,int32_t program,const int32_t *sites,
                                      int32_t count,int32_t actor,int32_t direction){
    if(!r || r->studies.empty() || !sites || count<1 || count>256 ||
       program<1 || program>FEL_PROGRAMS || (direction!=1 && direction!=-1))return 0;
    int row=r->position(actor);
    if(row<0)row=direction<0 ? 0:-1;
    for(int n=0;n<r->size;n++){
        row+=direction;
        if(row<0)row=r->size-1;
        if(row>=r->size)row=0;
        if(r->studies[row].program!=program)continue;
        const auto site=r->cards[row].campus;
        if(site>0 && std::find(sites,sites+count,site)!=sites+count)return r->at(row,ID);
    }
    return 0;
}
extern "C" int32_t fel_roll_studying(const FelRoll *r){return r && !r->studies.empty();}
extern "C" int32_t fel_roll_studies(FelRoll *r,int32_t row,int32_t count,void *bytes,int32_t writing)try {
    static_assert(sizeof(FelStudy)==8);
    if(!r || row<0 || count<1 || !bytes || int64_t(row)+count>r->size)return 0;
    auto* data=static_cast<std::byte*>(bytes);
    if(writing){
        for(int k=0;k<count;k++){
            FelStudy v;
            std::memcpy(&v,data+k*sizeof(v),sizeof(v));
            const auto target=requirements(v);
            if(v.program>FEL_PROGRAMS || v.award>FEL_PROGRAMS || v.credits>target.credits ||
               v.practice>target.practice || v.days>std::max(target.minDays,target.maxDays) ||
               v.grant>4000 || (v.grant && !v.program) || (v.history&64) ||
               ((v.history&FEL_PHD_EXPIRED) && v.program==FEL_DOCTORATE) ||
               ((v.history || v.award || v.program>FEL_BACHELOR) && r->at(row+k,Degree)!=4))return 0;
        }
        if(r->studies.empty())r->studies.resize(r->cards.size());
        std::memcpy(&r->studies[row],data,count*sizeof(FelStudy));
    }else{
        if(r->studies.empty())return 0;
        std::memcpy(data,&r->studies[row],count*sizeof(FelStudy));
    }
    return 1;
}catch(const std::bad_alloc&){return 0;}
extern "C" int32_t fel_roll_restore_indexes(FelRoll *r,const FelPlace *sites,int n)try {
    if(!r || n<0 || n>65536 || (n>0 && !sites))return 0;
    for(int i=0;i<n;++i) {
        if(sites[i].target<0 || sites[i].target>16384 || sites[i].staff<0 || sites[i].staff>16384 ||
           !std::isfinite(sites[i].x) || !std::isfinite(sites[i].z))return 0;
    }
    return r->rebind(sites,n,true);
}catch(const std::bad_alloc&){return 0;}
extern "C" int32_t fel_roll_taken(const FelRoll *r,int64_t bay){
    if(!r || !r->bound)return 0;
    if(bay<0)return r->curbBays.contains(bay);
    if(bay<4096 || (bay>>12)>INT_MAX)return 0;
    const int j=r->lookup(int(bay>>12));
    return j>=0 && r->members[j].taken(int(bay&4095));
}
extern "C" int32_t fel_roll_filled(const FelRoll *r,int32_t id) {
    int j=r && r->bound?r->lookup(id):-1;
    return j>=0?r->members[j].used:0;
}
// A zero key cancels a pending movement and recovers the vehicle to an available
// home stall. Negative keys name measured curb positions in the detailed fleet.
extern "C" int32_t fel_roll_hold_bay(FelRoll *r,int32_t id,int64_t bay) try {
    if(!felicity::Account::validBay(bay))return 0;
    int i=r && r->bound?r->position(id):-1;
    if(i<0 || !r->cards[i].homeBay)return 0;
    auto &a=r->cards[i];
    if(a.parked==bay && bay!=0)return 1;
    if(bay==0) {
        int h=r->refs[i].home;
        if(h<0)return 0;
        auto &club=r->members[h];
        // Retrying a cancellation must not move an already recovered car.
        if(a.parked>0 && (a.parked>>12)==club.code && (a.parked&4095)<club.capacity)return 1;
        int slot=club.vacancy(int(a.homeBay&4095));
        if(slot<0){
            r->book(a.parked,false);
            if(r->checkConnectivity)r->restoreNeedsRepair=true;
            a.parked=a.homeBay=0;return 1;
        }
        bay=(int64_t(club.code)<<12)+slot;
    }
    if(!r->book(bay,true))return 0;
    r->book(a.parked,false);
    a.parked=bay;
    return 1;
}catch(const std::bad_alloc&){return 0;}
extern "C" int32_t fel_roll_parking_audit(const FelRoll *r)  try {
    if(!r || !r->bound)return 0;
    std::vector<std::array<uint64_t,8>> used(r->members.size());
    std::vector<int64_t> street;
    for(int id:r->drivers) {
        int i=r->position(id);
        if(i<0 || !r->cards[i].homeBay)continue;
        int64_t bay=r->cards[i].parked;
        if(bay<0){
            if(!r->curbBays.contains(bay))return 0;
            street.push_back(bay);continue;
        }
        int j=r->lookup(int(bay>>12)),k=int(bay&4095);
        if(j<0 || k>=r->members[j].capacity)return 0;
        auto &word=used[j][k>>6];uint64_t flag=UINT64_C(1)<<(k&63);
        if(word&flag)return 0;
        word|=flag;
    }
    for(size_t k=0;k<used.size();k++)if(used[k]!=r->members[k].reserved)return 0;
    if(street.size()!=r->curbBays.size())return 0;
    std::sort(street.begin(),street.end());
    return std::adjacent_find(street.begin(),street.end())==street.end();
} catch(const std::bad_alloc&) { return 0; }
extern "C" int32_t fel_roll_civic(FelRoll *r,int32_t actor,int32_t price,int32_t day,int32_t kind) {
    if(!r || price<0 || day<0 || kind<20 || kind>22)return 0;
    const int i=r->position(actor);
    if(i<0)return 0;
    const int due=std::min(std::max(0,r->at(i,Cash)),price);
    if(due<price && kind!=20)return 0;
    r->at(i,Cash)-=due;r->funds-=due;
    r->record(i,day,kind,std::min(127,due/100));
    return due;
}
// Dwell at the resident's current location, without fabricating a travel
// event or moving a passenger already committed to an actual route.
extern "C" int32_t fel_roll_stay(FelRoll *r,int32_t actor,int32_t release_hour) {
    const int i=r?r->position(actor):-1;
    if(i<0 || release_hour<=0 || release_hour>50010000)return 0;
    auto& a=r->cards[i];
    if((a.flags&2) || a.due>0 || r->at(i,Destination))return 0;
    if(!(a.flags&FEL_CARD_STAY) || a.status<release_hour)a.status=release_hour;
    a.flags|=FEL_CARD_STAY;
    return 1;
}
// Insert optional journeys only after regular school and work assignments.
// The destination field also prevents two venues from booking one person.
// A bounded sample keeps invitations independent of the city population.
extern "C" int32_t fel_roll_invite(FelRoll *r,int32_t site,int32_t hour,int32_t limit,
                                    int32_t purpose,int32_t minimum,int32_t *actors) {
    if(!r || !actors || r->size<=0 || !r->bound || r->lookup(site)<0 || limit<1 || limit>2048 ||
       site<=0 || hour<0 || hour>50000000 || minimum<0 || purpose<6 || purpose>8)return 0;
    int accepted=0;
    try {r->visits.reserve(r->visits.size()+std::min(r->size,limit));}
    catch(const std::bad_alloc&) {return 0;}
    const int count=std::min(r->size,limit*18+48);
    const uint32_t start=hash32(uint32_t(site)*1447u+uint32_t(hour)*373u)%uint32_t(r->size);
    for(int j=0;j<count && accepted<limit;j++){
        const int i=int((start+uint32_t(j))%uint32_t(r->size));
        const auto& a=r->cards[i];
        if(r->at(i,Destination) || (a.flags & (2|FEL_CARD_STAY|FEL_ON_SHIFT)) || a.due>hour || a.location!=r->at(i,Home) ||
           a.location==site || r->at(i,Age)<365*6 || r->at(i,Health)<12 || r->at(i,Cash)<minimum)continue;
        const int id=r->at(i,ID);
        const uint32_t seed=hash32(uint32_t(id)*9421u+uint32_t(hour/24));
        if(purpose==6 && r->at(i,Health)>68 && seed%12u!=0)continue;
        if(purpose==8 && r->at(i,Age)<365*16)continue;
        if(purpose==6 && std::max(r->at(i,Job),a.campus)>0 && hour%24<=10 && (hour/24)%7<5)continue;
        const int mode=a.parked && seed%10u<3u ? 0:seed%10u<9u?2:1;
        r->visits.push_back({id,a.location,site,purpose,mode,a.income,int(seed%60),(hour+(purpose==6?2:4))%24});
        r->at(i,Destination)=site;actors[accepted++]=id;
    }
    return accepted;
}
extern "C" int32_t fel_roll_homebound(FelRoll *r,int32_t actor,int32_t site,int32_t hour){
    if(!r || !r->bound || site<=0 || hour<0 || hour>50000000)return 0;
    const int i=r->position(actor);
    if(i<0)return 0;
    auto& a=r->cards[i];
    const int home=r->at(i,Home);
    if(a.location!=site || site==home || r->at(i,Destination) || (a.flags&2) || a.due>hour)return 0;
    if((a.flags&FEL_CARD_STAY) && a.status>hour)return 0;
    try {r->visits.push_back({actor,site,home,5,a.parked && a.parked!=a.homeBay?0:2,a.income,int(hash32(uint32_t(actor))%60),0});}
    catch(const std::bad_alloc&) {return 0;}
    if(a.flags&FEL_CARD_STAY){a.flags&=~FEL_CARD_STAY;a.status=0;}
    r->at(i,Destination)=home;
    return 1;
}
extern "C" int32_t fel_roll_medical(FelRoll *r,int32_t id,int32_t amount,int32_t day) {
    int i=r?r->position(id):-1;
    if(i<0 || amount < -100 || amount>100 || day<0)return 0;
    int &v=r->at(i,Health),old=v;
    v=std::clamp(v+amount,0,100);
    r->sick+=(v<45)-(old<45);
    r->record(i,day,amount>=0?14:7,v);
    return 1;
}
// An adjudicated offence has its own receipt. Never book it as trip spending.
extern "C" int32_t fel_roll_penalty(FelRoll *r,int32_t id,int32_t amount,int32_t day,int32_t offense){
    const int i=r?r->position(id):-1;
    if(i<0 || amount<=0 || amount>50000 || offense<0 || offense>1 || day<0)return 0;
    auto &cash=r->at(i,Cash);
    const int due=int(std::min<int64_t>(amount,int64_t(cash)-INT32_MIN));
    if(due<=0)return 0;
    cash-=due;
    r->funds-=due;
    r->record(i,day,26+offense,std::min(127,due/100));
    return due;
}
extern "C" int32_t fel_roll_charge(FelRoll *r,int32_t id,int32_t amount,int32_t day){
    if(!r || amount<0 || day<0)return 0;
    const int i=r->position(id);if(i<0)return 0;
    int32_t& money=r->at(i,Cash);
    auto& a=r->cards[i];
    if(int64_t(money)-amount<INT32_MIN || int64_t(a.travel)+amount>INT32_MAX)return 0;
    money-=amount;a.travel+=amount;
    r->record(i,day,11,std::min(amount/100,127));
    r->funds-=amount;
    return 1;
}
// Transfer funds only after a doorstep receipt. Both accounts are validated
// before either is mutated. No fare, utility or shopping debit is duplicated.
extern "C" int32_t fel_roll_delivery(FelRoll *r,int32_t buyer,int32_t courier,int32_t price,int32_t tip,int32_t day,int32_t meal) {
    if(!r || day<0 || price<=0 || tip<0 || tip>price || courier<0 || courier==buyer || (meal!=0 && meal!=1))return 0;
    const int a=r->position(buyer);
    const int b=tip>0?r->position(courier):-1;
    if(a<0 || r->at(a,Cash)<price || (tip>0 && b<0))return 0;
    if(tip>0 && capMoney(int64_t(r->at(b,Cash))+tip)-r->at(b,Cash)!=tip)return 0;
    r->at(a,Cash)-=price;
    r->record(a,day,meal?16:17,std::min(price/100,127));
    if(tip>0) {
        r->at(b,Cash)+=tip;
        r->record(b,day,18,std::min(tip/100,127));
    }
    r->funds+=int64_t(tip)-price;
    return 1;
}
extern "C" int32_t fel_roll_trips(const FelRoll *r,int32_t i,int32_t n,FelVisit *out){
    if(!r || !out || i<0 || n<0 || int64_t(i)+n>int64_t(r->visits.size()))return 0;
    if(!n)return 1;
    std::memcpy(out,&r->visits[i],sizeof(FelVisit)*n);return 1;
}
extern "C" int32_t fel_roll_audit(const FelRoll *r,int32_t maxID,int32_t) {
    if(!r || r->size>MaxPeople || maxID<r->size)return 0;
    for(int i=0;i<r->size;i++){
        const auto &p=*r;
        if(p.at(i,ID)<=0 || p.at(i,ID)>maxID || p.at(i,Home)<=0 || p.at(i,Job)<0 ||
           unsigned(p.at(i,Age))>=365*113 || unsigned(p.at(i,Health))>100 ||
           unsigned(p.at(i,Degree))>4 || p.at(i,Day)<0 || p.position(p.at(i,ID))!=i )return 0;
    }
    return 1;
}
namespace {
struct Context {
    FelRoll &r;
    const FelCycle &s;
    const FelPlace *place;
    int groups;
};

bool fullTime(const FelRoll& r,int i,const FelPlace* sites) {
    const int slot=r.cards[i].campus>0 ? r.lookup(r.cards[i].campus):-1;
    return slot>=0 && sites[slot].faculty>0 && sites[slot].places>0 && r.program(i)!=FEL_MBA;
}

bool daily(FelRoll &r,int i,const FelCycle &s,const FelPlace &h,const FelPlace *&job,Result& out,const FelPlace* sites) {
    auto &a=r.cards[i];auto& b=out.stats;
    const int day=s.hour/24;
    const uint32_t id=uint32_t(r.at(i,ID)),v=id*0x23b791u+uint32_t(day)*0x6b07u;
    r.at(i,Day)=day;
    int years=(++r.at(i,Age))/365;
    const int ageChange=(r.at(i,Age)==18*365)-(r.at(i,Age)==66*365);
    b.workingAge+=ageChange;
    int &health=r.at(i,Health),&degree=r.at(i,Degree);
    const int priorDegree=r.at(i,Age)>18*365?degree:-1;
    const auto noteHome=[&]{
        // Housemates may be in other worker groups. Merge their birthdays
        // with the existing per-home education changes after the join.
        const int labor=a.flags&FEL_OWNER_OPERATOR ? 0:ageChange;
        if(labor || (years>=18 && priorDegree!=degree))
            out.credentials.push_back({r.refs[i].home,priorDegree,degree,int(priorDegree<0 && fel_owner_model(id)==9),labor});
    };
    const float vulnerability=std::max(0,years-70)*.025f;
    const float stress=std::max(0.f,h.air-.16f)*.49f+h.noise*.2f+(1-h.warmth)*.25f+vulnerability+float(a.flags&1)*.32f;
    const int oldHealth=health;
    float draw=random01(v+1);
    bool injury=draw<.023f+std::min(.55f,stress*.18f);
    bool acute=random01(v+41u)<(.00021f+stress*.0006f+vulnerability*.00083f);
    int delta=acute?-47:injury?-2:(draw>.96f-h.care*.39f?1:0);
    health=std::clamp(health+delta,0,100);
    b.sick+=(health<45)-(oldHealth<45);
    if(health<45 && oldHealth>=45)r.record(i,day,7,health);
    if(acute || (health<45 && oldHealth>=45))out.patients.push_back(int(id));
    if(health>=45 && oldHealth<45)r.record(i,day,8,health);
    const float ageRisk=std::max(0,years-52)/49.f;
    float risk=.000003f+ageRisk*ageRisk*ageRisk*ageRisk*ageRisk*.002f+(health<20?.00092f:0.f);
    risk*=1+std::max(0.f,.5f-h.care)*.9f;
    if(years>112 || random01(v+2)<risk) {
        noteHome();out.expired.push_back(int(id));b.updated++;return false;
    }
    if(years>=6 && years<27 && degree<std::min(4,(years-2)/4)
        && a.campus>0 && !r.program(i) && !fullTime(r,i,sites) && random01(v+3)<h.education*.0023f) {
        ++degree;b.skilled+=degree==3;r.record(i,day,3,degree);
    }
    if(years>=21 && years<=39 && h.capacity>h.target && random01(v+4)<h.quality*.00022f)
        out.expecting.push_back(r.refs[i].home);
    noteHome();
    if(r.at(i,Age)%365==0 && (years==6 || years==18 || years==66))r.record(i,day,4,years);
    if(job && (years>=66 || years<18)){out.retired.push_back(int(id));job=nullptr;r.record(i,day,6);}
    if(!job && years>=18 && years<66 && !(a.flags&FEL_OWNER_OPERATOR))out.seeking.push_back(int(id));
    // Gross cents per day. Income includes hours missed due to illness and travel disruption.
    int wage=0;
    if(job){
        const int skillGap=std::max(0,job->skill-degree);
        wage=(job->wage+degree*1710)*(100-skillGap*5)/100;
        // The city's five tax bands still group bachelor's and higher
        // together. Advanced qualifications matter in skilled employment.
        if(job->skill>=3 && !r.studies.empty()){
            const auto award=r.studies[i].award;
            if(award>FEL_BACHELOR)wage+=award==FEL_DOCTORATE?1450:850;
        }
        if(health<45)wage=wage*73/100;
        if(a.flags&4)wage=wage*7/10;
        // Apply once before income tax. This same gross amount is posted
        // to both the resident and the actual employer's payroll.
        if(job->hoursCut)wage=int(int64_t(wage)*(100-job->hoursCut)/100);
        b.earners++;
    }
    const int pension=years>=66?7400:0;
    int welfare=years<18?2390:(wage==0 && pension==0 && !(a.flags&FEL_OWNER_OPERATOR) ? 2740:0);
    const int64_t old=r.at(i,Cash);
    const int rent=(a.flags&1)?0:h.rent*(years<18?2:5)/5;
    const int utilities=h.utility*(years<18?1:2)/2;
    int tax=wage*std::clamp(h.tax+h.taxClass[degree],-20,60)/100;
    if(old<0 && h.welfare>0)welfare+=std::min(3300,h.welfare);
    // Private and institutional payrolls pay their own employer share.
    // The public treasury assumes this side of the contract only for civil
    // servants. A resident without a sponsor buys a reduced plan.
    const uint8_t cover=job?uint8_t(job->healthClass):uint8_t(0);
    const int premium=cover ? h.healthPersonal : (h.healthPersonal*(100-h.healthWork)+50)/100;
    b.healthPremium+=premium;
    // The register is fixed while the workers run. Each living member is
    // eligible once per day, and receives at most fund / population. No
    // worker mutates the pot. Fractional cents stay in the fund.
    const int dividend=int(std::min<int64_t>(50000,s.dividendFund/r.size));
    b.dividends+=dividend;
    const int disposable=wage+pension+welfare+dividend-tax-rent-utilities-premium;
    // Converge on one month of essential expenses over two months. Only
    // disposable income and a limited draw on positive balances are spendable.
    const int essential=years<18 ? 1470:2400;
    const int64_t reserve=30ll*(essential+rent+utilities+premium);
    const int64_t correction=std::clamp<int64_t>((old-reserve)/60,
        -std::max(0,disposable-essential)/4,std::max(essential,disposable/2));
    const int64_t available=std::max<int64_t>(0,disposable+std::max<int64_t>(0,old)/30);
    const int shopping=int(std::min(available,std::max<int64_t>(essential,disposable+correction)));
    int64_t change=disposable-shopping;
    int money=capMoney(old+change);
    const int prev=a.flags&1;
    if(money< -25000 && !(a.flags&1)) {a.flags|=1;r.record(i,day,9,h.shelter>0);}
    if(money>24000 && prev){a.flags&=~1;r.record(i,day,10);}
    a.residence=((a.flags&1) && h.shelter>0)?h.shelter:h.id;
    b.withoutLease+=(a.flags&1)-prev;
    float comfort=h.quality*.48f+float(health)*.0022f+.18f*std::min(1.f,float(std::max(money,0))/120000.f)
                 +.12f*(1.f-h.commute)-.3f*float(a.flags&1);
    a.happiness=std::clamp(int(.86f*a.happiness+140*comfort),0,1000);
    a.income=wage;a.pension=pension;a.welfare=welfare;a.tax=tax;
    a.rent=rent;a.utilities=utilities;a.shopping=shopping;a.travel=0;
    a.nextDay=day+1;
    int64_t externalAdjustment=(money-old)-change;
    b.migrantBalance+=externalAdjustment;
    b.updated++;b.income+=wage;b.pensions+=pension;b.benefits+=welfare;
    b.taxes+=tax;b.rent+=rent;b.shopping+=shopping;b.energy+=utilities;
    b.after+=money-old;
    b.digest^=uint64_t(hash32(v+uint32_t(money)))<<32 | hash32(v+uint32_t(degree*101+health));
    const int purchasing=std::clamp(430+disposable/22+std::clamp(money/980,-200,210)-(a.flags&1)*200,0,1000);
    out.settlements.push_back({r.refs[i].home,job?r.refs[i].worker:-1,degree,wage,tax,shopping,rent,purchasing,a.happiness,health*10,cover});
    r.at(i,Cash)=money;
    return true;
}

inline void request(FelRoll &r,int i,const FelCycle &s,const FelPlace& home,const FelPlace* job,Result& out) {
    auto& a=r.cards[i];
    const int clock=s.hour%24,day=s.hour/24,years=r.at(i,Age)/365;
    if(a.flags&FEL_CARD_STAY){
        if(a.status>s.hour)return;
        const bool leaving=a.status==s.hour;
        a.flags&=~FEL_CARD_STAY;a.status=0;
        // The venue schedules the journey home later in this same hour.
        if(leaving)return;
    }
    if(years<3 || r.at(i,Health)<12 || a.due>s.hour || (a.flags&(2|FEL_ON_SHIFT)))return;
    const uint32_t id=uint32_t(r.at(i,ID)),phase=r.at(i,Activity);
    const bool weekend=(day%7)>=5;
    const bool remote=job && job->category==2 && job->skill>=3 && home.signal>.67f &&
        (phase+uint32_t(day))%5u==0;
    const int school=a.campus;
    const int programme=school>0?r.program(i):0;
    const bool weekendCourse=programme==FEL_MBA;
    const bool onDuty=job && (!weekend || (!weekendCourse && (job->service || phase%7==1))) && !remote;
    const bool classToday=!onDuty && weekend==weekendCourse && years>=3 && (years<=24 || programme) &&
        school>0 && r.lookup(school)>=0;
    if(years<6 && !classToday && a.location==home.id)return;
    const int shift=onDuty?(job->service && phase%4==1?14:7+int(phase%4)):classToday && weekendCourse?9:years<6?8:years<18?7:7+int(phase%2);
    const int finish=classToday?(years<6?16:years<12?15:years<15?16:years<18?17:16):shift+8+int((phase>>2)%2);
    const int start=classToday?school:(job?job->id:0);
    int destination=0,purpose=0,returnHour=0;
    if((onDuty || classToday) && clock==shift) {destination=start;purpose=classToday?2:1;returnHour=finish;}
    else if((onDuty || classToday) && clock==finish) {destination=home.id;purpose=5;}
    else if(clock==12 && onDuty && shift<12 && job->shop>0 && phase%3==1) {
        destination=job->shop;purpose=3;returnHour=13;
    }else if(clock==13 && onDuty && a.location==job->shop && shift<12){destination=start;purpose=1;returnHour=finish;}
    else if((weekend || !onDuty) && !classToday) {
        int outing=9+int((phase+uint32_t(day))%10);
        if(clock==outing && random01(id+uint32_t(day)*19u)<(weekend?.82f:.41f)-s.wet*.23f-s.snow*.14f) {
            bool fun=weekend && phase%3!=0 && home.leisure;
            destination=fun?home.leisure:home.shop;purpose=fun?4:3;returnHour=clock+2;
        }else if(clock==outing+2 && a.location!=home.id){destination=home.id;purpose=5;}
    }
    if(clock==23 && a.location!=home.id){destination=home.id;purpose=5;}
    if(!destination || destination==a.location)return;
    int mode=0;
    float share=random01(id*31u+uint32_t(day/7));
    if(years<17 || (a.flags&1))mode=home.transit>.18f?2:1;
    else if(share<home.transit*.59f)mode=2;
    else if(share>.84f+s.wet*.14f && years<65)mode=3;
    else if(a.income<3200 && share<.78f)mode=1;
    if(a.parked==0 && mode==0)mode=(home.transit>.04f && share<.53f)?2:((share>.6f && s.wet<.55f)?3:1);
    if(purpose==5 && a.parked && a.parked!=a.homeBay)mode=0;
    int minute=int(hash32(id*3701u+uint32_t(day))%60);
    if(classToday && years<18 && (purpose==2 || purpose==5))minute=purpose==2?10+minute*4/5:minute*2/3;
    FelVisit v={int(id),a.location,destination,purpose,mode,a.income,minute,returnHour};
    out.visits.push_back(v);
    r.at(i,Destination)=destination;
    // Location advances only after the mobility resolver accepts a visit.
}
void stepWorker(void *raw,size_t index){
    auto& c=*static_cast<Context*>(raw);auto& r=c.r;
    auto& out=r.results[index];out.clear();
    const int lo=int(int64_t(index)*r.size/c.groups),hi=int((int64_t(index)+1)*r.size/c.groups);
    if(lo>=hi)return;
    const int clock=c.s.hour%24,day=c.s.hour/24;
    const bool plan=(clock>=7);
    const int p0=lo>>8,p1=(hi-1)>>8;
    for(int p=p0;p<=p1;++p){
        const int rBeg=(p==p0)?(lo&255):0;
        const int rEnd=(p==p1)?((hi-1)&255)+1:Rows;
        const auto& page=r.pages[p];
        const int32_t* idCol=page.column[ID];
        const int32_t* dayCol=page.column[Day];
        const int base=p<<8;
        if(!plan){
            for(int row=rBeg;row<rEnd;++row){
                const uint32_t id=uint32_t(idCol[row]);
                if(int(id%24)!=clock || dayCol[row]>=day)continue;
                const int i=base+row;
                const auto &link=r.refs[i];
                const auto &h=c.place[link.home];
                const auto *job=link.worker>=0?&c.place[link.worker]:nullptr;
                daily(r,i,c.s,h,job,out,c.place);
            }
        } else {
            for(int row=rBeg;row<rEnd;++row){
                const uint32_t id=uint32_t(idCol[row]);
                const bool age=(int(id%24)==clock && dayCol[row]<day);
                const int i=base+row;
                const auto &link=r.refs[i];
                const auto &h=c.place[link.home];
                const auto *job=link.worker>=0?&c.place[link.worker]:nullptr;
                if(age && !daily(r,i,c.s,h,job,out,c.place))continue;
                request(r,i,c.s,h,job,out);
            }
        }
    }
}

#include "University.hpp"

void allocateJobs(FelRoll& r,FelCycle &s,FelPlace *places,int n,const std::vector<int>& applicants) {
    if(applicants.empty())return;
    int maxComp=0;
    for(int j=0;j<n;j++)if(places[j].component>maxComp)maxComp=places[j].component;
    const bool dense=(maxComp>0 && maxComp<1024);
    std::vector<std::vector<int>> denseBoard;
    std::unordered_map<int,std::vector<int>> sparseBoard;
    if(dense){
        denseBoard.resize(size_t(maxComp)+1);
        for(int j=0;j<n;j++){
            const auto& h=places[j];
            if(h.component>0 && h.staff>int(r.members[j].employees.size()))denseBoard[h.component].push_back(j);
        }
    } else {
        for(int j=0;j<n;j++){
            const auto& h=places[j];
            if(h.component>0 && h.staff>int(r.members[j].employees.size()))sparseBoard[h.component].push_back(j);
        }
    }
    const size_t an=applicants.size();
    const int* appData=applicants.data();
    const bool largeBatch=(an>=256);
    std::vector<int> posCache;
    if(largeBatch){
        posCache.resize(an);
        struct JobPos { const FelRoll* r; const int* ids; int* out; size_t n; };
        JobPos jp{&r,appData,posCache.data(),an};
        const size_t groups=(an+1023)/1024;
        if(groups>2){
            parallelApply(groups,&jp,[](void* ctx,size_t g){
                auto& d=*static_cast<JobPos*>(ctx);
                const size_t beg=g*1024,end=std::min(d.n,beg+1024);
                for(size_t idx=beg;idx<end;++idx)d.out[idx]=d.r->position(d.ids[idx]);
            });
        } else {
            for(size_t idx=0;idx<an;++idx)posCache[idx]=r.position(appData[idx]);
        }
    }
    for(size_t idx=0;idx<an;++idx) {
        const int id=appData[idx];
        const int i=largeBatch ? posCache[idx] : r.position(id);
        if(i<0 || r.refs[i].home<0 || r.refs[i].worker>=0 || (r.cards[i].flags&FEL_OWNER_OPERATOR))continue;
        int years=r.at(i,Age)/365;
        if(years<18 || years>=66 || fullTime(r,i,places))continue;
        const auto& h=places[r.refs[i].home];
        std::vector<int>* openPtr=nullptr;
        if(dense){
            if(h.component>0 && h.component<=maxComp && !denseBoard[h.component].empty())openPtr=&denseBoard[h.component];
        } else {
            auto entry=sparseBoard.find(h.component);
            if(entry!=sparseBoard.end() && !entry->second.empty())openPtr=&entry->second;
        }
        if(!openPtr)continue;
        auto& open=*openPtr;
        uint32_t seed=hash32(uint32_t(id)*49517u);
        float best=1e10f;
        int choice=0;
        const size_t checks=std::min<size_t>(12,open.size());
        const int skill=r.at(i,Degree);
        for(size_t k=0;k<checks;k++) {
            int j=int((seed+k*13171u)%open.size());
            const auto &job=places[open[j]];
            float dx=job.x-h.x,dz=job.z-h.z;
            float score=std::sqrt(dx*dx+dz*dz)+std::abs(skill-job.skill)*215.f+job.commute*155.f
                +float(h.district!=job.district)*180.f-job.wage*.021f;
            // A post office with no staff cannot open. Fill its first
            // shift before adding another operator to a nearby staffed one.
            if(job.service==2 && r.members[open[j]].employees.empty())score-=860.f;
            if(score<best){best=score;choice=j;}
        }
        int site=open[choice];
        r.hire(i,site,places[site].id);
        r.record(i,s.hour/24,5,r.at(i,Degree));
        s.assignments++;
        if(int(r.members[site].employees.size())>=places[site].staff){
            open[choice]=open.back();open.pop_back();
        }
    }
}
}
extern "C" int32_t fel_roll_leaving(const FelRoll *r,FelDeparture *out,int32_t capacity) {
    if(!r || !out || capacity<=0)return 0;
    const int n=std::min(int(r->leaving.size()),capacity);
    std::copy_n(r->leaving.begin(),n,out);
    return n;
}
extern "C" int32_t fel_roll_step(FelRoll *ptr,FelCycle *input,FelPlace *places,int32_t n) {
    return fel_roll_step_academic(ptr,input,places,n,nullptr,0);
}
extern "C" int32_t fel_roll_step_academic(FelRoll *ptr,FelCycle *input,FelPlace *places,int32_t n,
                                         FelFaculty* faculties,int32_t count)  try {
    if(!ptr || !input || n<0 || (n && !places) || n>65536 || count<0 || count>n || (count && !faculties))return 0;
    if(!count)faculties=nullptr;
    auto& s=*input;auto& r=*ptr;
    if(s.dividendFund<0 || s.dividends!=0)return 0;
    if(s.serial<0 || s.hour<0 || s.populationCap>MaxPeople || s.populationCap<1 || s.maxTrips<0 || s.maxTrips>MaxPeople)return 0;
    bool rebind=!r.bound || int(r.members.size())!=n || s.refresh;
    for(int j=0;j<count;j++){
        const auto& f=faculties[j];
        if(f.campus<=0 || unsigned(f.waiver)>100 || unsigned(f.seatsPerTeacher)>60 ||
           unsigned(f.rentGrant)>4000 || unsigned(f.grantPlaces)>400)return 0;
        for(const auto& course:f.programs){
            if(unsigned(course.fee)>12000 || unsigned(course.seats)>10000 || course.intake<0 ||
               course.intake>course.seats || unsigned(course.creditPerClass)>12 ||
               unsigned(course.supervised)>100)return 0;
        }
    }
    int64_t target=0;
    for(int j=0;j<n;j++){
        FelPlace &h=places[j];
        if(h.target<0 || h.target>h.capacity || h.capacity>10000 || h.staff<0 || h.jobs<0 || h.jobs>10000 || h.staff>h.jobs)return 0;
        if(unsigned(h.hoursCut)>100 || h.faculty<0 || h.faculty>count || !std::isfinite(h.x) || !std::isfinite(h.z))return 0;
        if(!rebind && r.members[j].code!=h.id)rebind=true;
        target+=h.target;
    }
    if(target>s.populationCap)return 0;
    // Restoring a save builds a resident index before the road graph is
    // available. Check the actual connections on the first cycle. Reopening
    // an unchanged city must not give every job seeker an extra interview.
    if(r.checkConnectivity && !rebind){
        for(int i=0;i<r.size;i++){
            const auto& link=r.refs[i];
            if(link.home<0 || (link.worker<0 ? r.at(i,Job)!=0 :
                places[link.home].component<=0 ||
                places[link.home].component!=places[link.worker].component)){
                rebind=true;
                break;
            }
        }
        // Reuse the validated index for an intact city. Recover legacy fields
        // and changed parking capacities here, without an extra hiring round.
        if(!rebind){
            bool repair=r.restoreNeedsRepair;
            for(int j=0;!repair && j<n;j++)repair=r.members[j].capacity!=std::clamp(places[j].spaces,0,512);
            if(repair && !r.rebind(places,n))return 0;
            r.checkConnectivity=false;
        }
    }
    r.reserve(int(target));
    if(count && s.advance && r.studies.empty())r.studies.resize(r.cards.size());
    if(r.keys.empty() || r.keys.size()<size_t(target*3/2+8))r.makeKeys(int(target)+8);
    if(rebind && !r.rebind(places,n))return 0;
    s.before=r.funds;
    std::vector<int> applicants;
    r.visits.clear();r.leaving.clear();
    auto departure=[&](int i){
        if(s.advance && int(r.leaving.size())<std::min(s.moveLimit,4096))
            r.leaving.push_back({r.at(i,ID),r.at(i,Home),r.at(i,Cash)});
        s.migrantBalance-=r.at(i,Cash);
        r.erase(i);++s.departures;
    };
    if(rebind){
        for(int i=r.size-1;i>=0;i--){
            if(r.refs[i].home<0){
                departure(i);
            } else if(r.refs[i].worker<0)applicants.push_back(r.at(i,ID));
        }
    }
    // A capacity reduction between two regular updates must also trim
    // occupied bits. Scan drivers only when an occupied stall is affected.
    if(!rebind) {
        bool evicted=false;
        for(int j=0;j<n;j++){
            auto& m=r.members[j];
            const int cap=std::clamp(places[j].spaces,0,512);
            for(int slot=cap;slot<m.capacity;slot++){
                if(m.taken(slot)){m.book(slot,false);evicted=true;}
            }
            m.capacity=cap;
        }
        if(evicted){
            std::vector<int> lost;
            for(int id:r.drivers) {
                int i=r.position(id);
                if(i<0 || !r.cards[i].homeBay || r.cards[i].parked<0)continue;
                const int64_t bay=r.cards[i].parked;
                int j=r.lookup(int(bay>>12));
                if(j<0 || (bay&4095)>=r.members[j].capacity)lost.push_back(i);
            }
            r.reassignBays(lost);
        }
    }
    // Structural changes are serialized. Workers only access row-disjoint columns.
    for(int j=0;j<n;j++){
        auto& p=places[j];auto& m=r.members[j];
        // A population adjustment used to remove the newest tenant first,
        // even during a paid ride. Prefer residents without an outstanding
        // trip or shift. Walk the tail once, including after swap removal.
        // A closure can still remove every resident or employee.
        auto release=[&](const std::vector<int>& rows,size_t& cursor,int flags){
            while(cursor) {
                const int row=rows[--cursor];
                if(!(r.cards[row].flags&flags))return row;
            }
            return rows.back();
        };
        if(int(m.homes.size())>p.target || int(m.employees.size())>p.staff)r.orderMembers(j);
        auto homes=m.homes.size();
        while(int(m.homes.size())>p.target){
            const int i=release(m.homes,homes,2|FEL_CARD_STAY|FEL_ON_SHIFT);
            departure(i);
        }
        auto employees=m.employees.size();
        while(int(m.employees.size())>p.staff){
            const int i=release(m.employees,employees,FEL_ON_SHIFT);
            r.detach(i,true);applicants.push_back(r.at(i,ID));
        }
        if(p.faculty){
            // Unfilled posts do not teach. Use last hour's actual hires,
            // accounting for layoffs above, before making this hour's offers.
            p.places=std::min(p.places,int(m.employees.size())*faculties[p.faculty-1].seatsPerTeacher);
            if(p.enrolled>p.places)p.opening=1;
        }
        s.jobs+=p.staff;
    }
    for(int j=0;j<n;j++){
        auto& h=places[j];auto &m=r.members[j];
        if(h.airSeats && (h.airSeats<0 || !s.advance || h.airSeats>h.target-int(m.homes.size())-h.sponsored ||
           r.lookup(h.airGate)<0 || h.airGate==h.id))return 0;
        while(int(m.homes.size())<h.target){
            int i=r.make(s,j,h,false);
            if(i<0)return 0;
            if(h.sponsored>0)--h.sponsored;
            else if(h.airSeats>0) {
                --h.airSeats;
                const int actor=r.at(i,ID);
                auto& a=r.cards[i];
                // A returning flight releases travellers at the terminal.
                // Keep this trip exclusive of the routine commute below.
                r.record(i,s.hour/24,25,0);
                a.location=h.airGate;
                // Only daytime planning needs the one-hour exclusion. At
                // night request() never runs to release the temporary stay.
                if(s.hour%24>=7){a.flags|=FEL_CARD_STAY;a.status=s.hour;}
                if(int(r.visits.size())<s.maxTrips)
                    r.visits.push_back({actor,h.airGate,h.id,5,2,a.income,int(hash32(uint32_t(actor))%60),0});
                else ++s.deferred;
            }
            applicants.push_back(r.at(i,ID));
        }
    }
    r.released=r.cancelled=0;
    if(s.advance && !r.travelling.empty()){
        size_t k=0;
        for(int actor:r.travelling) {
            int i=r.position(actor);
            if(i<0){r.cancelled++;continue;}
            auto& a=r.cards[i];
            if(a.due>s.hour){r.travelling[k++]=actor;continue;}
            if(a.due==0)continue;
            if(r.lookup(a.goal)>=0) {a.location=a.goal;r.released++;}
            else {a.location=r.at(i,Home);r.cancelled++;}
            r.at(i,Destination)=0;a.goal=a.due=a.status=0;a.flags&=~(6|FEL_CARD_STAY);
        }
        r.travelling.resize(k);
    }
    if(s.advance && count && s.hour%24==13)recordClasses(r,s,places,faculties);
    // Seat assignments are bounded by the active faculty buildings. Walk
    // the household index at opening time only, keeping the parallel daily
    // worker read-only with respect to enrolment counters.
    if(s.advance && n>0 && (s.hour%24==6 ||
         std::any_of(places,places+n,[](const FelPlace& p){return p.opening!=0;}))){
        Admissions admissions(r,s,places,faculties,n);
        s.admissions=1;
        for(int j=0;j<n;j++){
            places[j].enrolled=0;
            std::fill_n(places[j].catchment,4,0);
            std::fill_n(places[j].admitted,4,0);
        }
        for(int j=0;j<n;j++){
            if(r.members[j].homes.empty())continue;
            auto& h=places[j];
            const int choices[5][2]={{r.lookup(h.nursery),r.lookup(h.nursery2)},
                                     {r.lookup(h.school),r.lookup(h.school2)},
                                     {r.lookup(h.middle),r.lookup(h.middle2)},
                                     {r.lookup(h.senior),r.lookup(h.senior2)},
                                     {r.lookup(h.university),r.lookup(h.university2)}};
            for(int i:r.members[j].homes){
                auto& card=r.cards[i];
                const int previous=card.campus ? r.lookup(card.campus):-1;
                card.campus=0;
                int age=r.at(i,Age)/365;
                if(age<3)continue;
                const int stage=age<6?0:age<12?1:age<15?2:age<18?3:4;
                if(stage==4){
                    admissions.consider(i,previous);
                    continue;
                }
                ++h.catchment[stage];
                for(int at:choices[stage]) {
                    if(at<0 || places[at].enrolled>=places[at].places)continue;
                    card.campus=places[at].id;places[at].enrolled++;
                    ++h.admitted[stage];
                    break;
                }
            }
        }
        admissions.admit();
    }
    for(int j=0;j<n;j++)s.students+=places[j].enrolled;
    if(s.advance && r.size>0) {
        int groups=std::max(1,std::min(96,(r.size+16383)/16384));
        if(r.results.size()!=size_t(groups))r.results.resize(groups);
        Context c={r,s,places,groups};
        if(groups>1)parallelApply(groups,&c,stepWorker);
        else stepWorker(&c,0);
        size_t total=0;
        for(auto &job:r.results)total+=job.visits.size();
        r.visits.reserve(std::min<size_t>(total,s.maxTrips));
        for(auto &job:r.results) {
            const auto& a=job.stats;
            r.workingAge+=a.workingAge;
            r.funds+=a.after;r.sick+=a.sick;r.skilled+=a.skilled;r.displaced+=a.withoutLease;
            s.income+=a.income;s.pensions+=a.pensions;s.benefits+=a.benefits;s.rent+=a.rent;
            s.taxes+=a.taxes;s.energy+=a.energy;s.shopping+=a.shopping;s.updated+=a.updated;
            s.healthPremium+=a.healthPremium;s.dividends+=a.dividends;
            s.earners+=a.earners;s.digest^=a.digest;s.migrantBalance+=a.migrantBalance;
            for(const auto& change:job.credentials){
                r.members[change.home].workforce+=change.workforce;
                r.members[change.home].eBikes+=change.bike;
                auto& bins=r.members[change.home].educationBands;
                if(unsigned(change.before)<5)--bins[change.before];
                if(unsigned(change.after)<5)++bins[change.after];
            }
            for(const auto& z:job.settlements) {
                auto &h=places[z.home];h.voices++;h.morale+=z.morale;h.purchasing+=z.purchasing;h.wellness+=z.wellness;
                h.incomeTax+=z.tax;h.consumption+=z.shopping;h.leases+=z.lease;
                if(h.healthPersonal+h.healthWork+h.healthPublic>0) {
                    h.members++;
                    h.publicPaid+=h.healthPublic;
                    if(!z.cover) {
                        h.unsupported++;
                        h.personalPaid+=(h.healthPersonal*(100-h.healthWork)+50)/100;
                    } else {
                        h.personalPaid+=h.healthPersonal;
                        if(z.cover==2) {
                            h.officials++;
                            h.civilPaid+=h.healthWork;
                        } else if(z.work>=0) {
                            h.workPaid+=h.healthWork;
                            places[z.work].companyPaid+=h.healthWork;
                        }
                    }
                }
                if(z.work>=0){
                    auto &j=places[z.work];j.payroll+=z.wage;j.educated+=z.degree;j.earners++;
                }
            }
            size_t take=std::min(job.visits.size(),size_t(s.maxTrips)-r.visits.size());
            r.visits.insert(r.visits.end(),job.visits.begin(),job.visits.begin()+take);
            s.deferred+=int(job.visits.size()-take);
            applicants.insert(applicants.end(),job.seeking.begin(),job.seeking.end());
        }
        for(auto& job:r.results){
            for(int id:job.patients) {
                int i=r.position(id);if(i<0)continue;
                auto &place=places[r.refs[i].home];
                place.unwell++;place.patient=id;
            }
            for(int id:job.retired){int i=r.position(id);if(i>=0)r.detach(i,true);}
            for(int id:job.expired) {
                const int i=r.position(id);if(i<0)continue;
                places[r.refs[i].home].deaths++;
                s.migrantBalance-=r.at(i,Cash);r.erase(i);s.deaths++;
            }
        }
        for(auto& job:r.results)for(int k:job.expecting){
            const auto &h=places[k];
            if(h.capacity>int(r.members[k].homes.size()) && r.size<s.populationCap)r.make(s,k,h,true);
        }
    }
    // A newly vacated job can be filled by an existing applicant at the next daily review.
    allocateJobs(r,s,places,n,applicants);
    if(s.deaths+s.departures>0 && (s.hour%24==0 || s.departures>1024 || s.refresh)){
        r.drivers.erase(std::remove_if(r.drivers.begin(),r.drivers.end(),[&](int k){return r.position(k)<0;}),r.drivers.end());
    }
    for(int j=0;j<n;j++){
        r.orderMembers(j);
        auto &h=places[j];const auto &set=r.members[j];
        h.filled=int(set.employees.size());h.residents=int(set.homes.size());
        std::copy_n(set.educationBands.begin(),5,h.educationBands);h.eBikes=set.eBikes;
        s.employed+=h.filled;
    }
    r.trim();
    s.workingAge=r.workingAge;
    s.after=r.funds;s.sick=r.sick;s.skilled=r.skilled;s.withoutLease=r.displaced;
    s.totalTrips=int(r.visits.size());
    return s.after-s.before==s.migrantBalance+s.income+s.dividends+s.pensions+s.benefits+s.campusAid-s.taxes-s.shopping-s.energy-s.rent-s.healthPremium-s.tuition?1:-1;
} catch(const std::bad_alloc&) { return 0; }
// A household is small and usually adjacent in the home index. Restrict
// the search to that residence, even in a city with millions of people.
extern "C" int32_t fel_roll_companions(const FelRoll *r,int32_t actor,int32_t from,int32_t *out){
    if(!r || !r->bound || !out || from<=0)return 0;
    const int i=r->position(actor);
    if(i<0 || r->refs[i].home<0)return 0;
    const int family=r->at(i,Household);
    if(family<=0)return 0;
    int found=0;
    for(const int other:r->members[r->refs[i].home].homes){
        if(other==i || r->at(other,Household)!=family)continue;
        const auto& a=r->cards[other];
        if(a.location!=from || a.flags&(2|FEL_CARD_STAY|FEL_ON_SHIFT) || a.due>0 ||
           r->at(other,Health)<16 || r->at(other,Destination)>0)continue;
        out[found++]=other;
        if(found==2)break;
    }
    return found;
}
extern "C" int32_t fel_roll_workforce(const FelRoll *r,int32_t home) {
    if(!r || !r->bound)return -1;
    const int j=r->lookup(home);
    return j<0 ? 0:r->members[j].workforce;
}
extern "C" int32_t fel_roll_member(const FelRoll *r,int32_t building,int32_t offset,int32_t employee) {
    if(!r || offset<0)return -1;
    if(r->bound){
        int j=r->lookup(building);
        if(j<0)return -1;
        auto& v=employee?r->members[j].employees:r->members[j].homes;
        return unsigned(offset)<v.size()?v[offset]:-1;
    }
    for(int i=0;i<r->size;i++)
        if(r->at(i,employee?Job:Home)==building && offset--==0)return i;
    return -1;
}
extern "C" int32_t fel_roll_arrival(FelRoll *r,int32_t actor,int32_t destination,int32_t status,int32_t day,int32_t fare){
    const int i=r?r->position(actor):-1;
    if(i<0 || destination<0 || day<0 || fare<0 || (status!=0 && status!=2 && status!=4))return 0;
    if(fare>0 && !fel_roll_charge(r,actor,fare,day))return 0;
    auto &a=r->cards[i];a.flags=(a.flags & ~(6|FEL_CARD_STAY)) | (status&6);
    if(!(status&2)){
        if(!(status&4))a.location=destination;
        if(!a.location && r->checkConnectivity)r->restoreNeedsRepair=true;
        r->at(i,Destination)=0;a.goal=0;a.due=0;a.status=0;
    }else {a.goal=destination;a.status=5;}
    return 1;
}
// Summarise the live address book once per settlement, not per mast.
extern "C" int32_t fel_roll_locations(const FelRoll *r,const int32_t *sites,int32_t *counts,int32_t n) try {
    if(!r || !r->bound || n<=0 || !sites || !counts)return 0;
    std::unordered_map<int,int> changed;
    if(size_t(n)!=r->members.size() || !std::equal(sites,sites+n,r->members.begin(),
        [](int id,const Club& member){return id==member.code;})) {
        for(int i=0;i<n;i++)changed.emplace(sites[i],i);
    }
    auto find=[&](int id) {
        if(changed.empty())return r->lookup(id);
        auto it=changed.find(id);return it==changed.end()?-1:it->second;
    };
    std::fill_n(counts,n,0);
    for(int i=0;i<r->size;i++){
        int k=find(r->cards[i].location);
        if(k<0)k=find(r->at(i,Home));
        if(k>=0)++counts[k];
    }
    return 1;
} catch(const std::bad_alloc&) {return 0;}
extern "C" int32_t fel_roll_visit_count(const FelRoll *r){return r?int32_t(r->visits.size()):0;}
#include "TransitAtlas.hpp"
#include "Carrier.hpp"
// The owner roster is already indexed for parking. Sampling never scans the
// population and never assigns a car to an unlicensed or already working rider.
extern "C" int32_t fel_roll_free_drivers(const FelRoll *r,int32_t skip,int32_t budget,int32_t limit,int32_t *ids){
    if(!r || !ids || !r->bound || skip<0 || limit<1 || budget<1 || r->drivers.empty())return 0;
    const int count=int(r->drivers.size());
    int used=0;
    for(int n=0;n<std::min(count,budget) && used<limit;n++){
        int id=r->drivers[(int64_t(skip)+n)%count];
        int i=r->position(id);
        if(i<0 || r->at(i,Job)!=0 || r->at(i,Age)<18*365 || r->at(i,Age)>=66*365 || r->at(i,Health)<46)continue;
        const auto& a=r->cards[i];
        if(a.flags&(1|2|FEL_CARD_STAY|FEL_ON_SHIFT) || a.due>0 || a.campus>0 ||
           a.location!=r->at(i,Home) || !a.homeBay || a.homeBay!=a.parked || r->at(i,Destination))continue;
        ids[used++]=id;
    }
    return used;
}
// Signed IDs distinguish independent owner-drivers from payroll operators.
// Rebuild only the active roster, including on the first hour after a reload.
extern "C" int32_t fel_roll_shifts(FelRoll *r,const int32_t *ids,int32_t n){
    if(!r || n<0 || n>8192 || (n && !ids))return 0;
    try {r->onDuty.reserve(n);}catch(const std::bad_alloc&){return 0;}
    for(int id:r->onDuty){
        int i=r->position(id);
        if(i>=0)r->setShift(i,0);
    }
    r->onDuty.clear();
    int independent=0;
    for(int k=0;k<n;k++){
        int raw=ids[k];
        if(!raw || raw==INT32_MIN)continue;
        const int id=std::abs(raw),i=r->position(id);
        if(i<0)continue;
        auto& a=r->cards[i];
        if(a.flags&FEL_ON_SHIFT)continue;
        int flags=FEL_ON_SHIFT;
        if(raw<0 && r->at(i,Job)==0 && r->at(i,Age)>=18*365 && r->at(i,Age)<66*365){
            ++independent;flags|=FEL_OWNER_OPERATOR;
        }
        r->setShift(i,flags);
        r->onDuty.push_back(id);
    }
    return independent;
}
// Separate cash movement, posted only on confirmed passenger handoff. The
// payroll pass never books this fare again as wages or withholding.
extern "C" int32_t fel_roll_operator_payment(FelRoll *r,int32_t id,int32_t cents,int32_t tax,int32_t day){
    if(!r || cents<0 || tax<0 || day<0)return 0;
    int i=r->position(id);
    if(i<0)return 0;
    int64_t total=int64_t(r->at(i,Cash))+cents;
    if(total>INT32_MAX)return 0;
    r->at(i,Cash)=int(total);r->funds+=cents;
    r->record(i,day,23,std::min(127,cents/100));
    if(tax>0)r->record(i,day,24,std::min(127,tax/100));
    return 1;
}
