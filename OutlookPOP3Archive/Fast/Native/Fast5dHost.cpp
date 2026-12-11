// FAST5d bounded serial host: no write-capable MAPI code compiled in.
#include "Fast2cPilot.cpp"
constexpr size_t HostLimit=16*1024*1024;
constexpr unsigned HostMaxRequests=15;
struct HostFrame {std::string nonce,mode,payload;};
bool validHostNonce(const std::string& n){
    return n.size()==32&&std::all_of(n.begin(),n.end(),[](char c){return (c>='0'&&c<='9')||(c>='a'&&c<='f');});
}
HostFrame readHostFrame(std::istream& in){
    auto header=line(in,128);std::istringstream hs(header);
    std::string version,nonce,mode,length,extra;
    if(!(hs>>version>>nonce>>mode>>length)||(hs>>extra)||version!="OPA-FAST5D/1"||!validHostNonce(nonce)||
       header!=version+" "+nonce+" "+mode+" "+length)throw Failure{"HostHeader",E_INVALIDARG};
    auto n=number(length);
    if(mode=="Stop"){
        if(n)throw Failure{"HostStopLength",E_INVALIDARG};
    }else if((mode!="Combined"&&mode!="PlanOnly"&&mode!="ObserveOnly")||!n||n>HostLimit){
        throw Failure{"HostModeOrLength",E_INVALIDARG};
    }
    std::string payload(static_cast<size_t>(n),'\0');
    if(n&&!in.read(payload.data(),static_cast<std::streamsize>(n)))throw Failure{"HostTruncated",E_INVALIDARG};
    return {nonce,mode,std::move(payload)};
}
struct HostScope {
    Request request;uint64_t lower,upper;
    explicit HostScope(const PilotRequest& p):request(p.pair),lower(p.lower),upper(p.upper){}
    bool matches(const PilotRequest& p)const{
        const auto& a=request;const auto& b=p.pair;
        return lower==p.lower&&upper==p.upper&&a.pid==b.pid&&a.start==b.start&&a.profile==b.profile&&a.store==b.store&&a.root==b.root&&
            a.pairSourceFolder==b.pairSourceFolder&&a.pairDestinationStore==b.pairDestinationStore&&a.pairDestinationRoot==b.pairDestinationRoot&&a.pairDestinationFolder==b.pairDestinationFolder;
    }
};
std::string runHostRead(SystemMapi& api,const PilotRequest& p,const std::string& mode,uint64_t parseUs,unsigned& sessions){
    auto start=Fast5Clock::now(),bodyEnd=start,previous=start;
    bool cleanupActive=false;Fast5cCleanup cleanup;
    std::string body;uint64_t contextUs=0,tablesUs=0,actionUs=0;
    {
        const auto& r=p.pair;
        Handle outlook{OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION|SYNCHRONIZE,FALSE,r.pid)};verifyProcess(outlook.h,r);
        Fast5cMark sessionMark{cleanup.session,previous,cleanupActive};
        LPMAPISESSION raw=nullptr;auto profile=r.profile;
        auto hr=api.logon(0,profile.data(),nullptr,MAPI_EXTENDED|MAPI_NO_MAIL|MAPI_UNICODE|MAPI_NEW_SESSION,&raw);
        Ptr<IMAPISession> session(raw);check(hr,"IndependentLogon");if(!session)throw Failure{"Session",E_FAIL};
        ++sessions;
        verifyProfile(api,session.get(),r.profile);
        ULONG same=0;check(session->CompareEntryIDs(static_cast<ULONG>(r.store.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(r.store.data())),static_cast<ULONG>(r.pairDestinationStore.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(r.pairDestinationStore.data())),0,&same),"PairStoreIdentity");
        if(same)throw Failure{"PairStoreIdentity",E_ACCESSDENIED};
        Fast5cMark storeMark{cleanup.stores,previous,cleanupActive};
        auto source=openPairStore(api,session.get(),r.store),dest=openPairStore(api,session.get(),r.pairDestinationStore);
        Fast5cMark folderMark{cleanup.folders,previous,cleanupActive};
        auto sf=openPairFolder(api,session.get(),source.get(),r.store,r.root,r.pairSourceFolder);
        auto df=openPairFolder(api,session.get(),dest.get(),r.pairDestinationStore,r.pairDestinationRoot,r.pairDestinationFolder);
        contextUs=fast5Us(start);
        auto phase=Fast5Clock::now();
        Fast5cMark inventoryMark{cleanup.inventory,previous,cleanupActive};
        auto s=scanPilot(api,static_cast<IMAPIFolder*>(sf.get()),p.lower,p.upper,true);
        auto d=scanPilot(api,static_cast<IMAPIFolder*>(df.get()),p.lower,p.upper);
        tablesUs=fast5Us(phase);phase=Fast5Clock::now();
        verifyProcess(outlook.h,r);
        if(mode=="ObserveOnly"){
            std::ostringstream rows,out;auto observation=observePilot(s,d,p.items,rows);
            out<<"Observed "<<observation.moved<<" "<<observation.notMoved<<" "<<observation.unknown<<" "<<s.rows<<" "<<d.rows<<"\n"<<rows.str();
            body=out.str();
        }else{
            body=fast5bPlanBody(s,d,p,mode=="Combined");
        }
        actionUs=fast5Us(phase);bodyEnd=Fast5Clock::now();previous=bodyEnd;cleanupActive=true;
    }
    auto cleanupUs=fast5Us(bodyEnd),runUs=fast5Us(start);
    std::ostringstream out;
    out<<"OPA-FAST2C/1 "<<p.pair.nonce<<" "<<body;
    out<<"Timing "<<contextUs<<" "<<tablesUs<<" 0 "<<actionUs<<" 2\n";
    // Response flush cannot be known before framing; zero here is a
    // placeholder. Controller measures actual request/response wall time.
    out<<"Lifecycle "<<parseUs<<" 0 "<<runUs<<" 0 "<<cleanupUs<<" 0\n";
    out<<"Cleanup "<<cleanup.inventory<<" "<<cleanup.folders<<" "<<cleanup.stores<<" "<<cleanup.session<<" 0 0\n";
    return out.str();
}
struct HostCounts {unsigned requests=0,sessions=0;};
HostCounts runHostLoop(SystemMapi* api,const std::string& token){
    HostCounts counts;std::set<std::string> nonces;std::unique_ptr<HostScope> scope;
    if(std::cin.peek()==0xef){if(std::cin.get()!=0xef||std::cin.get()!=0xbb||std::cin.get()!=0xbf)throw Failure{"HostBOM",E_INVALIDARG};}
    for(;;){
        auto frame=readHostFrame(std::cin);
        if(frame.mode=="Stop"){
            if(frame.nonce!=token)throw Failure{"HostStopNonce",E_INVALIDARG};
            // Require closed input after Stop, preventing queued trailing work.
            if(std::cin.peek()!=std::char_traits<char>::eof())throw Failure{"HostTrailingInput",E_INVALIDARG};
            return counts;
        }
        if(counts.requests>=HostMaxRequests||frame.nonce==token||!nonces.insert(frame.nonce).second)throw Failure{"HostRequestLimitOrNonce",E_INVALIDARG};
        auto parseStart=Fast5Clock::now();
        std::istringstream input(frame.payload);
        auto p=parsePilot(input,frame.mode=="ObserveOnly",frame.mode!="ObserveOnly",frame.mode=="Combined");
        auto parseUs=fast5Us(parseStart);
        if(p.pair.nonce!=frame.nonce)throw Failure{"HostRequestNonce",E_INVALIDARG};
        if(!scope)scope=std::make_unique<HostScope>(p);
        else if(!scope->matches(p))throw Failure{"HostScopeChanged",E_ACCESSDENIED};
        std::string response;
        if(api)response=runHostRead(*api,p,frame.mode,parseUs,counts.sessions);
        else response="Fixture "+std::to_string(p.items.size())+" "+std::to_string(p.prior.size())+"\n";
        if(response.empty()||response.size()>HostLimit)throw Failure{"HostResponseLimit",E_FAIL};
        ++counts.requests;
        std::cout<<"OPA-FAST5D/1 "<<frame.nonce<<" Result "<<response.size()<<"\n"<<response<<std::flush;
        if(!std::cout)throw Failure{"HostOutput",E_FAIL};
    }
}
int main(int argc,char** argv){
    std::string token="-";
    try{
        if(argc!=3||!validHostNonce(argv[2]))throw Failure{"HostArguments",E_INVALIDARG};
        token=argv[2];std::string mode=argv[1];
        if(mode!="--host"&&mode!="--fixture")throw Failure{"HostArguments",E_ACCESSDENIED};
        if(_setmode(_fileno(stdin),_O_BINARY)==-1||_setmode(_fileno(stdout),_O_BINARY)==-1)throw Failure{"HostBinaryMode",E_FAIL};
        HostCounts counts;unsigned initialized=0;uint64_t initUs=0,uninitUs=0,unloadUs=0;
        if(mode=="--fixture"){
            std::cout<<"OPA-FAST5D/1 "<<token<<" Ready 0 0\n"<<std::flush;
            counts=runHostLoop(nullptr,token);
        }else{
            auto phase=Fast5Clock::now();
            {
                SystemMapi api;
                {
                    Init init(api);initialized=1;initUs=fast5Us(phase);
                    std::cout<<"OPA-FAST5D/1 "<<token<<" Ready 1 "<<initUs<<"\n"<<std::flush;
                    counts=runHostLoop(&api,token);phase=Fast5Clock::now();
                }
                uninitUs=fast5Us(phase);phase=Fast5Clock::now();
            }
            unloadUs=fast5Us(phase);
        }
        std::cout<<"OPA-FAST5D/1 "<<token<<" Shutdown "<<counts.requests<<" "<<counts.sessions<<" "<<initialized<<" "<<initialized<<" "<<uninitUs<<" "<<unloadUs<<"\n"<<std::flush;
        return std::cout?0:3;
    }catch(const Failure& e){std::cout<<"OPA-FAST5D/1 "<<token<<" Blocked "<<e.stage<<" "<<static_cast<uint32_t>(e.hr)<<"\n"<<std::flush;return 2;}
    catch(...){std::cout<<"OPA-FAST5D/1 "<<token<<" Blocked Unexpected 0\n"<<std::flush;return 3;}
}
