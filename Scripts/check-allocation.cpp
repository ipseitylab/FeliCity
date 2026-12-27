// Link only into this standalone probe. Fail a single allocation on the
// calling thread, leaving the system allocator and other processes alone.
#include "CivicCore.h"
#include "RouteColumns.hpp"
#include <cassert>
#include <cmath>
#include <limits>
#include <cstdio>
#include <cstdlib>
#include <new>

namespace {
thread_local bool failNext = false;
thread_local int failAt = -1;
void *allocate(std::size_t size) {
    if (failNext || (failAt >= 0 && failAt-- == 0)) {
        failNext = false;
        throw std::bad_alloc();
    }
    if (void *p = std::malloc(size ? size : 1)) return p;
    throw std::bad_alloc();
}

template<class F> void fail(const char *what, F operation) {
    failNext = true;
    const bool rejected = operation();
    assert(!failNext && rejected);
    std::printf("Injected allocation failure handled: %s\n", what);
}
}
void *operator new(std::size_t size) { return allocate(size); }
void *operator new[](std::size_t size) { return allocate(size); }
// The terrain scratch buffer uses nothrow new[]. Intercept this overload
// directly, including under AddressSanitizer's replacement allocator.
void *operator new[](std::size_t size, const std::nothrow_t&) noexcept {
    try {return allocate(size);}catch(const std::bad_alloc&){return nullptr;}
}
void operator delete[](void *p, const std::nothrow_t&) noexcept {std::free(p);}
void operator delete(void *p) noexcept { std::free(p); }
void operator delete[](void *p) noexcept { std::free(p); }
void operator delete(void *p, std::size_t) noexcept { std::free(p); }
void operator delete[](void *p, std::size_t) noexcept { std::free(p); }

static void routingFailures() {
    mobility::RouteColumn column;
    const uint16_t before[] = {2, 3, mobility::None}, after[] = {1800, 7000, 30000};
    column.encode(before);
    fail("route column", [&] {
        try {column.encode(after);}
        catch(const std::bad_alloc&) {return true;}
        return false;
    });
    for(int i=0;i<3;++i)assert(column.view()[i]==before[i]);

    FelLaneState lanes[2]{};
    FelDoor door{};
    door.id=door.run=door.side=1;
    for(int i=0;i<2;i++){
        lanes[i].run=i;lanes[i].lane=i;lanes[i].side=lanes[i].access=1;
        lanes[i].length=10;lanes[i].seconds=2;
    }
    FelConnection turn{};
    turn.to=1;turn.seconds=3;turn.green=1;
    int failures=0;
    for(int i=0;i<64;i++){
        auto *atlas=fel_atlas_create(lanes,2,&turn,1,2,4096);
        assert(atlas);
        auto prepare=[&]{return fel_atlas_prepare(atlas,&door,1,nullptr,0,nullptr,0);};
        failAt=i;
        const bool failed=!prepare();
        failAt=-1;
        if(failed){
            ++failures;
            assert(prepare());
        }
        assert(fel_atlas_cost(atlas,0,0,1)==5);
        fel_atlas_destroy(atlas);
        if(!failed)break;
    }
    assert(failures>8);
    std::printf("Routing cache recovered after %d successive allocation failure points\n",failures);
}

int main() {
    std::setbuf(stdout, nullptr);
    routingFailures();
    fail("resident creation", [] { return !fel_roll_create(); });
    auto *roll = fel_roll_create();
    assert(roll);
    int32_t resident[8] = {1, 1, 0, 28*365, 20000, 3, 96, 0};
    assert(fel_roll_write(roll, 0, 1, resident) == 1);
    fail("snapshot copy", [&] { return !fel_roll_copy(roll); });
    assert(fel_roll_count(roll) == 1);
    FelPlace home{};
    home.id = home.component = home.capacity = home.target = 1;
    FelCycle cycle{};
    cycle.populationCap = 5;
    cycle.serial = 1;
    fail("resident step", [&] { return !fel_roll_step(roll, &cycle, &home, 1); });
    assert(fel_roll_step(roll, &cycle, &home, 1) == 1);
    fail("parking audit", [&] { return !fel_roll_parking_audit(roll); });
    assert(fel_roll_parking_audit(roll) == 1);
    FelCard card{};
    assert(fel_roll_card(roll, 0, &card));
    home.spaces = 2;
    card.homeBay = card.parked = 4096;
    assert(fel_roll_cards(roll, 0, 1, &card, 1));
    assert(fel_roll_restore_indexes(roll, &home, 1));
    fail("curb reservation", [&] { return !fel_roll_hold_bay(roll, 1, -71); });
    assert(fel_roll_taken(roll, 4096) && !fel_roll_taken(roll, -71));
    assert(fel_roll_card(roll, 0, &card) && card.parked == 4096);
    assert(fel_roll_hold_bay(roll, 1, -71) && fel_roll_parking_audit(roll));
    const int32_t id = 1, missing=2;
    int32_t count = 123, person = 0;
    fail("shift roster", [&] {return !fel_roll_shifts(roll,&id,1);});
    fail("location report", [&] {return !fel_roll_locations(roll,&missing,&count,1);});
    assert(count == 123);
    fail("campus visit", [&] {return !fel_roll_invite(roll,1,9,1,7,0,&person);});
    assert(!fel_roll_visit_count(roll));
    FelPlace duplicate[2] = {home,home};
    assert(!fel_roll_restore_indexes(roll,duplicate,2));
    assert(!fel_roll_hold_bay(roll,1,0) && !fel_roll_companions(roll,1,1,&person));
    assert(fel_roll_restore_indexes(roll,&home,1) && fel_roll_parking_audit(roll));
    fel_roll_destroy(roll);

    fail("carrier creation", [] { return !fel_carrier_create(nullptr, 0, nullptr, 0, 1, 0); });
    fail("atlas creation", [] { return !fel_atlas_create(nullptr, 0, nullptr, 0, 1, 0); });
    auto *atlas = fel_atlas_create(nullptr, 0, nullptr, 0, 1, 0);
    assert(atlas);
    FelDoor door{};
    door.id = 1;
    door.run = -1;
    door.spaces = 512;
    auto prepare = [&] { return fel_atlas_prepare(atlas, &door, 1, nullptr, 0, nullptr, 0); };
    fail("atlas preparation", [&] { return !prepare(); });
    assert(prepare() == 1);
    door.spaces = 513;
    assert(prepare() == 0);
    FelStop platform{};
    platform.line=platform.seats=platform.transfers=1;
    platform.fare=200;
    auto schedule=[&]{return fel_atlas_prepare(atlas,nullptr,0,&platform,1,nullptr,0);};
    assert(schedule());
    platform.fare=0;
    fail("fare change rebuilds stop cache",[&]{return !schedule();});
    assert(schedule());
    platform.transfers=0;
    fail("transfer change rebuilds stop cache",[&]{return !schedule();});
    assert(schedule());
    FelCall call{};
    fail("train ledger", [&] {return !fel_seed_calls(atlas,&call,1);});
    assert(fel_seed_calls(atlas,&call,1));
    FelStop stop{};
    stop.x = NAN;
    assert(!fel_atlas_prepare(atlas,nullptr,0,&stop,1,nullptr,0));
    stop.x = 0;stop.access = INFINITY;
    assert(!fel_atlas_prepare(atlas,nullptr,0,&stop,1,nullptr,0));
    fel_atlas_destroy(atlas);
    FelLaneState lane{};
    lane.length = INFINITY;
    assert(!fel_atlas_create(&lane,1,nullptr,0,1,0));
    assert(!fel_carrier_create(&lane,1,nullptr,0,1,0));
    lane.length = 1;
    FelConnection turn{};
    turn.seconds = NAN;
    assert(!fel_atlas_create(&lane,1,&turn,1,1,0));
    assert(!fel_carrier_create(&lane,1,&turn,1,1,0));

    FelSupply supply{};
    FelServiceAudit audit{};
    auto utility = [&] { return fel_utility(nullptr, 0, &supply, 1, 2, nullptr, &audit); };
    fail("utility network", [&] { return !utility(); });
    assert(utility() == 1);
    FelConduit pair{};
    pair.v=1;pair.sewer=INT64_MAX;
    FelSupply nodes[2]{};
    nodes[0].local=1;nodes[1].ordinary=1;
    int64_t load=0;
    assert(!fel_utility(&pair,1,nodes,2,2,&load,&audit));
    pair.sewer=INT64_MAX/2;
    assert(fel_utility(&pair,1,nodes,2,2,&load,&audit) && load==1);
    float heights[] = {2, 3, 4, 5};
    FelGrade grade{};
    grade.radius = 10;
    // A malformed section invalidates the batch before the first edit.
    FelGrade sections[2] = {grade,grade};
    sections[0].falloff = 1;
    fel_grade(heights, 2, 0, 0, 1, sections, 2, nullptr);
    assert(heights[0] == 2 && heights[3] == 5);
    grade.falloff = 1;
    fel_grade(heights, 2, 0, 0, NAN, &grade, 1, nullptr);
    assert(heights[0] == 2 && heights[3] == 5);
    fail("terrain scratch", [&] {
        fel_grade(heights, 2, 0, 0, 1, &grade, 1, nullptr);
        return heights[0] == 2 && heights[1] == 3 && heights[2] == 4 && heights[3] == 5;
    });
    std::puts("Native failure paths and 512/513 parking boundary passed");
}
