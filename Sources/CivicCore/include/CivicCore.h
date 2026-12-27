#ifndef FELICITY_CIVIC_CORE_H
#define FELICITY_CIVIC_CORE_H
#include <stddef.h>
#include <stdint.h>
#include "PlayerTeam.h"
#ifdef __cplusplus
extern "C" {
#endif
/* Row ranges are half open, destination points at the start of the entire field. */
void fel_elevation_rows(float *dest, int32_t width, int32_t begin, int32_t end);
float fel_survey_phase(uint32_t seed);
void fel_map_rows(float *dest,int32_t width,int32_t begin,int32_t end,int32_t form,
                  uint32_t seed,float relief,float datum,const uint16_t *raster,
                  int32_t side,float low,float high);

typedef struct {
    float ax,az,ay,radius,bx,bz,by,falloff;
    int32_t keepWet;
} FelGrade;
void fel_grade(float *heights, int32_t width, float x, float z, float pitch,
               const FelGrade *sections, int32_t n, const float *wet);
// Civic ABI 2. All fields are fixed-width. Currency and quantities are integral.
// A roll is mutable only inside a unique simulation snapshot.
typedef struct FelRoll FelRoll;
// Degree codes are also used in the optional STUD pages. Zero means there is
// no programme or recorded award. Old education band 4 qualifies as a BA.
enum { FEL_BACHELOR=1, FEL_RESEARCH_MASTERS, FEL_TAUGHT_MASTERS, FEL_DOCTORATE,
       FEL_MBA, FEL_MFA, FEL_PROGRAMS=6, FEL_AID_SAVINGS=30000, FEL_RENT_SHARE=1200,
       FEL_HAS_RESEARCH_MASTERS=1<<(FEL_RESEARCH_MASTERS-1), FEL_PHD_EXPIRED=128 };
typedef struct {
    uint8_t program, award, credits, practice;
    uint8_t days, history; // earlier awards survive a second master's
    uint16_t grant; // last daily housing transfer in cents
} FelStudy;
typedef struct { uint8_t credits, practice; uint16_t minDays, maxDays; } FelStudyGoal;

// These are transient inputs and receipts. Supply them only for teaching
// sites, so cities without universities pay no per-address programme cost.
typedef struct {
    int32_t seats, intake, fee, creditPerClass, supervised; // supervision availability, 0...100%
    int32_t enrolled, entrants, graduates, expired, attending, sessions, waitlisted, unaffordable;
    int32_t student, alumnus, priorResearch;
    int64_t collected, waived;
} FelProgram;
typedef struct {
    int32_t campus, waiver, remote, restricted, seatsPerTeacher;
    int32_t rentGrant, grantPlaces, supported;
    int64_t grants;
    FelProgram programs[FEL_PROGRAMS];
} FelFaculty;

typedef struct {
    int32_t id, component, district, capacity, target, jobs, staff, skill, category, service;
    int32_t road, zone, streetIndex, tax, rent, utility, wage, school, shop, leisure, spaces;
    int32_t welfare, shelter, taxClass[5];
    int32_t sponsored, grant;
    int32_t airGate, airSeats;
    int32_t nursery, middle, senior, university, nursery2, school2, middle2, senior2, university2, places, opening;
    int32_t educationBands[5], eBikes;
    // Insurance cents/day for a registered resident. Employer class
    // 0 absent, 1 employing establishment, 2 civil service.
    int32_t healthPersonal, healthWork, healthPublic, healthClass;
    int32_t members, unsupported, officials;
    int64_t personalPaid, workPaid, publicPaid, civilPaid, companyPaid;
    int32_t catchment[4], admitted[4];
    float x,z, care, education, quality, air, noise, warmth, transit, signal, commute;
    int32_t filled, residents, educated, earners, unwell, enrolled, away, homeless, deaths, patient;
    int64_t payroll, incomeTax, consumption, leases;
    int32_t voices, purchasing, morale, wellness;
    int32_t faculty; // 1-based index into the current hour's faculty buffer
    int32_t hoursCut; // Percent of scheduled hours suspended, 0 for full time.
} FelPlace;

typedef struct {
    int32_t hour, advance, refresh, serial, populationCap, maxTrips;
    float wet, snow;
    int32_t jobs, employed, births, deaths, arrivals, departures, sick, skilled, students, withoutLease;
    int32_t earners, updated, assignments, totalTrips, deferred, workingAge;
    int64_t income, pensions, benefits, taxes, rent, shopping, energy, mobility;
    int64_t before, after, migrantBalance, healthPremium, tuition, campusAid;
    uint64_t digest;
    int32_t moveLimit, admissions;
    // Cents held in the local shareholder account and actually paid this hour.
    int64_t dividendFund, dividends;
} FelCycle;
typedef struct { int32_t actor,home,assets; } FelDeparture;

typedef struct {
    int32_t income, pension, welfare, tax, rent, utilities, shopping, travel;
    int32_t household, residence, campus, location;
    int32_t flags, happiness, nextDay, historyHead;
    uint32_t events[8];
    int64_t homeBay, parked;
    // A stationary campus guest uses status for the release hour.
    // A travelling resident uses status for mode. The flags are exclusive.
    int32_t due, goal, status, recentMode;
} FelCard;

typedef struct {
    int32_t actor, origin, destination, purpose, mode, income;
    int32_t leaveMinute, returnHour;
} FelVisit;

/* Shared by the register, Swift simulation and archive reader. All supported
   integer headcounts are exactly representable even in Float display paths. */
enum { FEL_POPULATION_LIMIT = 1 << 24 };
FelRoll *fel_roll_create(void);
FelRoll *fel_roll_copy(const FelRoll *);
void fel_roll_destroy(FelRoll *);
int32_t fel_roll_count(const FelRoll *);
int64_t fel_roll_bytes(const FelRoll *);
int32_t fel_roll_pos(const FelRoll *,int32_t id);
int32_t fel_roll_card(const FelRoll *,int32_t row,FelCard *);
// Eight native Int32 values per resident. Archive payloads may be unaligned.
int32_t fel_roll_read(const FelRoll *,int32_t row,int32_t count,void *records);
int32_t fel_roll_write(FelRoll *,int32_t row,int32_t count,const void *records);
int32_t fel_roll_cards(FelRoll *,int32_t row,int32_t count,void *data,int32_t writing);
int32_t fel_roll_penalty(FelRoll *,int32_t id,int32_t cents,int32_t day,int32_t offense);
int32_t fel_roll_charge(FelRoll *,int32_t id,int32_t cents,int32_t day);
int32_t fel_roll_delivery(FelRoll *,int32_t buyer,int32_t courier,int32_t price,int32_t tip,int32_t day,int32_t meal);
int32_t fel_roll_trips(const FelRoll *,int32_t row,int32_t count,FelVisit *output);
int32_t fel_roll_leaving(const FelRoll *,FelDeparture *output,int32_t capacity);
int32_t fel_roll_step(FelRoll *,FelCycle *,FelPlace *,int32_t places);
int32_t fel_roll_step_academic(FelRoll *,FelCycle *,FelPlace *,int32_t places,FelFaculty *,int32_t faculties);
int32_t fel_roll_studying(const FelRoll *);
int32_t fel_roll_studies(FelRoll *,int32_t row,int32_t count,void *data,int32_t writing);
FelStudyGoal fel_study_requirements(int32_t program,int32_t researchMasters);
int32_t fel_roll_classmate(const FelRoll *,int32_t program,const int32_t *sites,int32_t count,
                           int32_t actor,int32_t direction);
int32_t fel_roll_card_size(void);
// Working-age residents other than active owner-drivers, or -1 before indexing.
int32_t fel_roll_workforce(const FelRoll *,int32_t home);
int32_t fel_roll_member(const FelRoll *,int32_t home,int32_t offset,int32_t employee);
int32_t fel_roll_companions(const FelRoll *,int32_t actor,int32_t from,int32_t *members);
int32_t fel_roll_arrival(FelRoll *,int32_t actor,int32_t destination,int32_t status,int32_t day,int32_t fare);
int32_t fel_roll_visit_count(const FelRoll *);
// Build household, payroll and space indexes without advancing or modifying the saved accounts.
int32_t fel_roll_restore_indexes(FelRoll *,const FelPlace *,int32_t count);
int32_t fel_roll_hold_bay(FelRoll *,int32_t actor,int64_t bay);
int32_t fel_roll_taken(const FelRoll *,int64_t bay);
int32_t fel_roll_filled(const FelRoll *,int32_t building);
int32_t fel_roll_parking_audit(const FelRoll *);
int32_t fel_roll_civic(FelRoll *,int32_t actor,int32_t price,int32_t day,int32_t kind);
int32_t fel_roll_invite(FelRoll *,int32_t destination,int32_t hour,int32_t limit,int32_t purpose,int32_t minimum,int32_t *actors);
enum { FEL_CARD_STAY = 8, FEL_ON_SHIFT = 16, FEL_OWNER_OPERATOR = 32 };
int32_t fel_roll_free_drivers(const FelRoll *, int32_t skip,int32_t budget,int32_t limit,int32_t *ids);
int32_t fel_roll_shifts(FelRoll *,const int32_t *ids,int32_t n);
int32_t fel_roll_operator_payment(FelRoll *,int32_t id,int32_t cents,int32_t tax,int32_t day);
int32_t fel_roll_stay(FelRoll *,int32_t actor,int32_t release_hour);
int32_t fel_roll_homebound(FelRoll *,int32_t actor,int32_t site,int32_t hour);
int32_t fel_roll_medical(FelRoll *,int32_t actor,int32_t amount,int32_t day);

// Per-hour infrastructure routing. Watts, millilitres or kilobits depending on band.
// Capacity is a bidirectional shared bound. HV and LV meet only at transformers.
typedef struct {
    int32_t u, v, road, length;
    int64_t high, low, water, sewer, heat, data;
} FelConduit;
typedef struct {
    int64_t generation, local, transformer, external, essential, ordinary, exportCap;
    int64_t injected, transformed, sourced, imported, priorityMet, served, exported;
    float pressure, peak;
} FelSupply;
typedef struct {
    int64_t capacity, requested, consumed, networkLoss, imported, exported, injected;
    int32_t saturated, shortestSupply, iterations, blocked;
} FelServiceAudit;
int32_t fel_utility(const FelConduit *,int32_t edges,FelSupply *,int32_t nodes,
                    int32_t service,int64_t *load,FelServiceAudit *);

// Compact reverse reachability and demand assignment. C++ caches are derived;
// only visits in progress, balances and per-link measurements belong to a save.
/* Stable private-vehicle assignment. The actor's vehicle and its powertrain
   must be the same in the macroscopic assignment and in close-up traffic. */
static inline uint32_t fel_owner_random(uint32_t n) {
    n+=0x734bf389u;
    n=(n^(n>>16))*0x7feb352du;
    n=(n^(n>>15))*0x846ca68bu;
    return (n^(n>>16))&0xffffffu;
}
static inline uint32_t fel_owner_model(uint32_t actor) {
    uint32_t v=fel_owner_random(actor*137u+379u);
    if(v<620757u)return 8u;
    if(v<1325401u)return 9u;
    return fel_owner_random(actor*83u+27u)>>21;
}
static inline uint32_t fel_owner_fuel(uint32_t actor) {
    uint32_t model=fel_owner_model(actor);
    return model==3 || model==8 ? 1u:model==4 || model==7 ? 2u:0u;
}
typedef struct FelAtlas FelAtlas;
typedef struct {
    // access = 0 closed, 1 ordinary, 2 reachable only via connecting turns.
    int32_t run, road, lane, side, capacity, kind, access, toll;
    float length, seconds, x, z;
} FelLaneState;
typedef struct {
    int32_t from, to, gate, turn, exit;
    float seconds, green, distance;
} FelConnection;
typedef struct {
    int32_t id, run, side, spaces, restricted, price, discounted, role;
    float x, z, access;
} FelDoor;
typedef struct {
    int32_t line, run, stop, kind, seats, every, fare, transfers;
    float x, z, seconds, wear;
    int32_t phase, back, concourse, firstHour, lastHour;
    float access, reliability, serviceSeconds;
    // 0 for an unconstrained street catchment. A physical entrance
    // specifies a single side of the pedestrian network.
    int32_t entranceSide;
} FelStop;
typedef struct {int32_t platform,run,side; float x,z,seconds;} FelPortal;
/* A departure is identified by the absolute time at its first terminal, its
   line and direction. Every occupied section is reported exactly once. */
typedef struct {
    int64_t start;
    int32_t line, back, stop, boarded, alighted, aboard, changing, waited, earned, spare;
} FelCall;
typedef struct {
    int32_t board, alight, load, peak, denied, changing;
    int64_t income;
} FelBoard;
typedef struct {
    int32_t open, microVehicles, queued, volume, wait, passes, turns, standing;
    float friction, seconds, density, peak;
    uint64_t blocked;
    uint32_t fuelMask;
} FelStream;
typedef struct {
    int32_t hour, interval, price, radius, requested, privateTrips, walk, cycle, riding, transfers;
    int32_t active, pending, arrived, invalid, promoted, full, trapped, reroutes, peakQueue, steps;
    int32_t parked, drivers, failed, late, reachable, signalStops, searches, evictions, abandoned;
    int64_t charged, fares, parking, tolls, cost, delay, metres;
    float rain, ice, demandFactor;
    int32_t policyConflicts;
} FelFlowResult;
FelAtlas *fel_atlas_create(const FelLaneState *,int32_t lanes,const FelConnection *,int32_t turns,int32_t runs,int64_t limit);
void fel_atlas_destroy(FelAtlas *);
// Accepted movements only. Civil seconds relative to the booking hour.
// viaX/Z samples the assigned path, without retaining the router's buffers.
typedef struct {
    int32_t line,start;
    uint16_t wait;
    uint8_t board,off;
} FelRadioRide;
typedef struct {
    int32_t actor,origin,destination,depart,finish,mode;
    float viaX,viaZ;
    FelRadioRide first,second;
} FelRadioTrip;
const FelRadioTrip *fel_radio_trips(const FelAtlas *,int32_t *count);
int32_t fel_roll_locations(const FelRoll *,const int32_t *sites,int32_t *counts,int32_t n);
int32_t fel_seed_calls(FelAtlas *,const FelCall *,int32_t count);
const FelCall *fel_read_calls(FelAtlas *,int32_t *count);
int64_t fel_atlas_resident(const FelAtlas *);
int32_t fel_atlas_prepare(FelAtlas *,const FelDoor *,int32_t n,const FelStop *,int32_t stops,const FelPortal *,int32_t doors);
int32_t fel_atlas_cost(FelAtlas *,int32_t mode,int32_t source,int32_t target);
int32_t fel_roll_offer(const FelRoll *,int32_t sample,int32_t maximum,FelVisit *output);
int32_t fel_atlas_assign(FelAtlas *,FelRoll *,const FelDoor *,int32_t n,FelStream *,int32_t runs,
                         const FelStop *,FelBoard *,int32_t stops,FelFlowResult *);
typedef struct FelCarrier FelCarrier;
typedef struct {
    int32_t count,metres,toll;
    float seconds;
} FelRoadCost;
FelCarrier *fel_carrier_create(const FelLaneState *,int32_t lanes,const FelConnection *,int32_t turns,int32_t runs,int64_t limit);
void fel_carrier_destroy(FelCarrier *);
int64_t fel_carrier_size(const FelCarrier *);
void fel_carrier_warm(FelCarrier *,const int32_t *targets,int32_t count);
int32_t fel_carrier_route(const FelCarrier *,const FelStream *flow,int32_t start,int32_t finish,uint32_t fuel,
                          int32_t *path,int32_t capacity,FelRoadCost *cost);
int32_t fel_roll_audit(const FelRoll *,int32_t serial,int32_t places);
#ifdef __cplusplus
}
#endif
#endif
