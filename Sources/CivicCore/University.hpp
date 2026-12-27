#pragma once

// Included after the resident store in Residents.cpp. No component of the
// university model keeps a pointer into the hourly Swift buffers.
struct Admissions {
    FelRoll& roll;
    FelCycle& cycle;
    FelPlace* sites;
    FelFaculty* faculties;
    std::unordered_map<int,std::vector<int>> wings;
    using Departments=std::array<std::vector<int>,FEL_PROGRAMS>;
    std::unordered_map<int,Departments> alternatives;
    std::vector<int> applicants;
    struct Tenant {int student, site, amount;};
    std::unordered_map<int,std::vector<Tenant>> assistance;

    FelFaculty& school(int j) const {return faculties[sites[j].faculty-1];}
    FelProgram& course(int j,int program) const {return school(j).programs[program-1];}
    Admissions(FelRoll& r,FelCycle& s,FelPlace* places,FelFaculty* data,int n):
        roll(r),cycle(s),sites(places),faculties(data) {
        if(!data)return;
        for(int j=0;j<n;j++)if(sites[j].faculty && sites[j].places>0 && !school(j).restricted){
            const int campus=school(j).campus;
            wings[campus].push_back(j);
            // A specialist may be at a third university. Index one entry
            // per reachable institution and programme, in stable lot order.
            auto& courses=alternatives[sites[j].component];
            for(int p=0;p<FEL_PROGRAMS;p++)if(school(j).programs[p].seats){
                auto& options=courses[p];
                if(std::none_of(options.begin(),options.end(),[&](int at){return school(at).campus==campus;}))
                    options.push_back(j);
            }
        }
    }

    // Returning students have first claim on a place. A closed intake is a
    // teach-out, not an instruction to expel everyone already studying.
    int vacancy(int first,int previous,int id,int program,bool returning,int& full) const {
        const auto& entry=sites[first];
        const auto campus=school(first).campus;
        auto open=[&](int j){
            if(sites[j].component!=entry.component)return false;
            auto& p=course(j,program);
            if(!p.seats || (!returning && !p.intake))return false;
            if(full<0)full=j;
            return sites[j].enrolled<sites[j].places && p.enrolled<(returning?p.seats:p.intake);
        };
        if(school(first).restricted)return open(first)?first:-1;
        if(previous>=0 && sites[previous].faculty && school(previous).campus==campus &&
           !school(previous).restricted && open(previous))return previous;
        auto it=wings.find(campus);
        if(it==wings.end())return -1;
        const auto& list=it->second;
        const size_t start=hash32(uint32_t(id)*547u+uint32_t(campus))%list.size();
        for(size_t k=0;k<list.size();k++){
            int j=list[(start+k)%list.size()];
            if(open(j))return j;
        }
        return -1;
    }

    // Stable interests, not a fresh lottery on every opening. Workers
    // enrol full-time only after accepting a place. Weekend MBAs retain
    // their jobs. A small honours group can enter a PhD directly.
    int interest(int i) const {
        const auto& r=roll;
        const int age=r.at(i,Age)/365;
        if(age<18 || (r.cards[i].flags&(FEL_ON_SHIFT|FEL_OWNER_OPERATOR)))return 0;
        if(r.program(i))return r.program(i);
        const int degree=r.at(i,Degree);
        const bool employed=r.at(i,Job)>0;
        const int job=r.refs[i].worker;
        const bool faculty=job>=0 && sites[job].faculty;
        const uint32_t seed=hash32(uint32_t(r.at(i,ID))*2999u);
        const int intent=int(seed%100);
        if(degree<4){
            if(degree<2 || age>=25 || faculty || (employed && intent>=38))return 0;
            return FEL_BACHELOR;
        }
        const int award=r.studies.empty()?0:r.studies[i].award;
        if(award==FEL_DOCTORATE || age>=66 || (!r.studies.empty() && (r.studies[i].history&FEL_PHD_EXPIRED)))return 0;
        if(employed && age>=24 && intent<9 && award!=FEL_MBA)return FEL_MBA;
        if(faculty)return 0; // do not withdraw a lecturer after offering their classes
        if((employed && (age>=36 || intent>=20)) || (!employed && (age>=45 || intent>=60)))return 0;
        if(award>FEL_BACHELOR)return FEL_DOCTORATE;
        const int field=int((seed/100)%100);
        if(field<8)return FEL_DOCTORATE;
        if(field<28)return FEL_MFA;
        return field<58?FEL_RESEARCH_MASTERS:FEL_TAUGHT_MASTERS;
    }

    bool confer(int i,int previous) const {
        if(cycle.hour%24!=6 || previous<0 || !sites[previous].faculty || !sites[previous].places)return false;
        auto& study=roll.studies[i];
        const auto goal=requirements(study);
        if(study.days<goal.minDays)return false;
        auto& program=course(previous,study.program);
        if(study.credits<goal.credits || study.practice<goal.practice){
            if(!goal.maxDays || study.days<goal.maxDays)return false;
            // The final permitted day is inclusive. Failure to defend
            // preserves the previous degree, without issuing a PhD.
            ++program.expired;
            roll.record(i,cycle.hour/24,31,study.program);
            study={0,study.award,0,0,0,uint8_t(study.history|FEL_PHD_EXPIRED),0};
            return true;
        }
        if(!program.seats)return false;
        int& degree=roll.at(i,Degree);
        if(unsigned(degree)>4)return false;
        if(degree<4){
            auto& bands=roll.members[roll.refs[i].home].educationBands;
            --bands[degree];++bands[4];roll.skilled+=(degree<3);
            degree=4;roll.record(i,cycle.hour/24,3,degree);
        }
        roll.record(i,cycle.hour/24,30,study.program);
        ++program.graduates;
        if(!program.alumnus)program.alumnus=roll.at(i,ID);
        const auto earlier=study.award ? (1u<<(study.award-1)):0;
        study={0,study.program,0,0,0,uint8_t(study.history | earlier | (1u<<(study.program-1))),0};
        return true;
    }

    void apply(int i,int previous,int wanted) {
        auto& r=roll;
        const int id=r.at(i,ID);
        auto& home=sites[r.refs[i].home];
        const bool returning=r.program(i)>0;
        const bool stay=returning && previous>=0 && sites[previous].faculty && !school(previous).restricted;
        const int choices[]={stay?previous:-1,r.lookup(home.university),r.lookup(home.university2)};
        const std::vector<int>* extra=nullptr;
        if(wanted && home.component>0){
            const auto found=alternatives.find(home.component);
            if(found!=alternatives.end())extra=&found->second[wanted-1];
        }
        int full=-1,pricedOut=-1;
        const int total=3+(extra?int(extra->size()):0);
        for(int attempt=0;attempt<total;attempt++){
            const int first=attempt<3 ? choices[attempt]:(*extra)[attempt-3];
            if(first<0 || sites[first].component!=home.component)continue;
            if(attempt>0 && attempt<3 && choices[0]==first)continue;
            if(attempt>=3 && std::any_of(std::begin(choices),std::end(choices),[&](int local){
                return local>=0 && sites[local].faculty && !school(local).restricted &&
                       sites[local].component==home.component && school(local).campus==school(first).campus;
            }))continue;
            if(!sites[first].faculty){
                if(!returning && r.at(i,Age)<25*365 && !r.at(i,Job) && r.at(i,Degree)<4 &&
                    sites[first].enrolled<sites[first].places){
                    r.cards[i].campus=sites[first].id;++sites[first].enrolled;
                    return;
                }
                continue;
            }
            // A new building can move today's registered students between
            // classrooms. New terms and resumptions start at the next 06:00.
            const bool registration=cycle.hour%24==6;
            if(!wanted || (!registration && !returning))continue;
            const int at=vacancy(first,previous,id,wanted,returning,full);
            if(at<0)continue;
            // A student's old department may have closed before the review.
            // The receiving faculty checks the completed record before
            // billing, accruing another day, or admitting them to class.
            if(returning && at!=previous && confer(i,at))return;
            auto& site=sites[at];
            auto& p=course(at,wanted);
            int& cash=r.at(i,Cash);
            const int aid=cash<FEL_AID_SAVINGS ? p.fee*school(at).waiver/100:0;
            const int due=p.fee-aid;
            if(registration && due>0 && cash<due){if(pricedOut<0)pricedOut=at;continue;}
            if(wanted!=FEL_MBA && r.refs[i].worker>=0)r.detach(i,true);
            auto& study=r.studies[i];
            if(!returning){
                study.program=uint8_t(wanted);++p.entrants;
                r.record(i,cycle.hour/24,29,wanted);
            }
            r.cards[i].campus=site.id;++site.enrolled;++p.enrolled;
            if(wanted==FEL_DOCTORATE && hasResearchMaster(study))++p.priorResearch;
            if(!p.student)p.student=id;
            // Openings and repairs may trigger a second assignment on the
            // same day. Only the scheduled 06:00 round can charge tuition.
            if(registration){
                const auto goal=requirements(study);
                if(study.days<std::max(goal.minDays,goal.maxDays))++study.days;
                const auto& f=school(at);
                if(cash<FEL_AID_SAVINGS && f.rentGrant && f.grantPlaces &&
                   home.rent>FEL_RENT_SHARE && !(r.cards[i].flags&1)){
                    const auto grant=std::min(f.rentGrant,home.rent-FEL_RENT_SHARE);
                    assistance[f.campus].push_back({i,at,grant});
                }
                if(due>0){
                    cash-=due;r.funds-=due;cycle.tuition+=due;p.collected+=due;
                    r.record(i,cycle.hour/24,28,due/100);
                }
                p.waived+=aid;
            }
            return;
        }
        if(pricedOut>=0)++course(pricedOut,wanted).unaffordable;
        else if(full>=0)++course(full,wanted).waitlisted;
    }

    void consider(int i,int previous) {
        auto& r=roll;
        if(r.program(i)){
            if(cycle.hour%24==6)r.studies[i].grant=0;
            else if(previous<0)return;
            if(!confer(i,previous))apply(i,previous,r.program(i));
            return;
        }
        const auto& h=sites[r.refs[i].home];
        if(!(h.university || h.university2))return;
        const bool ordinary=r.at(i,Age)<25*365 && !r.at(i,Job) && r.at(i,Degree)<4;
        if(ordinary || (faculties && interest(i)))applicants.push_back(i);
    }
    void admit() {
        for(int i:applicants)apply(i,-1,faculties?interest(i):0);
        // One pool per college. A building cannot multiply the number of
        // grants. Prioritise the lowest balance, with a stable tie-break.
        for(auto& [_,tenants]:assistance){
            const auto before=[&](const Tenant& a,const Tenant& b){
                const int x=roll.at(a.student,Cash),y=roll.at(b.student,Cash);
                return x!=y ? x<y:roll.at(a.student,ID)<roll.at(b.student,ID);
            };
            const int count=std::min(int(tenants.size()),school(tenants.front().site).grantPlaces);
            std::partial_sort(tenants.begin(),tenants.begin()+count,tenants.end(),before);
            for(int k=0;k<count;k++){
                const auto& grant=tenants[k];
                auto& f=school(grant.site);
                roll.at(grant.student,Cash)+=grant.amount;
                roll.studies[grant.student].grant=uint16_t(grant.amount);
                roll.funds+=grant.amount;
                cycle.campusAid+=grant.amount;
                f.grants+=grant.amount;++f.supported;
            }
        }
    }
};

// A 13:00 roll call uses the location committed by the transport system.
// Independent study earns partial credit, never a lab, studio or case day.
void recordClasses(FelRoll& r,const FelCycle& s,FelPlace* sites,FelFaculty* faculties){
    const bool weekend=s.hour/24%7>=5;
    for(int i=0;i<r.size;i++){
        auto& study=r.studies[i];
        if(!study.program || (study.program==FEL_MBA)!=weekend)continue;
        const auto& card=r.cards[i];
        const int at=r.lookup(card.campus);
        if(at<0 || !sites[at].faculty || !sites[at].places)continue;
        auto& f=faculties[sites[at].faculty-1];
        auto& course=f.programs[study.program-1];
        if(!course.seats)continue;
        const auto goal=requirements(study);
        const auto& home=sites[r.refs[i].home];
        const bool present=!(card.flags&2) && card.location==sites[at].id;
        const bool online=f.remote && !(card.flags&2) && card.location==home.id && home.signal>=.5f;
        ++course.sessions;
        if(present || online)++course.attending;
        const bool project=study.program==FEL_MBA ? r.at(i,Job)>0 && (present || online):
            study.program==FEL_MFA ? present:present || online;
        if(project && course.supervised>0 && study.practice<goal.practice){
            const uint32_t day=uint32_t(s.hour/24);
            const auto slot=hash32(uint32_t(r.at(i,ID))*479u+day*229u+study.program)%100;
            if(slot<unsigned(course.supervised))++study.practice;
        }
        study.credits=uint8_t(std::min(int(goal.credits),study.credits+(present || online?course.creditPerClass:1)));
    }
}
