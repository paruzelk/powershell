// Separate, explicitly invoked FAST2c pilot executable. FAST1/2b helper remains read-only.
#define main fast1_readonly_unused_main
#include "Fast1Probe.cpp"
#undef main
#include <map>
#include <chrono>
#ifdef OPA_FAST6E2_WRITER
#include "Fast6e2Admission.h"
#endif
#if defined(OPA_FAST6E1_OBSERVER) && (!defined(OPA_FAST3A_OBSERVER) || defined(OPA_FAST3B_WRITER))
#error FAST6e1 production-profile transport is read-only until integrated runtime admission
#endif
#ifdef OPA_FAST5
constexpr ULONG PilotMaxGroup=500;
constexpr size_t PilotCountDigits=3;
constexpr uint64_t PilotMaxPrior=250010;
#else
constexpr ULONG PilotMaxGroup=10;
constexpr size_t PilotCountDigits=2;
constexpr uint64_t PilotMaxPrior=10010;
#endif
struct PilotItem {FolderId id,key;uint64_t date;};
struct PilotTable {
    std::set<FolderId> ids;
    std::map<FolderId,std::vector<FolderId>> keys;
    std::vector<PilotItem> eligible;
    ULONG rows=0,missingKeys=0,unsupported=0,missingDates=0;
};
struct Fast4Prior {PilotItem item;bool retry;};
struct PilotRequest {Request pair;uint64_t lower,upper;ULONG limit;std::vector<PilotItem> items;std::vector<Fast4Prior> prior;bool sent=false;};
PilotRequest parsePilot(std::istream& in,bool planned,bool filtered=false,bool withTail=false){
    if(in.peek()==0xef){if(in.get()!=0xef||in.get()!=0xbb||in.get()!=0xbf)throw Failure{"PilotProtocol",E_INVALIDARG};}
#if defined(OPA_FAST6E2_WRITER)
    if(line(in,32)!="OPA-FAST6E2/1")throw Failure{"PilotProtocol",E_INVALIDARG};
#elif defined(OPA_FAST6E1_OBSERVER)
    if(line(in,32)!="OPA-FAST6E1/1")throw Failure{"PilotProtocol",E_INVALIDARG};
#elif defined(OPA_FAST6D2)
    if(line(in,32)!="OPA-FAST6D2/1")throw Failure{"PilotProtocol",E_INVALIDARG};
#else
    if(line(in,32)!="OPA-FAST2C/1")throw Failure{"PilotProtocol",E_INVALIDARG};
#endif
    std::ostringstream base;base<<"OPA-FAST1/3\n";
    for(size_t i=0;i<10;++i)base<<line(in,8192)<<"\n";
    std::istringstream pairInput(base.str());
    auto r=parse(pairInput,false,true);
#if defined(OPA_FAST6E1_OBSERVER) || defined(OPA_FAST6E2_WRITER)
    if(r.profile.empty()||r.profile==L"OPA-FAST2C")throw Failure{"Fast6e1Profile",E_ACCESSDENIED};
#else
    if(r.profile!=L"OPA-FAST2C")throw Failure{"PilotProfile",E_ACCESSDENIED};
#endif
    bool sent=false;
#ifdef OPA_FAST6D2
    const auto dateMode=line(in,1);
    if(dateMode!="R"&&dateMode!="S")throw Failure{"Fast6d2DateMode",E_INVALIDARG};
    sent=dateMode=="S";
#endif
    auto lower=number(line(in,20)),upper=number(line(in,20)),limit=number(line(in,PilotCountDigits));
    if(!lower||upper<=lower||upper>915148800000000000ULL||limit<1||limit>PilotMaxGroup)throw Failure{"PilotBounds",E_INVALIDARG};
    std::vector<PilotItem> items;std::set<FolderId> ids,keys;
    if(planned){
        auto count=number(line(in,PilotCountDigits));if(!count||count>limit)throw Failure{"PilotBounds",E_INVALIDARG};
        for(uint64_t i=0;i<count;++i){
            auto id=hex(line(in,8192)),key=hex(line(in,8192));auto date=number(line(in,20));
            if(date<lower||date>=upper||!ids.insert(id).second||!keys.insert(key).second)throw Failure{"PilotPlan",E_INVALIDARG};
            items.push_back({std::move(id),std::move(key),date});
        }
    }
    std::vector<Fast4Prior> prior;
#ifdef OPA_FAST4
    if(filtered){
        const auto count=number(line(in,6));if(count>PilotMaxPrior)throw Failure{"Fast4PriorLimit",E_INVALIDARG};
        size_t bytes=0;std::set<FolderId> priorIds,priorKeys;
        for(uint64_t i=0;i<count;++i){
            auto id=hex(line(in,8192)),key=hex(line(in,8192));auto date=number(line(in,20));auto retry=line(in,1);
            bytes+=id.size()+key.size();
            if(bytes>64*1024*1024||!priorIds.insert(id).second||!priorKeys.insert(key).second||date<lower||date>=upper||(retry!="0"&&retry!="1"))throw Failure{"Fast4PriorInvalid",E_INVALIDARG};
            prior.push_back({{std::move(id),std::move(key),date},retry=="1"});
        }
    }
#endif
#ifdef OPA_FAST5B
    if(withTail){
        const auto count=number(line(in,3));
        if(!count||count>500||!items.empty())throw Failure{"Fast5bTailBounds",E_INVALIDARG};
        for(uint64_t i=0;i<count;++i){
            auto id=hex(line(in,8192)),key=hex(line(in,8192));auto date=number(line(in,20));
            if(date<lower||date>=upper||!ids.insert(id).second||!keys.insert(key).second)throw Failure{"Fast5bTailIdentity",E_INVALIDARG};
            items.push_back({std::move(id),std::move(key),date});
        }
    }
#else
    (void)withTail;
#endif
    if(in.peek()!=std::char_traits<char>::eof())throw Failure{"TrailingInput",E_INVALIDARG};
    return {std::move(r),lower,upper,static_cast<ULONG>(limit),std::move(items),std::move(prior),sent};
}
ULONG pilotDateTag(bool sent){return sent?PR_CLIENT_SUBMIT_TIME:PR_MESSAGE_DELIVERY_TIME;}
PilotTable scanPilot(SystemMapi& api,IMAPIFolder* folder,uint64_t lower,uint64_t upper,bool source=false,bool sent=false){
    LPMAPITABLE raw=nullptr;auto hr=folder->GetContentsTable(0,&raw);
    Ptr<IMAPITable> table(raw);check(hr,"PilotContents");if(!table)throw Failure{"PilotContents",E_FAIL};
    const ULONG dateTag=pilotDateTag(sent);
    SizedSPropTagArray(4,cols)={4,{PR_ENTRYID,PR_SEARCH_KEY,PR_MESSAGE_CLASS_A,dateTag}};
    check(table->SetColumns(reinterpret_cast<LPSPropTagArray>(&cols),0),"PilotColumns");
    ULONG before=0,after=0;check(table->GetRowCount(0,&before),"PilotCount");
    if(before>250000)throw Failure{"PilotLimit",E_FAIL};
    PilotTable result;size_t bytes=0;
    for(;;){
        Rows rows(api);check(table->QueryRows(256,0,&rows.p),"PilotRows");
        if(!rows.p||rows.p->cRows>256)throw Failure{"PilotRows",E_FAIL};
        if(!rows.p->cRows)break;
        for(ULONG i=0;i<rows.p->cRows;++i){
            auto& row=rows.p->aRow[i];if(row.cValues!=4||!row.lpProps)throw Failure{"PilotRows",E_FAIL};
            auto id=binaryId(row.lpProps[0],PR_ENTRYID,"PilotEntry");
            auto key=optionalPairKey(row.lpProps[1],PR_SEARCH_KEY);
            bytes+=id.size()+key.size();if(bytes>64*1024*1024||!result.ids.insert(id).second||++result.rows>before)throw Failure{"PilotLimit",E_FAIL};
            if(key.empty()){
#ifdef OPA_FAST4
                // Keep original EntryID in the inventory even if SearchKey is absent.
                if(source){++result.missingKeys;continue;}
#endif
                throw Failure{"PilotMissingSearchKey",E_FAIL};
            }
            result.keys[key].push_back(id);
            const auto& cls=row.lpProps[2];const auto& date=row.lpProps[3];
            if(cls.ulPropTag!=PR_MESSAGE_CLASS_A||!cls.Value.lpszA||std::string(cls.Value.lpszA)!="IPM.Note"){++result.unsupported;continue;}
            if(date.ulPropTag!=dateTag){++result.missingDates;continue;}
            uint64_t ticks=(uint64_t(date.Value.ft.dwHighDateTime)<<32)|date.Value.ft.dwLowDateTime;
            if(ticks>=lower&&ticks<upper)result.eligible.push_back({std::move(id),std::move(key),ticks});
        }
    }
    check(table->GetRowCount(0,&after),"PilotCount");if(before!=after||result.rows!=before)throw Failure{"PilotCount",E_FAIL};
    return result;
}
bool uniqueSource(const PilotTable& s,const PilotItem& item){
    auto it=s.keys.find(item.key);
    return it!=s.keys.end()&&it->second.size()==1&&it->second[0]==item.id&&s.ids.count(item.id)==1;
}
std::vector<PilotItem> selectPilot(const PilotTable& s,const PilotTable& d,ULONG limit){
#ifndef OPA_FAST3B_WRITER
    if(d.rows!=0)throw Failure{"PilotDestinationNotEmpty",E_ACCESSDENIED};
#endif
    auto sorted=s.eligible;
    std::sort(sorted.begin(),sorted.end(),[](const PilotItem& a,const PilotItem& b){return a.date!=b.date?a.date<b.date:a.id<b.id;});
    std::vector<PilotItem> out;
    for(const auto& row:sorted){if(uniqueSource(s,row)&&d.keys.count(row.key)==0){out.push_back(row);if(out.size()==limit)break;}}
    return out;
}
#ifdef OPA_FAST4
struct Fast4Selection {std::vector<PilotItem> items;ULONG duplicate=0,collision=0,history=0,ready=0;};
Fast4Selection selectFast4(const PilotTable& s,const PilotTable& d,const std::vector<Fast4Prior>& prior,ULONG limit){
    std::map<FolderId,const Fast4Prior*> byId,byKey;
    for(const auto& p:prior){byId.emplace(p.item.id,&p);byKey.emplace(p.item.key,&p);}
    auto sorted=s.eligible;
    std::sort(sorted.begin(),sorted.end(),[](const PilotItem& a,const PilotItem& b){return a.date!=b.date?a.date<b.date:a.id<b.id;});
    Fast4Selection out;
    for(const auto& row:sorted){
        if(!uniqueSource(s,row)){++out.duplicate;continue;}
        if(d.keys.count(row.key)){++out.collision;continue;}
        const auto id=byId.find(row.id),key=byKey.find(row.key);
        if(id!=byId.end()||key!=byKey.end()){
            if(id==byId.end()||key==byKey.end()||id->second!=key->second||!id->second->retry||id->second->item.date!=row.date){++out.history;continue;}
        }
        ++out.ready;
        if(out.items.size()<limit)out.items.push_back(row);
    }
    return out;
}
void fast4SelfTest(){
    PilotTable s,d;PilotItem a{{1},{11},100},b{{2},{12},110},c{{3},{13},120},e{{4},{14},130},f{{5},{15},140};
    s.ids={{1},{2},{3},{4},{5}};s.keys[{11}]={{1}};s.keys[{12}]={{2}};s.keys[{13}]={{3}};s.keys[{14}]={{4},{9}};s.keys[{15}]={{5}};
    s.eligible={a,b,c,e,f};d.keys[{13}]={{8}};
    auto r=selectFast4(s,d,{{a,false},{b,true}},10);
    if(r.items.size()!=2||r.items[0].id!=b.id||r.items[1].id!=f.id||r.history!=1||r.collision!=1||r.duplicate!=1||r.ready!=2)throw Failure{"Fast4SelfTest",E_FAIL};
    r=selectFast4(s,d,{{a,false},{b,true}},1);
    if(r.items.size()!=1||r.ready!=2)throw Failure{"Fast4SelfTest",E_FAIL};
    auto changed=b;changed.date=111;r=selectFast4(s,d,{{changed,true}},10);
    if(r.history!=1)throw Failure{"Fast4SelfTest",E_FAIL};
}
#endif
#ifdef OPA_FAST5
using PilotIndex=std::map<FolderId,const PilotItem*>;
PilotIndex makePilotIndex(const PilotTable& t){
    PilotIndex result;
    for(const auto& row:t.eligible){if(!result.emplace(row.id,&row).second)throw Failure{"PilotDuplicateEligibleId",E_FAIL};}
    return result;
}
bool indexedPilotMatch(const PilotIndex& index,const FolderId& id,const FolderId& key,uint64_t date){
    auto it=index.find(id);return it!=index.end()&&it->second->key==key&&it->second->date==date;
}
#endif
void validatePilotPlan(const PilotTable& s,const PilotTable& d,const std::vector<PilotItem>& items){
#ifndef OPA_FAST3B_WRITER
    if(d.rows!=0)throw Failure{"PilotDestinationNotEmpty",E_ACCESSDENIED};
#endif
#ifdef OPA_FAST5
    auto index=makePilotIndex(s);
#endif
    for(const auto& row:items){
#ifdef OPA_FAST5
        if(d.keys.count(row.key)||!uniqueSource(s,row)||!indexedPilotMatch(index,row.id,row.key,row.date))
#else
        if(d.keys.count(row.key)||!uniqueSource(s,row)||!std::any_of(s.eligible.begin(),s.eligible.end(),[&](const PilotItem& current){return current.id==row.id&&current.key==row.key&&current.date==row.date;}))
#endif
            throw Failure{"PilotPlanChanged",E_ACCESSDENIED};
    }
}
struct PilotObservation {ULONG moved=0,notMoved=0,unknown=0;};
PilotObservation observePilot(const PilotTable& s,const PilotTable& d,const std::vector<PilotItem>& items,std::ostringstream& report){
    PilotObservation r;
#ifdef OPA_FAST5
    auto siIndex=makePilotIndex(s),diIndex=makePilotIndex(d);
#endif
    for(const auto& item:items){
        const auto si=s.keys.find(item.key),di=d.keys.find(item.key);
        bool sourceAbsent=!s.ids.count(item.id)&&si==s.keys.end();
        bool destAbsent=di==d.keys.end();
        if(sourceAbsent&&!destAbsent&&di->second.size()==1){
            const auto& id=di->second[0];
            // Corroborate exact received timestamp and ordinary class.
#ifdef OPA_FAST5
            if(indexedPilotMatch(diIndex,id,item.key,item.date)){
#else
            if(std::any_of(d.eligible.begin(),d.eligible.end(),[&](const PilotItem& row){return row.id==id&&row.key==item.key&&row.date==item.date;})){
#endif
                ++r.moved;SBinary b{};b.cb=static_cast<ULONG>(id.size());b.lpb=const_cast<BYTE*>(id.data());
                report<<"M "<<hexId(b)<<"\n";continue;
            }
        }
#ifdef OPA_FAST5
        if(uniqueSource(s,item)&&destAbsent&&indexedPilotMatch(siIndex,item.id,item.key,item.date)){
#else
        if(uniqueSource(s,item)&&destAbsent&&std::any_of(s.eligible.begin(),s.eligible.end(),[&](const PilotItem& row){return row.id==item.id&&row.key==item.key&&row.date==item.date;})){
#endif
            ++r.notMoved;report<<"N\n";
        }else{++r.unknown;report<<"U\n";}
    }
    return r;
}
std::string pilotHex(const FolderId& id){SBinary b{};b.cb=static_cast<ULONG>(id.size());b.lpb=const_cast<BYTE*>(id.data());return hexId(b);}
void pilotSelfTest(){
    PilotTable s,d;
    PilotItem a{{1},{11},100},b{{2},{12},200};
    s.rows=2;s.ids={{1},{2}};s.keys[FolderId{11}]={{1}};s.keys[FolderId{12}]={{2}};s.eligible={b,a};
    auto selected=selectPilot(s,d,2);if(selected.size()!=2||selected[0].id!=a.id)throw Failure{"PilotSelfTest",E_FAIL};
    validatePilotPlan(s,d,selected);
    s.keys[FolderId{11}].push_back({3});if(selectPilot(s,d,2).size()!=1)throw Failure{"PilotSelfTest",E_FAIL};
    bool blocked=false;try{validatePilotPlan(s,d,selected);}catch(const Failure& e){blocked=std::string(e.stage)=="PilotPlanChanged";}if(!blocked)throw Failure{"PilotSelfTest",E_FAIL};
    s.keys.erase(FolderId{11});s.ids.erase(FolderId{1});d.rows=1;d.ids={{9}};d.keys[FolderId{11}]={{9}};d.eligible={{{9},{11},100}};
    std::ostringstream out;auto r=observePilot(s,d,selected,out);if(r.moved!=1||r.notMoved!=1||r.unknown||out.str()!="M 09\nN\n")throw Failure{"PilotSelfTest",E_FAIL};
    d.eligible[0].date=101;std::ostringstream changed;r=observePilot(s,d,selected,changed);if(r.unknown!=1||r.notMoved!=1)throw Failure{"PilotSelfTest",E_FAIL};
#ifdef OPA_FAST3B_WRITER
    // Destination contains prior archive; source collision must be excluded.
    s.keys[FolderId{11}]={{1}};s.ids.insert({1});s.rows=2;
    auto next=selectPilot(s,d,2);if(next.size()!=1||next[0].id!=b.id)throw Failure{"PilotSelfTest",E_FAIL};
    validatePilotPlan(s,d,next);
    blocked=false;try{validatePilotPlan(s,d,{a});}catch(const Failure& e){blocked=std::string(e.stage)=="PilotPlanChanged";}if(!blocked)throw Failure{"PilotSelfTest",E_FAIL};
#else
    blocked=false;try{(void)selectPilot(s,d,1);}catch(const Failure& e){blocked=std::string(e.stage)=="PilotDestinationNotEmpty";}if(!blocked)throw Failure{"PilotSelfTest",E_FAIL};
#endif
}
#ifndef OPA_FAST3A_OBSERVER
Ptr<IMsgStore> openPilotWritable(SystemMapi& api,IMAPISession* session,const FolderId& expected){
    // First establish unique provider store match with the original read-only reader.
    auto verified=openPairStore(api,session,expected);
    LPMDB raw=nullptr;auto hr=session->OpenMsgStore(0,static_cast<ULONG>(expected.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(expected.data())),nullptr,MDB_NO_DIALOG|MDB_NO_MAIL|MDB_WRITE,&raw);
    Ptr<IMsgStore> store(raw);check(hr,"PilotWritableStore");if(!store)throw Failure{"PilotWritableStore",E_FAIL};return store;
}
Ptr<IUnknown> openPilotWritableFolder(IMsgStore* store,const FolderId& id){
    ULONG type=0;LPUNKNOWN raw=nullptr;auto hr=store->OpenEntry(static_cast<ULONG>(id.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(id.data())),nullptr,MAPI_MODIFY,&type,&raw);
    Ptr<IUnknown> folder(raw);check(hr,"PilotWritableFolder");if(!folder||type!=MAPI_FOLDER)throw Failure{"PilotWritableFolder",E_FAIL};return folder;
}
#endif
#ifdef OPA_FAST5
using Fast5Clock=std::chrono::steady_clock;
uint64_t fast5Us(Fast5Clock::time_point start){
    return static_cast<uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(Fast5Clock::now()-start).count());
}
void fast5SelfTest(){
    PilotTable s,d;std::vector<PilotItem> items;
    for(unsigned i=0;i<500;++i){
        FolderId id{BYTE(i&255),BYTE(i>>8),1},key{BYTE(i&255),BYTE(i>>8),2};
        PilotItem item{id,key,100+i};items.push_back(item);s.ids.insert(id);s.keys[key]={id};s.eligible.push_back(item);++s.rows;
    }
    validatePilotPlan(s,d,items);
    auto selection=selectFast4(s,d,{},500);if(selection.items.size()!=500||selection.ready!=500)throw Failure{"Fast5SelfTest",E_FAIL};
    for(unsigned i=0;i<499;++i){
        const auto& item=items[i];FolderId id{BYTE(i&255),BYTE(i>>8),3};
        s.ids.erase(item.id);s.keys.erase(item.key);--s.rows;d.ids.insert(id);d.keys[item.key]={id};d.eligible.push_back({id,item.key,item.date});++d.rows;
    }
    s.eligible={items.back()};
    std::ostringstream report;auto observation=observePilot(s,d,items,report);
    if(observation.moved!=499||observation.notMoved!=1||observation.unknown)throw Failure{"Fast5SelfTest",E_FAIL};
    d.eligible[0].date++;std::ostringstream changed;observation=observePilot(s,d,items,changed);
    if(observation.moved!=498||observation.notMoved!=1||observation.unknown!=1)throw Failure{"Fast5SelfTest",E_FAIL};
}
#endif
#ifdef OPA_FAST5B
// The timestamp is set before function-scope destruction, after the body
// has been materialized. The caller measures cleanup through return.
Fast5Clock::time_point fast5bBodyEnd,fast5bWritableEnd;
uint64_t fast5bWritableCleanupUs=0;
#ifdef OPA_FAST5C
// Markers are declared BEFORE the measured resource group, so their
// destructors execute AFTER it. Preserve normal reverse RAII order.
// Timing is enabled only at the successful body boundary.
struct Fast5cCleanup {
    uint64_t inventory=0,folders=0,stores=0,session=0,uninitialize=0,library=0;
};
Fast5cCleanup fast5cCleanup;
struct Fast5cMark {
    uint64_t& value;Fast5Clock::time_point& previous;bool& active;
    ~Fast5cMark() noexcept {
        if(active){
            auto now=Fast5Clock::now();
            value=static_cast<uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(now-previous).count());
            previous=now;
        }
    }
};
void fast5cSelfTest(){
    // Verify marker boundaries without MAPI, including normal reverse
    // destruction order. No timing threshold or sleep-based test.
    struct Trace {std::vector<int>& trace;int id;~Trace(){trace.push_back(id);}};
    std::vector<int> trace;trace.reserve(6);
    Fast5cCleanup c;bool active=false;auto previous=Fast5Clock::now();
    {
        Fast5cMark library{c.library,previous,active};Trace l{trace,6};
        Fast5cMark uninit{c.uninitialize,previous,active};Trace u{trace,5};
        Fast5cMark session{c.session,previous,active};Trace n{trace,4};
        Fast5cMark stores{c.stores,previous,active};Trace s{trace,3};
        Fast5cMark folders{c.folders,previous,active};Trace f{trace,2};
        Fast5cMark inventory{c.inventory,previous,active};Trace i{trace,1};
        previous=Fast5Clock::now();active=true;
    }
    if(trace!=std::vector<int>{1,2,3,4,5,6})throw Failure{"Fast5cSelfTest",E_FAIL};
    uint64_t inactive=123;active=false;
    {Fast5cMark mark{inactive,previous,active};}
    if(inactive!=123)throw Failure{"Fast5cSelfTest",E_FAIL};
}
#endif
void fast5bEmit(const std::string& nonce,const std::string& body,uint64_t parseUs,uint64_t guardUs,uint64_t runUs,uint64_t outerCleanupUs){
    auto t=Fast5Clock::now();
    std::cout<<"OPA-FAST2C/1 "<<nonce<<" "<<body<<std::flush;
    auto flushUs=fast5Us(t);
    std::cout<<"Lifecycle "<<parseUs<<" "<<guardUs<<" "<<runUs<<" "<<fast5bWritableCleanupUs<<" "<<outerCleanupUs<<" "<<flushUs<<"\n"<<std::flush;
#ifdef OPA_FAST5C
    std::cout<<"Cleanup "<<fast5cCleanup.inventory<<" "<<fast5cCleanup.folders<<" "<<fast5cCleanup.stores<<" "<<fast5cCleanup.session<<" "<<fast5cCleanup.uninitialize<<" "<<fast5cCleanup.library<<"\n"<<std::flush;
#endif
}
std::string fast5bPlanBody(const PilotTable& s,const PilotTable& d,const PilotRequest& p,bool withTail){
    auto selected=selectFast4(s,d,p.prior,p.limit);
    std::ostringstream out;
    out<<"Plan "<<selected.items.size()<<"\n";
    for(const auto& item:selected.items)out<<pilotHex(item.id)<<" "<<pilotHex(item.key)<<" "<<item.date<<"\n";
    out<<"Skips "<<s.missingKeys<<" "<<s.unsupported<<" "<<s.missingDates<<" "<<selected.duplicate<<" "<<selected.collision<<" "<<selected.history<<" "<<selected.ready<<"\n";
    if(withTail){
        std::ostringstream rows;auto observation=observePilot(s,d,p.items,rows);
        out<<"Tail "<<observation.moved<<" "<<observation.notMoved<<" "<<observation.unknown<<" "<<s.rows<<" "<<d.rows<<"\n"<<rows.str();
    }
    return out.str();
}
void fast5bSelfTest(){
    PilotTable s,d;PilotRequest p{};p.limit=1;
    PilotItem a{{1},{11},100},b{{2},{12},110};
    s.ids={{2}};s.keys[{12}]={{2}};s.eligible={b};s.rows=1;
    d.ids={{9}};d.keys[{11}]={{9}};d.eligible={{{9},{11},100}};d.rows=1;
    p.items={a};p.prior={{a,false}};
    auto body=fast5bPlanBody(s,d,p,true);
    if(body!="Plan 1\n02 0C 110\nSkips 0 0 0 0 0 0 1\nTail 1 0 0 1 1\nM 09\n")throw Failure{"Fast5bSelfTest",E_FAIL};
    d.eligible[0].date=101;
    body=fast5bPlanBody(s,d,p,true);
    if(body.find("Tail 0 0 1 1 1\nU\n")==std::string::npos)throw Failure{"Fast5bSelfTest",E_FAIL};
    s.eligible.clear();body=fast5bPlanBody(s,d,p,true);
    if(body.find("Plan 0\n")==std::string::npos||body.find("Tail 0 0 1 1 1\nU\n")==std::string::npos)throw Failure{"Fast5bSelfTest",E_FAIL};
}
#endif
std::string runPilot(const PilotRequest& p,const std::string& mode){
#ifdef OPA_FAST5
    auto phase=Fast5Clock::now();
    uint64_t contextUs=0,tablesUs=0,writableUs=0,actionUs=0;
    unsigned scanCount=0;
#endif
    const auto& r=p.pair;
    Handle outlook{OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION|SYNCHRONIZE,FALSE,r.pid)};verifyProcess(outlook.h,r);
#ifdef OPA_FAST5C
    fast5cCleanup={};
    bool cleanupActive=false;
    auto cleanupPrevious=Fast5Clock::now();
    Fast5cMark libraryMark{fast5cCleanup.library,cleanupPrevious,cleanupActive};
    SystemMapi api;
    Fast5cMark uninitMark{fast5cCleanup.uninitialize,cleanupPrevious,cleanupActive};
    Init init(api);
    Fast5cMark sessionMark{fast5cCleanup.session,cleanupPrevious,cleanupActive};
    LPMAPISESSION raw=nullptr;auto profile=r.profile;
#else
    SystemMapi api;Init init(api);LPMAPISESSION raw=nullptr;auto profile=r.profile;
#endif
    auto hr=api.logon(0,profile.data(),nullptr,MAPI_EXTENDED|MAPI_NO_MAIL|MAPI_UNICODE|MAPI_NEW_SESSION,&raw);
    Ptr<IMAPISession> session(raw);check(hr,"IndependentLogon");if(!session)throw Failure{"Session",E_FAIL};
    verifyProfile(api,session.get(),r.profile);
    ULONG same=0;check(session->CompareEntryIDs(static_cast<ULONG>(r.store.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(r.store.data())),static_cast<ULONG>(r.pairDestinationStore.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(r.pairDestinationStore.data())),0,&same),"PairStoreIdentity");
    if(same)throw Failure{"PairStoreIdentity",E_ACCESSDENIED};
#ifdef OPA_FAST5C
    Fast5cMark storeMark{fast5cCleanup.stores,cleanupPrevious,cleanupActive};
#endif
    auto source=openPairStore(api,session.get(),r.store),dest=openPairStore(api,session.get(),r.pairDestinationStore);
#ifdef OPA_FAST5C
    Fast5cMark folderMark{fast5cCleanup.folders,cleanupPrevious,cleanupActive};
#endif
    auto sf=openPairFolder(api,session.get(),source.get(),r.store,r.root,r.pairSourceFolder);
    auto df=openPairFolder(api,session.get(),dest.get(),r.pairDestinationStore,r.pairDestinationRoot,r.pairDestinationFolder);
#ifdef OPA_FAST5
    contextUs=fast5Us(phase);
#ifdef OPA_FAST5C
    Fast5cMark inventoryMark{fast5cCleanup.inventory,cleanupPrevious,cleanupActive};
#endif
    PilotTable s,d;
    if(mode!="--move"){
        phase=Fast5Clock::now();
        s=scanPilot(api,static_cast<IMAPIFolder*>(sf.get()),p.lower,p.upper,true,p.sent);
        d=scanPilot(api,static_cast<IMAPIFolder*>(df.get()),p.lower,p.upper,false,p.sent);
        tablesUs+=fast5Us(phase);scanCount+=2;
    }
    phase=Fast5Clock::now();
#else
    auto s=scanPilot(api,static_cast<IMAPIFolder*>(sf.get()),p.lower,p.upper,true,p.sent),d=scanPilot(api,static_cast<IMAPIFolder*>(df.get()),p.lower,p.upper,false,p.sent);
#endif
    verifyProcess(outlook.h,r);std::ostringstream out;
#ifdef OPA_FAST5
    auto timing=[&](){out<<"Timing "<<contextUs<<" "<<tablesUs<<" "<<writableUs<<" "<<actionUs<<" "<<scanCount<<"\n";};
#endif
#ifdef OPA_FAST5B
    if(mode=="--plan-filtered"||mode=="--plan-tail"){
        out<<fast5bPlanBody(s,d,p,mode=="--plan-tail");
        actionUs=fast5Us(phase);timing();
        auto body=out.str();fast5bBodyEnd=Fast5Clock::now();
#ifdef OPA_FAST5C
        cleanupPrevious=fast5bBodyEnd;cleanupActive=true;
#endif
        return body;
    }
#endif
#ifdef OPA_FAST4
    if(mode=="--plan-filtered"){
        auto selected=selectFast4(s,d,p.prior,p.limit);
        out<<"Plan "<<selected.items.size()<<"\n";
        for(const auto& item:selected.items)out<<pilotHex(item.id)<<" "<<pilotHex(item.key)<<" "<<item.date<<"\n";
        out<<"Skips "<<s.missingKeys<<" "<<s.unsupported<<" "<<s.missingDates<<" "<<selected.duplicate<<" "<<selected.collision<<" "<<selected.history<<" "<<selected.ready<<"\n";
#ifdef OPA_FAST5
        actionUs=fast5Us(phase);timing();
#endif
        return out.str();
    }
#endif
    if(mode=="--plan"){
        auto selected=selectPilot(s,d,p.limit);out<<"Plan "<<selected.size()<<"\n";
        for(const auto& item:selected)out<<pilotHex(item.id)<<" "<<pilotHex(item.key)<<" "<<item.date<<"\n";
    }else if(mode=="--observe"){
        std::ostringstream rows;auto observation=observePilot(s,d,p.items,rows);
        out<<"Observed "<<observation.moved<<" "<<observation.notMoved<<" "<<observation.unknown<<" "<<s.rows<<" "<<d.rows<<"\n"<<rows.str();
    }else{
#ifdef OPA_FAST3A_OBSERVER
        throw Failure{"Arguments",E_ACCESSDENIED};
#else
#ifndef OPA_FAST5
        validatePilotPlan(s,d,p.items);
#else
        phase=Fast5Clock::now();
#endif
        auto ws=openPilotWritable(api,session.get(),r.store),wd=openPilotWritable(api,session.get(),r.pairDestinationStore);
        // Revalidate canonical identities on the writable objects and actual
        // ancestry by reopening within the same store before the sole call.
        auto rs=openPairFolder(api,session.get(),ws.get(),r.store,r.root,r.pairSourceFolder);
        auto rd=openPairFolder(api,session.get(),wd.get(),r.pairDestinationStore,r.pairDestinationRoot,r.pairDestinationFolder);
        auto wsf=openPilotWritableFolder(ws.get(),r.pairSourceFolder);
        auto wdf=openPilotWritableFolder(wd.get(),r.pairDestinationFolder);
        auto sr=inspectParityFolder(api,session.get(),ws.get(),static_cast<IMAPIFolder*>(rs.get()),r.pairSourceFolder,r.store,{},true);
        auto dr=inspectParityFolder(api,session.get(),wd.get(),static_cast<IMAPIFolder*>(rd.get()),r.pairDestinationFolder,r.pairDestinationStore,{},true);
        auto sw=inspectParityFolder(api,session.get(),ws.get(),static_cast<IMAPIFolder*>(wsf.get()),r.pairSourceFolder,r.store,{},true);
        auto dw=inspectParityFolder(api,session.get(),wd.get(),static_cast<IMAPIFolder*>(wdf.get()),r.pairDestinationFolder,r.pairDestinationStore,{},true);
        if(sr.key!=sw.key||dr.key!=dw.key)throw Failure{"PilotWritableIdentity",E_ACCESSDENIED};
#ifdef OPA_FAST5
        writableUs=fast5Us(phase);
        phase=Fast5Clock::now();
        s=scanPilot(api,static_cast<IMAPIFolder*>(wsf.get()),p.lower,p.upper,true,p.sent);
        d=scanPilot(api,static_cast<IMAPIFolder*>(wdf.get()),p.lower,p.upper,false,p.sent);
        tablesUs+=fast5Us(phase);scanCount+=2;
        phase=Fast5Clock::now();
        validatePilotPlan(s,d,p.items);
        writableUs+=fast5Us(phase);
#else
        validatePilotPlan(scanPilot(api,static_cast<IMAPIFolder*>(wsf.get()),p.lower,p.upper,true,p.sent),scanPilot(api,static_cast<IMAPIFolder*>(wdf.get()),p.lower,p.upper,false,p.sent),p.items);
#endif
        std::vector<SBinary> ids;ids.reserve(p.items.size());
        for(const auto& item:p.items){SBinary b{};b.cb=static_cast<ULONG>(item.id.size());b.lpb=const_cast<BYTE*>(item.id.data());ids.push_back(b);}
        ENTRYLIST list{};list.cValues=static_cast<ULONG>(ids.size());list.lpbin=ids.data();
        verifyProcess(outlook.h,r);
        // Single group, never retry. The controller must already have flushed
        // the exact plan/Intent before invoking --move.
#ifdef OPA_FAST5
        phase=Fast5Clock::now();
#endif
        hr=static_cast<IMAPIFolder*>(wsf.get())->CopyMessages(&list,nullptr,static_cast<IMAPIFolder*>(wdf.get()),0,nullptr,MESSAGE_MOVE);
#ifdef OPA_FAST5
        actionUs=fast5Us(phase);
#endif
        out<<"Returned "<<static_cast<uint32_t>(hr)<<" 1\n";
#ifdef OPA_FAST5B
        fast5bWritableEnd=Fast5Clock::now();
#endif
#endif
    }
#if defined(OPA_FAST5B) && !defined(OPA_FAST3A_OBSERVER)
    if(mode=="--move")fast5bWritableCleanupUs=fast5Us(fast5bWritableEnd);
#endif
#ifdef OPA_FAST5
    if(mode!="--move")actionUs=fast5Us(phase);
    timing();
#endif
#ifdef OPA_FAST5B
    auto body=out.str();fast5bBodyEnd=Fast5Clock::now();
#ifdef OPA_FAST5C
    cleanupPrevious=fast5bBodyEnd;cleanupActive=true;
#endif
    return body;
#else
    return out.str();
#endif
}
#ifdef OPA_FAST3B_WRITER
// The controller creates the durable Intent before launch. CREATE_NEW is
// the one-shot native claim. Recovery opens/creates the same file exclusively:
// a delayed orphan cannot claim it after recovery, and an active helper
// prevents recovery. This is an operational fence, not an adversarial sandbox.
HANDLE claimFast3b(const std::string& encoded
#ifdef OPA_FAST6E2_WRITER
    ,bool checkOnly=false
#endif
){
    auto bytes=hex(encoded);if(bytes.empty()||bytes.size()%2||bytes.size()>4096)throw Failure{"GroupGuardPath",E_INVALIDARG};
    std::wstring path;path.reserve(bytes.size()/2);
    for(size_t i=0;i<bytes.size();i+=2){auto c=static_cast<wchar_t>(bytes[i]|(uint16_t(bytes[i+1])<<8));if(!c)throw Failure{"GroupGuardPath",E_INVALIDARG};path.push_back(c);}
    const std::wstring suffix=L".started";
    if(path.size()<12||path[1]!=L':'||path[2]!=L'\\'||path.substr(path.size()-suffix.size())!=suffix)throw Failure{"GroupGuardPath",E_INVALIDARG};
#ifdef OPA_FAST6E2_WRITER
    fast6e2Admission(path);
    if(checkOnly)return nullptr;
#endif
    auto h=CreateFileW(path.c_str(),GENERIC_READ|GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL|FILE_FLAG_WRITE_THROUGH,nullptr);
    if(h==INVALID_HANDLE_VALUE)throw Failure{"GroupGuardClaim",HRESULT_FROM_WIN32(GetLastError())};
    const char marker[]="OPA-FAST3B-STARTED\n";DWORD written=0;
    if(!WriteFile(h,marker,sizeof(marker)-1,&written,nullptr)||written!=sizeof(marker)-1||!FlushFileBuffers(h)){CloseHandle(h);throw Failure{"GroupGuardFlush",E_FAIL};}
    return h;
}
#endif
#ifndef OPA_FAST5D_HOST
int main(int argc,char** argv){
    std::string nonce="-";
    try{
#ifdef OPA_FAST3B_WRITER
        if(argc<2||argc>3)throw Failure{"Arguments",E_INVALIDARG};
        std::string mode=argv[1];
#ifdef OPA_FAST6E2_WRITER
        const bool validateAdmission=(mode=="--validate-admission");
        if(validateAdmission)mode="--move";
#endif
        if((mode=="--move"||mode=="--test-guard")!=(argc==3))throw Failure{"Arguments",E_INVALIDARG};
#ifdef OPA_FAST6E2_WRITER
        if(mode=="--test-guard")throw Failure{"Arguments",E_ACCESSDENIED};
#endif
        if(mode=="--test-guard"){Handle guard{claimFast3b(argv[2])};std::cout<<"OPA-FAST3B GuardClaimed\n";return 0;}
#else
        if(argc!=2)throw Failure{"Arguments",E_INVALIDARG};
        std::string mode=argv[1];
#endif
#ifdef OPA_FAST5C
        if(mode=="--selftest-fast5c"){fast5cSelfTest();std::cout<<"OPA-FAST5C SelfTest 2\n";return 0;}
#endif
#ifdef OPA_FAST5B
        if(mode=="--selftest-fast5b"){fast5bSelfTest();std::cout<<"OPA-FAST5B SelfTest 3\n";return 0;}
#endif
#ifdef OPA_FAST5
        if(mode=="--selftest-fast5"){fast5SelfTest();std::cout<<"OPA-FAST5 SelfTest 3\n";return 0;}
#endif
#ifdef OPA_FAST4
        if(mode=="--selftest-fast4"){fast4SelfTest();std::cout<<"OPA-FAST4 SelfTest 3\n";return 0;}
#endif
        if(mode=="--selftest"){pilotSelfTest();std::cout<<"OPA-FAST2C/1 SelfTest 6\n";return 0;}
#ifdef OPA_FAST6D2
        if(mode=="--selftest-fast6d2"){
            if(pilotDateTag(false)!=PR_MESSAGE_DELIVERY_TIME||pilotDateTag(true)!=PR_CLIENT_SUBMIT_TIME)throw Failure{"Fast6d2DateTag",E_FAIL};
            fast5SelfTest();
            std::cout<<"OPA-FAST6D2 DateModesAndExactGroup PASS\n";return 0;
        }
#ifdef OPA_FAST3A_OBSERVER
        if(mode!="--observe"&&mode!="--validate-move")throw Failure{"Arguments",E_ACCESSDENIED};
#else
        if(mode!="--move"&&mode!="--validate-move")throw Failure{"Arguments",E_ACCESSDENIED};
#endif
#endif
#ifdef OPA_FAST3A_OBSERVER
#ifdef OPA_FAST5B
        if(mode!="--observe"&&mode!="--validate-move"&&mode!="--plan-tail"&&mode!="--plan-filtered"&&mode!="--validate-tail")throw Failure{"Arguments",E_ACCESSDENIED};
#else
        if(mode!="--observe"&&mode!="--validate-move")throw Failure{"Arguments",E_ACCESSDENIED};
#endif
#else
#ifdef OPA_FAST4
#ifdef OPA_FAST5B
        // New writer is only used for exact claims; planning is compiled into the observer.
        if(mode!="--move"&&mode!="--validate-move")throw Failure{"Arguments",E_INVALIDARG};
#else
        if(mode!="--plan-filtered"&&mode!="--validate-filtered"&&mode!="--move"&&mode!="--observe"&&mode!="--validate-move")throw Failure{"Arguments",E_INVALIDARG};
#endif
#else
        if(mode!="--plan"&&mode!="--move"&&mode!="--observe"&&mode!="--validate-plan"&&mode!="--validate-move")throw Failure{"Arguments",E_INVALIDARG};
#endif
#endif
        if(_setmode(_fileno(stdin),_O_BINARY)==-1)throw Failure{"InputMode",E_FAIL};
#ifdef OPA_FAST5B
        auto parseStart=Fast5Clock::now();
        const bool withTail=mode=="--plan-tail"||mode=="--validate-tail";
#ifdef OPA_FAST6E2_WRITER
        char ch;
        while(std::cin.get(ch)){
            if(fast6e2Wire.size()>=10*1024*1024)throw Failure{"Fast6e2WireLimit",E_INVALIDARG};
            fast6e2Wire.push_back(ch);
        }
        if(fast6e2Wire.compare(0,3,"\xEF\xBB\xBF")==0)fast6e2Wire.erase(0,3);
        std::istringstream request(fast6e2Wire);
        auto p=parsePilot(request,true,false);nonce=p.pair.nonce;
#else
        auto p=parsePilot(std::cin,mode=="--move"||mode=="--observe"||mode=="--validate-move",mode=="--plan-filtered"||withTail,withTail);nonce=p.pair.nonce;
#endif
        const auto parseUs=fast5Us(parseStart);
        if(mode=="--validate-tail"){std::cout<<"OPA-FAST2C/1 "<<nonce<<" TailValid "<<p.items.size()<<" Prior "<<p.prior.size()<<"\n";return 0;}
#else
        auto p=parsePilot(std::cin,mode=="--move"||mode=="--observe"||mode=="--validate-move",mode=="--plan-filtered"||mode=="--validate-filtered");nonce=p.pair.nonce;
#endif
#ifdef OPA_FAST4
        if(mode=="--validate-filtered"){std::cout<<"OPA-FAST2C/1 "<<nonce<<" Prior "<<p.prior.size()<<"\n";return 0;}
#endif
        if(mode=="--validate-plan"||mode=="--validate-move"){
#if defined(OPA_FAST6E2_WRITER)
            std::cout<<"OPA-FAST6E2/1 "<<nonce<<" Valid "<<(p.sent?"S":"R")<<" "<<p.items.size()<<"\n";
#elif defined(OPA_FAST6E1_OBSERVER)
            std::cout<<"OPA-FAST6E1/1 "<<nonce<<" Valid "<<(p.sent?"S":"R")<<" "<<p.items.size()<<"\n";
#elif defined(OPA_FAST6D2)
            std::cout<<"OPA-FAST6D2/1 "<<nonce<<" Valid "<<(p.sent?"S":"R")<<" "<<p.items.size()<<"\n";
#else
            std::cout<<"OPA-FAST2C/1 "<<nonce<<" Valid "<<p.items.size()<<"\n";
#endif
            return 0;
        }
#ifdef OPA_FAST3B_WRITER
        if(mode=="--move"){
#ifdef OPA_FAST5B
            auto guardStart=Fast5Clock::now();
#endif
#ifdef OPA_FAST6E2_WRITER
            if(validateAdmission){
                claimFast3b(argv[2],true);
                std::cout<<"OPA-FAST6E2/1 "<<nonce<<" AdmissionChecked\n";return 0;
            }
#endif
            Handle guard{claimFast3b(argv[2])};
#ifdef OPA_FAST5B
            auto guardUs=fast5Us(guardStart);auto start=Fast5Clock::now();
            auto result=runPilot(p,mode);
            auto runUs=fast5Us(start),cleanupUs=fast5Us(fast5bBodyEnd);
            fast5bEmit(nonce,result,parseUs,guardUs,runUs,cleanupUs);return 0;
#else
            auto result=runPilot(p,mode);std::cout<<"OPA-FAST2C/1 "<<nonce<<" "<<result;return 0;
#endif
        }
#endif
#ifdef OPA_FAST5B
        auto start=Fast5Clock::now();
        auto result=runPilot(p,mode);
        auto runUs=fast5Us(start),cleanupUs=fast5Us(fast5bBodyEnd);
        fast5bEmit(nonce,result,parseUs,0,runUs,cleanupUs);return 0;
#else
        auto result=runPilot(p,mode);std::cout<<"OPA-FAST2C/1 "<<nonce<<" "<<result;return 0;
#endif
    }catch(const Failure& e){std::cout<<"OPA-FAST2C/1 "<<nonce<<" Blocked "<<e.stage<<" "<<static_cast<uint32_t>(e.hr)<<"\n";return 2;}
    catch(...){std::cout<<"OPA-FAST2C/1 "<<nonce<<" Blocked Unexpected 0\n";return 3;}
}

#endif // OPA_FAST5D_HOST
