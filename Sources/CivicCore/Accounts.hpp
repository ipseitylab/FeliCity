#pragma once
#include "CivicCore.h"
#include <algorithm>
#include <array>
#include <cstdint>
#include <type_traits>

namespace felicity {
// FelCard remains the 128-byte Swift / file representation. Keep the hot
// fields together. The resident page already owns household, last travel mode
// and journal cursor. Only the validated flag word and 0...1000 morale use
// 16 bits. All IDs, cent amounts, event bits and parking keys remain exact.
struct Account {
    int64_t homeBay,parked;
    int32_t residence,campus,location,due,goal,status;
    uint16_t flags,happiness;
    int32_t nextDay;
    int32_t income,pension,welfare,tax,rent,utilities,shopping,travel;

    static constexpr bool validBay(int64_t key) noexcept {
        return key>=-(INT64_C(1000000000)<<32) && key<=(INT64_C(1000000000)<<12);
    }
    static constexpr bool valid(const FelCard& a) noexcept {
        return a.flags>=0 && a.flags<=65535 && a.happiness>=0 && a.happiness<=1000 &&
            a.historyHead>=0 && a.historyHead<0x40000000 &&
            (!(a.flags&FEL_CARD_STAY) || (!(a.flags&2) && a.due==0 && a.status>0 && a.status<=50010000)) &&
            a.household>=0 && a.location>=0 && a.residence>=0 && a.campus>=0 &&
            validBay(a.parked) &&
            a.homeBay>=0 && a.homeBay<=(INT64_C(1000000000)<<12) &&
            a.due>=0 && a.due<=50010000 && a.goal>=0 && a.nextDay>=0 && a.nextDay<=50000000 && a.travel>=0;
    }
    static constexpr Account from(const FelCard& a) noexcept {
        return {a.homeBay,a.parked,a.residence,a.campus,a.location,a.due,a.goal,a.status,
            static_cast<uint16_t>(a.flags),static_cast<uint16_t>(a.happiness),a.nextDay,
            a.income,a.pension,a.welfare,a.tax,a.rent,a.utilities,a.shopping,a.travel};
    }
    FelCard card(int family,int mode,int cursor,const std::array<uint32_t,8>& history)const noexcept {
        FelCard a{income,pension,welfare,tax,rent,utilities,shopping,travel,
            family,residence,campus,location,flags,happiness,nextDay,cursor,{},
            homeBay,parked,due,goal,status,mode};
        std::copy(history.begin(),history.end(),a.events);
        return a;
    }
};
using LifeEvents=std::array<uint32_t,8>;
static_assert(sizeof(Account)==80 && std::is_trivially_copyable_v<Account>);
static_assert(sizeof(LifeEvents)==32 && sizeof(FelCard)==128);
}
