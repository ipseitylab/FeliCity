#pragma once
#include <algorithm>
#include <bit>
#include <cstdint>
#include <cstring>
#include <memory>
#include <span>
#include <vector>

namespace mobility {
constexpr uint16_t None=UINT16_MAX;

// Exact, variable-width, destination-rooted half-second costs. The highest
// representable value is reserved for unreachable lanes, including at 16 bits.
// Four-byte loads can be unaligned. The suffix is owned and always initialized.
class RouteColumn {
public:
    struct View {
        const uint8_t* values=nullptr;
        uint32_t stride=0,mask=0;
        explicit operator bool()const noexcept{return values!=nullptr;}
        uint16_t operator[](size_t lane)const noexcept {
            const size_t bit=lane*stride;
            uint32_t word;
            std::memcpy(&word,values+(bit>>3),sizeof(word));
            uint32_t n=(word>>(bit&7u))&mask;
            return n==mask?None:uint16_t(n);
        }
    };
    static_assert(std::endian::native==std::endian::little);
    void encode(std::span<const uint16_t> input) {
        uint32_t high=0;
        for(const auto value:input)if(value!=None)high=std::max(high,uint32_t(value));
        const auto bitsPerValue=std::bit_width(high+1u);
        const auto bytes=uint32_t((input.size()*bitsPerValue+7u)/8u)+3u;
        values=std::make_unique_for_overwrite<uint8_t[]>(bytes);
        width=bitsPerValue;length=bytes;
        const uint32_t mask=(1u<<width)-1u;
        uint8_t *cursor=values.get();
        if(width==16) {
            std::memcpy(cursor,input.data(),input.size_bytes());
            cursor+=input.size_bytes();
        }else{
            uint32_t bits=0,used=0;
            for(const auto value:input) {
                bits|=(uint32_t(value)&mask)<<used;
                used+=width;
                while(used>=8){*cursor++=uint8_t(bits);bits>>=8;used-=8;}
            }
            if(used)*cursor++=uint8_t(bits);
        }
        std::memset(cursor,0,3);
    }
    View view()const noexcept{return {values.get(),width,(1u<<width)-1u};}
    uint32_t bytes()const noexcept{return length;}
private:
    std::unique_ptr<uint8_t[]> values;
    uint32_t width=0,length=0;
};

// One adjacency slab per direction. Stable insertion order preserves the
// tie-breaking of the editor's original connectors. No per-lane allocation
// remains once the immutable graph has been installed.
template<class T> class Neighbors {
    std::vector<uint32_t> offsets;
    std::vector<T> payload;
public:
    template<class Arc,class Key,class Value>
    void install(size_t nodes,const std::vector<Arc>& arcs,Key key,Value convert) {
        offsets.assign(nodes+1,0u);
        for(const auto& edge:arcs)++offsets[key(edge)+1];
        for(size_t i=1;i<offsets.size();i++)offsets[i]+=offsets[i-1];
        payload.resize(arcs.size());
        auto slots=offsets;
        for(const auto& edge:arcs)payload[slots[key(edge)]++]=convert(edge);
    }
    std::span<const T> operator[](size_t i)const noexcept{
        return std::span<const T>(payload).subspan(offsets[i],offsets[i+1]-offsets[i]);
    }
    size_t bytes()const noexcept {
        return offsets.capacity()*sizeof(uint32_t)+payload.capacity()*sizeof(T);
    }
};
}
