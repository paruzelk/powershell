// Separate, explicitly invoked FAST2c pilot executable. FAST1/2b helper remains read-only.
#define main fast1_readonly_unused_main
#include "Fast1Probe.cpp"
#undef main
#include <map>
struct PilotItem {FolderId id,key;uint64_t date;};
struct PilotTable {
    std::set<FolderId> ids;
    std::map<FolderId,std::vector<FolderId>> keys;
    std::vector<PilotItem> eligible;
    ULONG rows=0;
};
struct PilotRequest {Request pair;uint64_t lower,upper;ULONG limit;std::vector<PilotItem> items;};
PilotRequest parsePilot(std::istream& in,bool planned){
    if(in.peek()==0xef){if(in.get()!=0xef||in.get()!=0xbb||in.get()!=0xbf)throw Failure{"PilotProtocol",E_INVALIDARG};}
    if(line(in,32)!="OPA-FAST2C/1")throw Failure{"PilotProtocol",E_INVALIDARG};
    std::ostringstream base;base<<"OPA-FAST1/3\n";
    for(size_t i=0;i<10;++i)base<<line(in,8192)<<"\n";
    std::istringstream pairInput(base.str());
    auto r=parse(pairInput,false,true);
    if(r.profile!=L"OPA-FAST2C")throw Failure{"PilotProfile",E_ACCESSDENIED};
    auto lower=number(line(in,20)),upper=number(line(in,20)),limit=number(line(in,2));
    if(!lower||upper<=lower||upper>915148800000000000ULL||limit<1||limit>10)throw Failure{"PilotBounds",E_INVALIDARG};
    std::vector<PilotItem> items;std::set<FolderId> ids,keys;
    if(planned){
        auto count=number(line(in,2));if(!count||count>limit)throw Failure{"PilotBounds",E_INVALIDARG};
        for(uint64_t i=0;i<count;++i){
            auto id=hex(line(in,8192)),key=hex(line(in,8192));auto date=number(line(in,20));
            if(date<lower||date>=upper||!ids.insert(id).second||!keys.insert(key).second)throw Failure{"PilotPlan",E_INVALIDARG};
            items.push_back({std::move(id),std::move(key),date});
        }
    }
    if(in.peek()!=std::char_traits<char>::eof())throw Failure{"TrailingInput",E_INVALIDARG};
    return {std::move(r),lower,upper,static_cast<ULONG>(limit),std::move(items)};
}
PilotTable scanPilot(SystemMapi& api,IMAPIFolder* folder,uint64_t lower,uint64_t upper){
    LPMAPITABLE raw=nullptr;auto hr=folder->GetContentsTable(0,&raw);
    Ptr<IMAPITable> table(raw);check(hr,"PilotContents");if(!table)throw Failure{"PilotContents",E_FAIL};
    SizedSPropTagArray(4,cols)={4,{PR_ENTRYID,PR_SEARCH_KEY,PR_MESSAGE_CLASS_A,PR_MESSAGE_DELIVERY_TIME}};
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
            if(key.empty())throw Failure{"PilotMissingSearchKey",E_FAIL};
            result.keys[key].push_back(id);
            const auto& cls=row.lpProps[2];const auto& date=row.lpProps[3];
            if(cls.ulPropTag!=PR_MESSAGE_CLASS_A||!cls.Value.lpszA||std::string(cls.Value.lpszA)!="IPM.Note"||date.ulPropTag!=PR_MESSAGE_DELIVERY_TIME)continue;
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
void validatePilotPlan(const PilotTable& s,const PilotTable& d,const std::vector<PilotItem>& items){
#ifndef OPA_FAST3B_WRITER
    if(d.rows!=0)throw Failure{"PilotDestinationNotEmpty",E_ACCESSDENIED};
#endif
    for(const auto& row:items){
        if(d.keys.count(row.key)||!uniqueSource(s,row)||!std::any_of(s.eligible.begin(),s.eligible.end(),[&](const PilotItem& current){return current.id==row.id&&current.key==row.key&&current.date==row.date;}))
            throw Failure{"PilotPlanChanged",E_ACCESSDENIED};
    }
}
struct PilotObservation {ULONG moved=0,notMoved=0,unknown=0;};
PilotObservation observePilot(const PilotTable& s,const PilotTable& d,const std::vector<PilotItem>& items,std::ostringstream& report){
    PilotObservation r;
    for(const auto& item:items){
        const auto si=s.keys.find(item.key),di=d.keys.find(item.key);
        bool sourceAbsent=!s.ids.count(item.id)&&si==s.keys.end();
        bool destAbsent=di==d.keys.end();
        if(sourceAbsent&&!destAbsent&&di->second.size()==1){
            const auto& id=di->second[0];
            // Corroborate exact received timestamp and ordinary class.
            if(std::any_of(d.eligible.begin(),d.eligible.end(),[&](const PilotItem& row){return row.id==id&&row.key==item.key&&row.date==item.date;})){
                ++r.moved;SBinary b{};b.cb=static_cast<ULONG>(id.size());b.lpb=const_cast<BYTE*>(id.data());
                report<<"M "<<hexId(b)<<"\n";continue;
            }
        }
        if(uniqueSource(s,item)&&destAbsent&&std::any_of(s.eligible.begin(),s.eligible.end(),[&](const PilotItem& row){return row.id==item.id&&row.key==item.key&&row.date==item.date;})){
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
std::string runPilot(const PilotRequest& p,const std::string& mode){
    const auto& r=p.pair;
    Handle outlook{OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION|SYNCHRONIZE,FALSE,r.pid)};verifyProcess(outlook.h,r);
    SystemMapi api;Init init(api);LPMAPISESSION raw=nullptr;auto profile=r.profile;
    auto hr=api.logon(0,profile.data(),nullptr,MAPI_EXTENDED|MAPI_NO_MAIL|MAPI_UNICODE|MAPI_NEW_SESSION,&raw);
    Ptr<IMAPISession> session(raw);check(hr,"IndependentLogon");if(!session)throw Failure{"Session",E_FAIL};
    verifyProfile(api,session.get(),r.profile);
    ULONG same=0;check(session->CompareEntryIDs(static_cast<ULONG>(r.store.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(r.store.data())),static_cast<ULONG>(r.pairDestinationStore.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(r.pairDestinationStore.data())),0,&same),"PairStoreIdentity");
    if(same)throw Failure{"PairStoreIdentity",E_ACCESSDENIED};
    auto source=openPairStore(api,session.get(),r.store),dest=openPairStore(api,session.get(),r.pairDestinationStore);
    auto sf=openPairFolder(api,session.get(),source.get(),r.store,r.root,r.pairSourceFolder);
    auto df=openPairFolder(api,session.get(),dest.get(),r.pairDestinationStore,r.pairDestinationRoot,r.pairDestinationFolder);
    auto s=scanPilot(api,static_cast<IMAPIFolder*>(sf.get()),p.lower,p.upper),d=scanPilot(api,static_cast<IMAPIFolder*>(df.get()),p.lower,p.upper);
    verifyProcess(outlook.h,r);std::ostringstream out;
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
        validatePilotPlan(s,d,p.items);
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
        validatePilotPlan(scanPilot(api,static_cast<IMAPIFolder*>(wsf.get()),p.lower,p.upper),scanPilot(api,static_cast<IMAPIFolder*>(wdf.get()),p.lower,p.upper),p.items);
        std::vector<SBinary> ids;ids.reserve(p.items.size());
        for(const auto& item:p.items){SBinary b{};b.cb=static_cast<ULONG>(item.id.size());b.lpb=const_cast<BYTE*>(item.id.data());ids.push_back(b);}
        ENTRYLIST list{};list.cValues=static_cast<ULONG>(ids.size());list.lpbin=ids.data();
        verifyProcess(outlook.h,r);
        // Single group, never retry. The controller must already have flushed
        // the exact plan/Intent before invoking --move.
        hr=static_cast<IMAPIFolder*>(wsf.get())->CopyMessages(&list,nullptr,static_cast<IMAPIFolder*>(wdf.get()),0,nullptr,MESSAGE_MOVE);
        out<<"Returned "<<static_cast<uint32_t>(hr)<<" 1\n";
#endif
    }
    return out.str();
}
#ifdef OPA_FAST3B_WRITER
// The controller creates the durable Intent before launch. CREATE_NEW is
// the one-shot native claim. Recovery opens/creates the same file exclusively:
// a delayed orphan cannot claim it after recovery, and an active helper
// prevents recovery. This is an operational fence, not an adversarial sandbox.
HANDLE claimFast3b(const std::string& encoded){
    auto bytes=hex(encoded);if(bytes.empty()||bytes.size()%2||bytes.size()>4096)throw Failure{"GroupGuardPath",E_INVALIDARG};
    std::wstring path;path.reserve(bytes.size()/2);
    for(size_t i=0;i<bytes.size();i+=2){auto c=static_cast<wchar_t>(bytes[i]|(uint16_t(bytes[i+1])<<8));if(!c)throw Failure{"GroupGuardPath",E_INVALIDARG};path.push_back(c);}
    const std::wstring suffix=L".started";
    if(path.size()<12||path[1]!=L':'||path[2]!=L'\\'||path.substr(path.size()-suffix.size())!=suffix)throw Failure{"GroupGuardPath",E_INVALIDARG};
    auto h=CreateFileW(path.c_str(),GENERIC_READ|GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL|FILE_FLAG_WRITE_THROUGH,nullptr);
    if(h==INVALID_HANDLE_VALUE)throw Failure{"GroupGuardClaim",HRESULT_FROM_WIN32(GetLastError())};
    const char marker[]="OPA-FAST3B-STARTED\n";DWORD written=0;
    if(!WriteFile(h,marker,sizeof(marker)-1,&written,nullptr)||written!=sizeof(marker)-1||!FlushFileBuffers(h)){CloseHandle(h);throw Failure{"GroupGuardFlush",E_FAIL};}
    return h;
}
#endif
int main(int argc,char** argv){
    std::string nonce="-";
    try{
#ifdef OPA_FAST3B_WRITER
        if(argc<2||argc>3)throw Failure{"Arguments",E_INVALIDARG};
        std::string mode=argv[1];
        if((mode=="--move"||mode=="--test-guard")!=(argc==3))throw Failure{"Arguments",E_INVALIDARG};
        if(mode=="--test-guard"){Handle guard{claimFast3b(argv[2])};std::cout<<"OPA-FAST3B GuardClaimed\n";return 0;}
#else
        if(argc!=2)throw Failure{"Arguments",E_INVALIDARG};
        std::string mode=argv[1];
#endif
        if(mode=="--selftest"){pilotSelfTest();std::cout<<"OPA-FAST2C/1 SelfTest 6\n";return 0;}
#ifdef OPA_FAST3A_OBSERVER
        if(mode!="--observe"&&mode!="--validate-move")throw Failure{"Arguments",E_ACCESSDENIED};
#else
        if(mode!="--plan"&&mode!="--move"&&mode!="--observe"&&mode!="--validate-plan"&&mode!="--validate-move")throw Failure{"Arguments",E_INVALIDARG};
#endif
        if(_setmode(_fileno(stdin),_O_BINARY)==-1)throw Failure{"InputMode",E_FAIL};
        auto p=parsePilot(std::cin,mode=="--move"||mode=="--observe"||mode=="--validate-move");nonce=p.pair.nonce;
        if(mode=="--validate-plan"||mode=="--validate-move"){std::cout<<"OPA-FAST2C/1 "<<nonce<<" Valid "<<p.items.size()<<"\n";return 0;}
#ifdef OPA_FAST3B_WRITER
        if(mode=="--move"){
            Handle guard{claimFast3b(argv[2])};
            auto result=runPilot(p,mode);std::cout<<"OPA-FAST2C/1 "<<nonce<<" "<<result;return 0;
        }
#endif
        auto result=runPilot(p,mode);std::cout<<"OPA-FAST2C/1 "<<nonce<<" "<<result;return 0;
    }catch(const Failure& e){std::cout<<"OPA-FAST2C/1 "<<nonce<<" Blocked "<<e.stage<<" "<<static_cast<uint32_t>(e.hr)<<"\n";return 2;}
    catch(...){std::cout<<"OPA-FAST2C/1 "<<nonce<<" Blocked Unexpected 0\n";return 3;}
}
