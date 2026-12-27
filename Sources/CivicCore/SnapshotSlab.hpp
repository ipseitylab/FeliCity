#pragma once
#include <algorithm>
#include <cstddef>
#include <limits>
#include <utility>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <type_traits>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <sys/mman.h>
#include <unistd.h>

namespace felicity {
// The binary format and contiguous spans exported to Swift are unchanged.
// Aligned snapshots can share untouched macOS VM pages during rendering,
// inspection and autosave. Every simulation worker still owns its writes.
template <class T> requires(std::is_trivially_copyable_v<T> &&
                            std::is_trivially_destructible_v<T> &&
                            (std::is_aggregate_v<T> || std::is_integral_v<T>))
class SnapshotSlab {
    struct Deleter {
        size_t mapped=0;
        void operator()(T* p) const noexcept {
            if(!p)return;
            if(mapped)munmap(p,mapped);
            else std::free(p);
        }
    };
    using Block=std::unique_ptr<T[],Deleter>;
    Block memory;
    size_t length=0,limit=0;
    static size_t pageBytes() noexcept {
        static const auto bytes=static_cast<size_t>(getpagesize());
        return bytes;
    }
    static Block storage(size_t n) {
        if(!n)return {};
        const auto alignment=pageBytes();
        if(n>(std::numeric_limits<size_t>::max()-alignment+1)/sizeof(T))throw std::bad_array_new_length();
        const auto bytes=(n*sizeof(T)+alignment-1)&~(alignment-1);
        if(bytes>=262144) {
            void* p=mmap(nullptr,bytes,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);
            if(p==MAP_FAILED)throw std::bad_alloc();
            return Block{static_cast<T*>(p),Deleter{bytes}};
        }
        Block result{static_cast<T*>(std::aligned_alloc(alignment,bytes)),Deleter{0}};
        if(!result)throw std::bad_alloc();
        return result;
    }
    static void duplicate(T* dest,const T* source,size_t n) noexcept {
        if(!n)return;
        const size_t bytes=n*sizeof(T);
        size_t full=bytes&~(pageBytes()-1);
        if(full<262144 || mach_vm_copy(mach_task_self(),
            reinterpret_cast<mach_vm_address_t>(source),full,
            reinterpret_cast<mach_vm_address_t>(dest))!=KERN_SUCCESS)full=0;
        if(full!=bytes)std::memcpy(reinterpret_cast<std::byte*>(dest)+full,
            reinterpret_cast<const std::byte*>(source)+full,bytes-full);
    }
    void relocate(size_t n) {
        auto ptr=storage(n);
        duplicate(ptr.get(),memory.get(),length);
        memory=std::move(ptr);
        limit=n;
    }
public:
    SnapshotSlab()=default;
    SnapshotSlab(const SnapshotSlab& source)
      :memory(storage(source.limit)),length(source.length),limit(source.limit) {
        duplicate(memory.get(),source.memory.get(),length);
    }
    SnapshotSlab(SnapshotSlab&& source) noexcept
        :memory(std::move(source.memory)),length(std::exchange(source.length,0)),limit(std::exchange(source.limit,0)) {}
    SnapshotSlab& operator=(SnapshotSlab&& source) noexcept {
        if(this==&source)return *this;
        memory=std::move(source.memory);
        length=std::exchange(source.length,0);limit=std::exchange(source.limit,0);
        return *this;
    }
    T& operator[](size_t i) noexcept {return memory[i];}
    const T& operator[](size_t i) const noexcept {return memory[i];}
    size_t capacity()const noexcept{return limit;}
    size_t size()const noexcept{return length;}
    void reserve(size_t n){if(n>limit)relocate(n);}
    void resize(size_t n){
        if(n>limit)relocate(n);
        if(n>length)std::uninitialized_value_construct_n(memory.get()+length,n-length);
        length=n;
    }
    bool empty()const noexcept{return !length;}
    void assign(size_t n,const T& value) {
        if(n!=limit){memory=storage(n);limit=n;}
        length=n;
        if(n)std::uninitialized_fill_n(memory.get(),n,value);
    }
    void shrink_to_fit(){if(length<limit)relocate(length);}
};
}
