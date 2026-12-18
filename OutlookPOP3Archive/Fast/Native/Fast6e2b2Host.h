#pragma once
// FAST6e2b2. One serial, read-only pipe. A new MAPILogonEx for every frame.
// Only the system stub and initialization survive between requests.
namespace fast6e2b2 {
constexpr const char* version="OPA-FAST6E2B2/1";
bool validToken(const std::string& value){
    return value.size()==32&&value.find_first_not_of("0123456789abcdef")==std::string::npos;
}
void fixtureRows(const Request& request,std::ostringstream& rows,ScanTimes& times){
    // No provider calls. Large enough to exercise a multi-buffer transfer.
    for(size_t i=0;i<request.folders.size();++i){
        const unsigned count=i==0?300:i==1?299:0;
        rows<<"F "<<i<<" "<<(count+(i==0?1:0))<<"\n";
        for(unsigned j=0;j<count;++j){
            auto id=std::to_string(10000000+times.rows);
            rows<<"R "<<std::string(64,'A')<<id<<" "<<(i?133995600000000000ULL:133850000000000000ULL)
                <<" "<<std::string(64,'B')<<id<<" 100\n";
            ++times.rows;
        }
        if(!i){rows<<"E FA - 0\n";++times.rows;}
    }
    rows<<"Z "<<times.rows<<"\n";
}
unsigned serve(SystemMapi* api,const std::string& token,uint64_t initUs){
    std::cout<<version<<" "<<token<<" Ready "<<(api?1:0)<<" "<<sizeof(void*)*8<<" "<<initUs<<"\n"<<std::flush;
    std::set<std::string> used{token};
    std::string scope;
    unsigned count=0;
    // Windows PowerShell's redirected StreamWriter may already have put
    // one UTF-8 preamble on stdin. Only recognize it at stream offset zero.
    if(std::cin.peek()==0xef){
        if(std::cin.get()!=0xef||std::cin.get()!=0xbb||std::cin.get()!=0xbf)
            throw Failure{"HostBOM",E_INVALIDARG};
    }
    for(;;){
        auto header=line(std::cin,128);
        if(header==std::string(version)+" "+token+" Stop 0"){
            if(std::cin.peek()!=std::char_traits<char>::eof())throw Failure{"HostStopTrailing",E_INVALIDARG};
            return count;
        }
        if(count>=5)throw Failure{"HostLimit",E_INVALIDARG};
        std::istringstream fields(header);
        std::string tag,nonce,mode,size;
        if(!(fields>>tag>>nonce>>mode>>size)||tag!=version||mode!="Scan"||
           !validToken(nonce)||!used.insert(nonce).second||header!=tag+" "+nonce+" Scan "+size)
            throw Failure{"HostFrame",E_INVALIDARG};
        auto length=number(size);
        if(!length||length>34ULL*1024*1024||size!=std::to_string(length))throw Failure{"HostSize",E_INVALIDARG};
        std::string body(static_cast<size_t>(length),'\0');
        if(!std::cin.read(body.data(),static_cast<std::streamsize>(length)))throw Failure{"HostShortRead",E_FAIL};
        const auto prefix="OPA-FAST1/3\n"+nonce+"\n";
        if(body.compare(0,prefix.size(),prefix)!=0)throw Failure{"HostCorrelation",E_INVALIDARG};
        std::istringstream in(body);
        auto r=parse(in,true,false);
        if(r.nonce!=nonce||r.folders.empty()||r.folders.front().id!=r.root)throw Failure{"HostRoot",E_INVALIDARG};
        // Pin Outlook process/start, profile, store, root and ordered folder/date modes.
        if(!count)scope=body.substr(prefix.size());
        else if(body.compare(prefix.size(),std::string::npos,scope)!=0)throw Failure{"HostScopeChanged",E_ACCESSDENIED};
        std::ostringstream rows;
        ScanTimes times;
        ULONG hierarchy=0;
        auto before=ScanClock::now();
        if(api){
            Handle outlook{OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION|SYNCHRONIZE,FALSE,r.pid)};
            verifyProcess(outlook.h,r);
            hierarchy=discoverSession(*api,outlook,r,&rows,nullptr,&times);
        }else{
            hierarchy=static_cast<ULONG>(r.folders.size());
            fixtureRows(r,rows,times);
        }
        auto completed=ScanClock::now();
        const auto content=rows.str();
        auto digest=fast6e2b1::fingerprint(content,r.folders.size(),times.rows);
        auto digestUs=scanUs(completed,ScanClock::now());
        const auto inner="OPA-FAST6D1/1 "+nonce+" ParityRows "+std::to_string(sizeof(void*)*8)+" "+std::to_string(hierarchy)+"\n";
        auto bytes=inner.size()+content.size();
        if(bytes>33555000)throw Failure{"HostResultLimit",E_FAIL};
        ++count;
        std::cout<<version<<" "<<nonce<<" Rows "<<count<<" "<<bytes<<" "<<times.scan<<" "
                 <<scanUs(before,completed)<<" "<<digestUs<<" "<<digest<<"\n"
                 <<inner<<content<<std::flush;
        if(!std::cout)throw Failure{"HostPipe",E_FAIL};
    }
}
void run(const std::string& token,bool fixture){
    if(!validToken(token)||_setmode(_fileno(stdin),_O_BINARY)==-1||_setmode(_fileno(stdout),_O_BINARY)==-1)
        throw Failure{"HostStartup",E_INVALIDARG};
    unsigned count=0;
    uint64_t uninitUs=0,unloadUs=0;
    if(fixture){count=serve(nullptr,token,0);}
    else{
        ScanPoint shutdown,unload;
        {
            SystemMapi api;
            auto before=ScanClock::now();
            {
                Init init(api);
                count=serve(&api,token,scanUs(before,ScanClock::now()));
                shutdown=ScanClock::now();
            }
            uninitUs=scanUs(shutdown,ScanClock::now());
            unload=ScanClock::now();
        }
        unloadUs=scanUs(unload,ScanClock::now());
    }
    std::cout<<version<<" "<<token<<" Shutdown "<<count<<" "<<(fixture?0:count)<<" "
             <<(fixture?0:1)<<" "<<(fixture?0:1)<<" "<<uninitUs<<" "<<unloadUs<<"\n"<<std::flush;
}
}
