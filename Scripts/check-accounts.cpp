// Compile with Residents.cpp. Tests the C bridge using the same serialized
// bytes Swift receives, including unaligned parts and largest legal fields.
#include "Accounts.hpp"
#include "SnapshotSlab.hpp"
#include <cassert>
#include <cstdio>
#include <cstring>
#include <memory>
#include <limits>
#include <random>
#include <vector>

using Roll=std::unique_ptr<FelRoll,decltype(&fel_roll_destroy)>;
constexpr int count=8192;

static void shiftContinuity(){
    Roll r(fel_roll_create(),fel_roll_destroy);
    std::vector<int32_t> records;
    for(int id=1;id<=6;id++) {
        const int job=id==3 || id==4 ? 1:0;
        records.insert(records.end(),{id,1,job,28*365,20000,3,96,0});
    }
    assert(fel_roll_write(r.get(),0,6,records.data()));
    FelPlace home{};
    home.id=home.component=1;home.capacity=home.target=6;home.jobs=home.staff=2;
    auto step=[&](int hour) {
        FelCycle s{};
        s.populationCap=100;s.hour=hour;s.serial=6;
        assert(fel_roll_step(r.get(),&s,&home,1)==1);
        assert(home.residents==home.target && home.filled==home.staff);
        return s.departures;
    };
    assert(step(1)==0);
    assert(fel_roll_arrival(r.get(),5,1,2,0,0));
    const int32_t active[]={-6,4};
    assert(fel_roll_shifts(r.get(),active,2)==1);
    home.target=5;home.staff=1;
    assert(step(2)==1);
    assert(fel_roll_pos(r.get(),3)==-1 && fel_roll_pos(r.get(),4)>=0);
    assert(fel_roll_pos(r.get(),5)>=0 && fel_roll_pos(r.get(),6)>=0);
    assert(fel_roll_member(r.get(),1,0,1)==fel_roll_pos(r.get(),4));
    assert(fel_roll_operator_payment(r.get(),6,350,30,1));
    home.target=3;
    assert(step(3)==2);
    assert(fel_roll_pos(r.get(),5)>=0 && fel_roll_pos(r.get(),6)>=0);
    home.target=0;home.staff=0;
    assert(step(4)==3 && fel_roll_count(r.get())==0);
    std::puts("Departure selection: active driver, courier and passenger retained through vacancy changes; forced closure cleared all");
}

static void residentIndex(){
    Roll roll(fel_roll_create(),fel_roll_destroy);
    std::vector<int32_t> rows;
    for(int id=1;id<=32;id++)rows.insert(rows.end(),{id,1,0,22*365,1200,3,96,0});
    std::vector<unsigned char> wire(1+rows.size()*sizeof(int32_t)),out(wire.size());
    std::memcpy(wire.data()+1,rows.data(),wire.size()-1);
    assert(fel_roll_write(roll.get(),0,32,wire.data()+1));
    assert(fel_roll_read(roll.get(),0,32,out.data()+1) && wire==out);
    Roll original(fel_roll_copy(roll.get()),fel_roll_destroy);
    // A bad ID in the last row must not replace any earlier resident.
    auto invalid=rows;
    invalid[0]=42;invalid[8*31]=42;
    assert(!fel_roll_write(roll.get(),0,32,invalid.data()));
    invalid[8*31]=0;
    assert(!fel_roll_write(roll.get(),0,32,invalid.data()));
    assert(fel_roll_read(roll.get(),0,32,out.data()+1) && wire==out);
    assert(fel_roll_count(roll.get())==32 && fel_roll_pos(roll.get(),42)<0);
    // A lifetime serial is independent of the number of current residents.
    // Leave and re-enter the directly indexed range, then expand the table.
    for(int id:{63,64,INT32_MAX-1,33}){
        rows[0]=id;
        assert(fel_roll_write(roll.get(),0,1,rows.data()));
        assert(fel_roll_pos(roll.get(),id)==0 && fel_roll_pos(roll.get(),1)<0);
        assert(fel_roll_audit(roll.get(),INT32_MAX,1));
        Roll copy(fel_roll_copy(roll.get()),fel_roll_destroy);
        assert(fel_roll_pos(copy.get(),id)==0);
        assert(fel_roll_pos(original.get(),1)==0 && fel_roll_pos(original.get(),id)<0);
    }
    assert(!fel_roll_write(roll.get(),32,1,rows.data()));
    assert(!fel_roll_write(roll.get(),32,INT32_MAX,rows.data()));
    assert(fel_roll_count(roll.get())==32);
    for(int id=34;id<=1024;id++){
        rows[0]=id;
        assert(fel_roll_write(roll.get(),id-2,1,rows.data()));
        assert(fel_roll_pos(roll.get(),id)==id-2);
    }
    assert(fel_roll_audit(roll.get(),1024,1));
    assert(fel_roll_pos(roll.get(),INT32_MAX-1)<0 && fel_roll_pos(roll.get(),33)==0);
    std::puts("Resident IDs, sparse lifetime serials, duplicate rejection, unaligned pages and snapshot isolation passed");
}

static void restoredRegister(){
    // A legacy register has complete resident rows but no household cards.
    // Restore must preserve these bytes until the first real planning pass.
    Roll roll(fel_roll_create(),fel_roll_destroy);
    const int32_t rows[]={1,1,2,25*365,1200,3,96,0,2,1,0,26*365,900,3,96,0};
    assert(fel_roll_write(roll.get(),0,2,rows));
    FelPlace sites[2]={};
    auto& home=sites[0];auto& job=sites[1];
    home.id=home.component=1;home.capacity=home.target=2;home.spaces=2;
    job.id=2;job.component=1;job.jobs=job.staff=1;
    auto step=[&](){
        FelCycle s{};s.serial=2;s.hour=1;s.populationCap=2;
        return fel_roll_step(roll.get(),&s,sites,2);
    };
    home.x=std::numeric_limits<float>::quiet_NaN();
    assert(!fel_roll_restore_indexes(roll.get(),sites,2) && !step());
    home.x=0;
    assert(fel_roll_restore_indexes(roll.get(),sites,2));
    FelCard cards[2]={};
    assert(fel_roll_cards(roll.get(),0,2,cards,0));
    for(const auto& a:cards)assert(!a.household && !a.residence && !a.location);
    assert(step() && home.residents==2 && job.filled==1);
    assert(fel_roll_cards(roll.get(),0,2,cards,0));
    for(const auto& a:cards)assert(a.household==1 && a.residence==1 && a.location==1);
    // One old parking reservation has fallen outside the new capacity.
    // Keep the valid one first, and never take it for the displaced driver.
    cards[0].homeBay=cards[0].parked=4097;
    cards[1].homeBay=cards[1].parked=4096;
    assert(fel_roll_cards(roll.get(),0,2,cards,1));
    assert(fel_roll_restore_indexes(roll.get(),sites,2));
    assert(fel_roll_filled(roll.get(),1)==2);
    home.spaces=1;
    assert(step() && fel_roll_parking_audit(roll.get()));
    assert(fel_roll_cards(roll.get(),0,2,cards,0));
    assert(!cards[0].parked && !cards[0].homeBay && cards[1].parked==4096);
    // The pre-graph index is valid, but the road has just been disconnected.
    assert(fel_roll_restore_indexes(roll.get(),sites,2));
    assert(fel_roll_member(roll.get(),2,0,1)==0);
    job.component=2;
    assert(step() && home.residents==2 && job.filled==0);
    assert(fel_roll_member(roll.get(),2,0,1)==-1);
    assert(fel_roll_audit(roll.get(),2,2));
    std::puts("Legacy household repair, changed capacity and disconnected jobs after restore passed");
}

static void scheduledPay(){
    auto payroll=[](int cut){
        Roll r(fel_roll_create(),fel_roll_destroy);
        const int32_t row[]={1,1,2,32*365,20000,0,96,0};
        assert(fel_roll_write(r.get(),0,1,row));
        FelPlace sites[2]={};
        auto& home=sites[0];auto& job=sites[1];
        home.id=home.component=1;home.capacity=home.target=1;home.tax=13;
        job.id=2;job.component=1;job.jobs=job.staff=1;job.wage=10003;
        FelCycle cycle{};
        cycle.hour=25;cycle.advance=1;cycle.serial=cycle.populationCap=1;
        for(int bad:{-1,101}){
            job.hoursCut=bad;
            assert(!fel_roll_step(r.get(),&cycle,sites,2));
        }
        job.hoursCut=cut;
        assert(fel_roll_step(r.get(),&cycle,sites,2));
        assert(cycle.employed==1 && cycle.earners==1 && job.filled==1);
        FelCard card{};
        assert(fel_roll_cards(r.get(),0,1,&card,0));
        assert(cycle.income==job.payroll && cycle.income==card.income);
        assert(cycle.taxes==card.tax && card.tax==card.income*13/100);
        return cycle.income;
    };
    assert(payroll(0)==10003 && payroll(20)==8002);
    std::puts("Short shifts reconcile resident wages, employer payroll and taxes without job loss");
}

static void rosterOrder(){
    Roll live(fel_roll_create(),fel_roll_destroy);
    std::vector<int32_t> records;
    for(int id=1;id<=6;++id)records.insert(records.end(),{id,1,2,28*365,20000,3,96,0});
    assert(fel_roll_write(live.get(),0,6,records.data()));
    FelPlace sites[2]={};
    auto& home=sites[0];auto& job=sites[1];
    home.id=home.component=1;home.capacity=home.target=6;
    job.id=2;job.component=1;job.jobs=job.staff=6;
    FelCycle opening{};opening.populationCap=opening.serial=6;
    assert(fel_roll_step(live.get(),&opening,sites,2));
    const int32_t active[]={5,6};
    assert(fel_roll_shifts(live.get(),active,2)==0);
    job.staff=5;
    FelCycle review{};review.populationCap=review.serial=6;review.hour=1;
    assert(fel_roll_step(live.get(),&review,sites,2));
    assert(job.filled==5 && review.employed==5);
    // The two active workers must keep both their jobs and the same
    // selection order when a delivery dispatcher asks for the nth employee.
    Roll loaded(fel_roll_copy(live.get()),fel_roll_destroy);
    assert(fel_roll_restore_indexes(loaded.get(),sites,2));
    for(int n=0;n<job.filled;++n){
        int row=fel_roll_member(live.get(),2,n,1);
        assert(row==fel_roll_member(loaded.get(),2,n,1));
        assert(row==(n<3?n:n+1));
    }
    std::puts("Roster order across a protected shift, staff reduction and restore passed");
}

static void ownerOrder(){
    // A death can move the last live row into a much earlier slot. The
    // offset for a highway departure still addresses the same owner list.
    Roll roll(fel_roll_create(),fel_roll_destroy);
    const int32_t rows[]={8,1,0,26*365,1200,3,96,0,2,1,0,28*365,900,3,96,0,
                          5,1,0,32*365,2000,3,96,0};
    assert(fel_roll_write(roll.get(),0,3,rows));
    FelPlace home{};
    home.id=home.component=1;
    home.capacity=home.target=home.spaces=3;
    FelCard cards[3]={};
    for(int n=0;n<3;++n){
        auto& a=cards[n];
        a.location=a.residence=1;a.household=rows[8*n];
        a.homeBay=a.parked=4096+n;
    }
    assert(fel_roll_cards(roll.get(),0,3,cards,1));
    assert(fel_roll_restore_indexes(roll.get(),&home,1));
    int32_t ids[3]={};
    assert(fel_roll_free_drivers(roll.get(),1,3,3,ids)==3);
    assert(ids[0]==5 && ids[1]==8 && ids[2]==2);
    std::puts("Owner sampling after row compaction and restore passed");
}

static void travelBoundaries(){
    Roll roll(fel_roll_create(),fel_roll_destroy);
    int32_t rows[]={INT32_MAX,1,0,26*365,INT32_MIN+8,3,96,0,2,1,0,28*365,900,3,96,0};
    assert(fel_roll_write(roll.get(),0,2,rows));
    FelPlace home{};
    home.id=home.component=1;
    home.capacity=home.target=home.spaces=2;
    FelCard cards[2]={};
    for(int i=0;i<2;++i){
        cards[i].location=cards[i].residence=1;
        cards[i].household=rows[i*8];
        cards[i].parked=cards[i].homeBay=4096+i;
    }
    cards[1].travel=INT32_MAX-5;
    assert(fel_roll_cards(roll.get(),0,2,cards,1));
    assert(fel_roll_restore_indexes(roll.get(),&home,1));
    assert(!fel_roll_hold_bay(roll.get(),INT32_MAX,INT64_MIN));
    assert(!fel_roll_arrival(roll.get(),INT32_MAX,4,0,2,9));
    assert(!fel_roll_arrival(roll.get(),2,4,0,2,6));
    assert(!fel_roll_arrival(roll.get(),2,4,INT32_MAX,2,1));
    assert(!fel_roll_medical(roll.get(),2,1,-1));
    assert(!fel_roll_penalty(roll.get(),2,100,-1,0));
    assert(!fel_roll_delivery(roll.get(),2,0,100,0,-1,0));
    assert(!fel_roll_delivery(roll.get(),2,0,100,0,2,2));
    assert(!fel_roll_civic(roll.get(),2,100,-1,20));
    assert(!fel_roll_operator_payment(roll.get(),2,350,30,-1));
    int32_t invited=0;
    assert(!fel_roll_invite(roll.get(),1,INT32_MAX,1,6,0,&invited));
    FelVisit blank{};
    assert(fel_roll_trips(roll.get(),0,0,&blank));
    assert(!fel_roll_trips(roll.get(),0,1,&blank));
    FelCard observed[2]={};
    int32_t result[16]={};
    assert(fel_roll_cards(roll.get(),0,2,observed,0));
    assert(fel_roll_read(roll.get(),0,2,result));
    assert(!std::memcmp(observed,cards,sizeof(cards)) && !std::memcmp(result,rows,sizeof(rows)));
    assert(fel_roll_arrival(roll.get(),INT32_MAX,4,0,2,8));
    assert(fel_roll_arrival(roll.get(),2,4,0,2,5));
    assert(fel_roll_cards(roll.get(),0,2,observed,0));
    assert(fel_roll_read(roll.get(),0,2,result));
    assert(observed[0].location==4 && observed[0].travel==8 && result[4]==INT32_MIN);
    assert(observed[1].location==4 && observed[1].travel==INT32_MAX && result[12]==895);
    assert(fel_roll_parking_audit(roll.get()) && fel_roll_audit(roll.get(),INT32_MAX,2));
    std::puts("Travel limits, rejected arrivals, invalid parking keys and exact cash conservation passed");
}

// Both stops are reachable on foot from their own door. The sites
// themselves have no connecting street, so the train is the only option.
static void emptyTrain(){
    FelLaneState walks[2]{};
    FelDoor doors[2]{};
    FelStop stops[2]{};
    for(int i=0;i<2;i++){
        walks[i].kind=walks[i].side=walks[i].access=1;
        walks[i].run=doors[i].run=i;
        walks[i].x=doors[i].x=float(i*2600);
        doors[i].id=i+1;doors[i].side=1;
        stops[i].run=1-i;stops[i].x=float((1-i)*2600);
        stops[i].line=1;stops[i].stop=i;stops[i].seconds=float(i*180);
        stops[i].serviceSeconds=180;stops[i].every=120;stops[i].reliability=1;
    }
    auto *atlas=fel_atlas_create(walks,2,nullptr,0,2,4096);
    for(int seats:{1,0,1}){
        Roll r(fel_roll_create(),fel_roll_destroy);
        FelPlace sites[2]{};
        sites[0].id=sites[0].component=sites[1].component=1;
        sites[0].capacity=sites[0].target=sites[0].airSeats=1;
        sites[1].id=sites[0].airGate=2;
        FelCycle s{};s.advance=1;s.populationCap=1;s.maxTrips=1;
        assert(fel_roll_step(r.get(),&s,sites,2));
        for(auto& stop:stops)stop.seats=seats;
        assert(fel_atlas_prepare(atlas,doors,2,stops,2,nullptr,0));
        assert(fel_seed_calls(atlas,nullptr,0));
        FelStream flow[2]{};FelBoard boards[2]{};FelFlowResult out{};
        assert(!fel_atlas_assign(atlas,r.get(),doors,2,flow,2,nullptr,boards,2,&out));
        assert(fel_atlas_assign(atlas,r.get(),doors,2,flow,2,stops,boards,2,&out)==1);
        assert(out.requested==1 && out.riding==seats && !out.failed);
    }
    fel_atlas_destroy(atlas);
    std::puts("One seat, suspended service and resumed service share a valid routing cache");
}

static void airportArrival(){
    for(int hour:{0,6,7,26})for(int distance:{0,20000,-1}) {
        Roll r(fel_roll_create(),fel_roll_destroy);
        FelPlace sites[2]{};
        sites[0].id=sites[0].component=sites[1].component=1;
        sites[0].capacity=sites[0].target=sites[0].airSeats=1;
        sites[1].id=sites[0].airGate=2;
        FelCycle s{};
        s.hour=hour;s.advance=1;s.populationCap=1;s.maxTrips=1;
        assert(fel_roll_step(r.get(),&s,sites,2));
        assert(fel_roll_visit_count(r.get())==1);
        FelCard card{};
        assert(fel_roll_card(r.get(),0,&card) && felicity::Account::valid(card));
        assert(card.location==2 && !(card.flags&FEL_CARD_STAY));
        auto *atlas=fel_atlas_create(nullptr,0,nullptr,0,1,0);
        FelDoor doors[2]{};doors[0].id=1;doors[1].id=2;
        doors[1].x=float(distance);doors[1].run=distance<0?-1:0;
        FelStream flow{};FelFlowResult out{};out.hour=hour;
        assert(atlas && !fel_atlas_assign(atlas,r.get(),doors,2,&flow,1,nullptr,nullptr,0,&out));
        assert(fel_atlas_prepare(atlas,doors,2,nullptr,0,nullptr,0));
        assert(!fel_atlas_assign(atlas,r.get(),nullptr,2,&flow,1,nullptr,nullptr,0,&out));
        assert(fel_atlas_assign(atlas,r.get(),doors,2,&flow,1,nullptr,nullptr,0,&out)==1);
        assert(out.requested==1 && (distance<0?out.invalid:distance==0?out.arrived:out.pending)==1);
        assert(fel_roll_card(r.get(),0,&card) && felicity::Account::valid(card));
        assert(!(card.flags&FEL_CARD_STAY) && fel_roll_cards(r.get(),0,1,&card,1));
        fel_atlas_destroy(atlas);
    }
    std::puts("Night and daytime arrivals: immediate, delayed and rejected trips survived card reload");
}

// Resident 8's daily review and scheduled morning shift coincide at 08:00.
static void reviewBeforeCommuting(){
    for(int years:{35,66,113}){
        Roll r(fel_roll_create(),fel_roll_destroy);
        const int32_t row[]={8,1,2,years*365-1,30000,2,95,0};
        assert(fel_roll_write(r.get(),0,1,row));
        FelPlace sites[2]{};
        sites[0].id=sites[0].component=sites[1].component=1;
        sites[0].capacity=sites[0].target=1;
        sites[1].id=2;sites[1].jobs=sites[1].staff=1;
        FelCycle s{};
        s.hour=32;s.advance=1;s.populationCap=1;s.maxTrips=1;s.serial=8;
        assert(fel_roll_step(r.get(),&s,sites,2));
        assert(s.deaths==(years==113));
        assert(fel_roll_visit_count(r.get())==(years==35));
        assert(sites[1].filled==(years==35));
    }
    std::puts("Death and retirement precede the same-hour commute");
}

int main(){
    emptyTrain();
    reviewBeforeCommuting();
    airportArrival();
    travelBoundaries();
    ownerOrder();
    rosterOrder();
    scheduledPay();
    restoredRegister();
    residentIndex();
    shiftContinuity();
    static_assert(sizeof(FelCard)==128);
    std::mt19937 random(0x441ca11u);
    Roll r(fel_roll_create(),fel_roll_destroy);
    std::vector<int32_t> records;
    records.reserve(8*count);
    for(int id=1;id<=count;id++){
        records.insert(records.end(),{id,1,0,20*365,20000,3,96,0});
    }
    assert(fel_roll_write(r.get(),0,count,records.data()));
    std::vector<unsigned char> wire(1+count*sizeof(FelCard));
    std::vector<unsigned char> result(wire.size());
    for(int i=0;i<count;i++) {
        FelCard a{};
        a.income=int32_t(random());a.pension=int32_t(random());a.welfare=int32_t(random());
        a.tax=i==0?INT32_MIN:int32_t(random());a.rent=int32_t(random());a.utilities=int32_t(random());
        a.shopping=INT32_MAX;a.travel=random()>>1;
        a.household=INT32_MAX-i;a.residence=1;a.location=i+1;a.campus=random()>>1;
        a.flags=(random()&0xffff)&~FEL_CARD_STAY;a.happiness=random()%1001;
        a.nextDay=50000000-i;a.historyHead=0x3ffffffe - i;
        if(i==0) {a.flags=65535&~2;a.status=50010000;}
        for(auto& value:a.events)value=random();
        a.homeBay=(INT64_C(1000000000)<<12)-i;
        a.parked=i%2?-(INT64_C(1000000000)<<32):a.homeBay;
        a.due=i?50010000-i:0;a.goal=INT32_MAX-i;
        if(i)a.status=int32_t(random());
        a.recentMode=int32_t(random());
        std::memcpy(wire.data()+1+sizeof(FelCard)*i,&a,sizeof(a));
    }
    assert(fel_roll_cards(r.get(),0,count,wire.data()+1,1));
    assert(fel_roll_cards(r.get(),0,count,result.data()+1,0));
    assert(wire==result);
    Roll clone(fel_roll_copy(r.get()),fel_roll_destroy);
    for(int i=0;i<count;i++){
        FelCard card{};
        assert(fel_roll_card(clone.get(),i,&card));
        assert(!std::memcmp(&card,wire.data()+1+sizeof(FelCard)*i,sizeof(card)));
        assert(fel_roll_pos(r.get(),i+1)==i);
        assert(fel_roll_charge(r.get(),i+1,i%6+1,302));
    }
    assert(fel_roll_cards(clone.get(),0,count,result.data()+1,0) && result==wire);
    assert(fel_roll_cards(r.get(),0,count,result.data()+1,0) && result!=wire);
    auto invalid=wire;
    int32_t corrupt=65536;
    std::memcpy(invalid.data()+1+(count-1)*sizeof(FelCard)+offsetof(FelCard,flags),&corrupt,4);
    assert(!fel_roll_cards(r.get(),0,count,invalid.data()+1,1));
    assert(fel_roll_cards(r.get(),0,count,invalid.data()+1,0) && invalid==result);
    constexpr int city=1'246'507;
    constexpr auto bytes=sizeof(felicity::Account)+sizeof(felicity::LifeEvents);
    std::printf("Accounts: %d unaligned cards • %zu bytes matched • isolated copy and invalid final card rejection passed\n",
        count,wire.size()-1);
    std::printf("Hot %zu + event %zu vs wire %zu bytes • %zu bytes less live payload at %d rows, excluding allocator slack\n",
        sizeof(felicity::Account),sizeof(felicity::LifeEvents),sizeof(FelCard),(sizeof(FelCard)-bytes)*city,city);
}
