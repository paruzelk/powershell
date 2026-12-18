#pragma once
// Included only by the metadata reader. A process accepts one pinned request.
// In the three-scan run no MAPI object survives between sessions.
namespace fast6e2b1 {
struct Provider {
    HCRYPTPROV handle=0;
    ~Provider(){if(handle)CryptReleaseContext(handle,0);}
};
struct Digest {
    HCRYPTHASH handle=0;
    ~Digest(){if(handle)CryptDestroyHash(handle);}
};
std::string fingerprint(const std::string& wire,size_t folders,ULONG total){
    // Provider ordering may change. Preserve folder boundaries, all R/E
    // metadata, and row multiplicity, but sort within each folder.
    std::istringstream in(wire);
    std::string row,canonical;
    canonical.reserve(wire.size());
    std::vector<std::string> group;
    size_t seen=0,rows=0,expected=0;
    while(std::getline(in,row)){
        if(row.compare(0,2,"F ")==0||row.compare(0,2,"Z ")==0){
            if(group.size()!=expected)throw Failure{"DigestCount",E_FAIL};
            std::sort(group.begin(),group.end());
            for(const auto& entry:group){canonical+=entry;canonical+='\n';}
            group.clear();
            canonical+=row;canonical+='\n';
            if(row[0]=='Z'){
                if(row!="Z "+std::to_string(total)||seen!=folders||rows!=total||
                   in.peek()!=std::char_traits<char>::eof())throw Failure{"DigestEnd",E_FAIL};
                break;
            }
            auto prefix="F "+std::to_string(seen++)+" ";
            if(row.compare(0,prefix.size(),prefix)!=0)throw Failure{"DigestFolder",E_FAIL};
            expected=static_cast<size_t>(number(row.substr(prefix.size())));
        }else{
            if(!seen||(row.compare(0,2,"R ")!=0&&row.compare(0,2,"E ")!=0))throw Failure{"DigestRow",E_FAIL};
            group.push_back(row);++rows;
        }
    }
    auto end="Z "+std::to_string(total)+"\n";
    if(canonical.size()<end.size()||canonical.compare(canonical.size()-end.size(),end.size(),end)!=0)
        throw Failure{"DigestMissing",E_FAIL};
    Provider provider;Digest hash;
    BYTE bytes[32]{};DWORD length=sizeof(bytes);
    if(!CryptAcquireContextW(&provider.handle,nullptr,nullptr,PROV_RSA_AES,CRYPT_VERIFYCONTEXT|CRYPT_SILENT)||
       !CryptCreateHash(provider.handle,CALG_SHA_256,0,0,&hash.handle)||
       !CryptHashData(hash.handle,reinterpret_cast<const BYTE*>(canonical.data()),static_cast<DWORD>(canonical.size()),0)||
       !CryptGetHashParam(hash.handle,HP_HASHVAL,bytes,&length,0)||length!=sizeof(bytes))
        throw Failure{"DigestUnavailable",E_FAIL};
    SBinary value{length,bytes};
    return hexId(value);
}
struct Sample {
    ULONG hierarchy=0;
    ScanTimes time;
    std::string digest;
    uint64_t digestUs=0,elapsed=0;
};
struct Run {
    uint64_t load=0,initialize=0,uninitialize=0,unload=0,elapsed=0;
    std::vector<Sample> samples;
    void write(std::ostream& out,const std::string& nonce,size_t folders)const{
        out<<"OPA-FAST6E2B1/1 "<<nonce<<" "<<sizeof(void*)*8<<" "<<samples.size()<<" "<<folders<<"\n";
        size_t index=0;
        for(const auto& s:samples){
            const auto& t=s.time;
            out<<"S "<<++index<<" "<<s.hierarchy<<" "<<t.rows<<" "<<s.digest
               <<" "<<t.logon<<" "<<t.identity<<" "<<t.openStore<<" "<<t.hierarchy
               <<" "<<t.folderOpen<<" "<<t.scan<<" "<<t.folderRelease<<" "<<t.storeRelease
               <<" "<<t.sessionRelease<<" "<<s.digestUs<<" "<<s.elapsed<<"\n";
        }
        out<<"P "<<load<<" "<<initialize<<" "<<uninitialize<<" "<<unload<<" "<<elapsed<<"\n";
    }
};
} // namespace fast6e2b1
static void runLifecycle(const Request& r,unsigned count){
    if((count!=1&&count!=3)||r.folders.empty()||r.folders.front().id!=r.root)
        throw Failure{"LifecycleScope",E_INVALIDARG};
    Handle outlook{OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION|SYNCHRONIZE,FALSE,r.pid)};
    verifyProcess(outlook.h,r);
    fast6e2b1::Run result;
    result.samples.reserve(count);
    ScanPoint uninitStart,unloadStart;
    auto start=ScanClock::now();
    {
        SystemMapi api;
        auto loaded=ScanClock::now();
        result.load=scanUs(start,loaded);
        {
            Init init(api);
            result.initialize=scanUs(loaded,ScanClock::now());
            for(unsigned i=0;i<count;++i){
                auto before=ScanClock::now();
                verifyProcess(outlook.h,r);
                fast6e2b1::Sample s;
                std::ostringstream rows;
                s.hierarchy=discoverSession(api,outlook,r,&rows,nullptr,&s.time);
                auto digestStart=ScanClock::now();
                s.digest=fast6e2b1::fingerprint(rows.str(),r.folders.size(),s.time.rows);
                auto complete=ScanClock::now();
                s.digestUs=scanUs(digestStart,complete);
                s.elapsed=scanUs(before,complete);
                result.samples.push_back(std::move(s));
            }
            uninitStart=ScanClock::now();
        } // Init::~Init calls MAPIUninitialize normally.
        auto released=ScanClock::now();
        result.uninitialize=scanUs(uninitStart,released);
        unloadStart=ScanClock::now();
    } // SystemMapi drops the module here.
    auto end=ScanClock::now();
    result.unload=scanUs(unloadStart,end);result.elapsed=scanUs(start,end);
    verifyProcess(outlook.h,r);
    result.write(std::cout,r.nonce,r.folders.size());
}
static void testLifecycle(){
    using namespace fast6e2b1;
    const auto first=fingerprint("F 0 2\nR 01 1 FF 4\nE 02 AA 2\nF 1 0\nZ 2\n",2,2);
    const auto reordered=fingerprint("F 0 2\nE 02 AA 2\nR 01 1 FF 4\nF 1 0\nZ 2\n",2,2);
    const auto moved=fingerprint("F 0 1\nR 01 1 FF 4\nF 1 1\nE 02 AA 2\nZ 2\n",2,2);
    const auto changed=fingerprint("F 0 2\nR 01 1 FF 5\nE 02 AA 2\nF 1 0\nZ 2\n",2,2);
    if(first.size()!=64||first!=reordered||first==moved||first==changed)throw Failure{"LifecycleDigestTest",E_FAIL};
    bool rejected=false;
    try{(void)fingerprint("F 0 1\nZ 0\n",1,0);}catch(const Failure&){rejected=true;}
    if(!rejected)throw Failure{"LifecycleCountTest",E_FAIL};
    // Exercise exactly the production serializer with a visibly synthetic nonce.
    for(unsigned n:{1u,3u}){
        Run run;run.samples.resize(n);
        for(auto& s:run.samples){s.digest=first;s.time.rows=2;s.hierarchy=3;s.time.scan=100;s.elapsed=200;}
        run.initialize=100;run.uninitialize=60000000;run.elapsed=60000100+200*n;
        run.write(std::cout,std::string(32,'0'),2);
    }
}
