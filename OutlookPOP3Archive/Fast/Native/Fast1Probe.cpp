// FAST1: bounded read-only probe. No message content or writer API.
#define NOMINMAX
#include <windows.h>
#include <MAPIX.h>
#include <MAPITags.h>
#include <MAPIDefS.h>
#include <iostream>
#include <string>
#include <vector>
#include <memory>
#include <stdexcept>
#include <cstdint>
#include <algorithm>
#include <io.h>
#include <fcntl.h>
#include <cstdio>
#include <sstream>
#include <set>
#include <chrono>
#ifdef OPA_FAST6D1
#include <wincrypt.h>
#endif
struct Failure { const char* stage; HRESULT hr; };
void check(HRESULT hr,const char* stage) { if(hr!=S_OK) throw Failure{stage,hr}; }
template<class T> struct Release { void operator()(T* p) const {if(p)p->Release();} };
template<class T> using Ptr=std::unique_ptr<T,Release<T>>;
struct Handle { HANDLE h; ~Handle(){if(h)CloseHandle(h);} };
// Resolve only the public system stub. Do not load Outlook's private DLL by
// discovery and do not fall back to another module if a public export is absent.
struct Module {
    HMODULE h=nullptr;
    ~Module(){if(h)FreeLibrary(h);}
    Module()=default;Module(const Module&)=delete;Module& operator=(const Module&)=delete;
};
struct SystemMapi {
    Module module;
    decltype(&::MAPIInitialize) initialize=nullptr;
    decltype(&::MAPIUninitialize) uninitialize=nullptr;
    decltype(&::MAPILogonEx) logon=nullptr;
    decltype(&::MAPIFreeBuffer) freeBuffer=nullptr;
    template<class T> T resolve(const char* name,const char* decorated,const char* stage){
        auto p=GetProcAddress(module.h,name);
#if defined(_M_IX86)
        if(!p)p=GetProcAddress(module.h,decorated);
#else
        (void)decorated;
#endif
        if(!p)throw Failure{stage,HRESULT_FROM_WIN32(ERROR_PROC_NOT_FOUND)};
        return reinterpret_cast<T>(p);
    }
    SystemMapi(){
        wchar_t system[MAX_PATH]{},loaded[32768]{};
        auto n=GetSystemDirectoryW(system,MAX_PATH);
        if(!n||n>=MAX_PATH)throw Failure{"SystemMapiPath",E_FAIL};
        std::wstring expected=std::wstring(system,n)+L"\\mapi32.dll";
        // Search only the appropriate Windows system directory (WOW64 for x86).
        module.h=LoadLibraryExW(expected.c_str(),nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32);
        if(!module.h)throw Failure{"SystemMapiLoad",HRESULT_FROM_WIN32(GetLastError())};
        auto len=GetModuleFileNameW(module.h,loaded,32768);
        if(!len||len>=32768)throw Failure{"SystemMapiPath",E_FAIL};
        bool same=_wcsicmp(loaded,expected.c_str())==0;
#if defined(_M_IX86)
        if(!same){
            wchar_t wow[MAX_PATH]{};
            auto m=GetSystemWow64DirectoryW(wow,MAX_PATH);
            if(m&&m<MAX_PATH){
                auto alternate=std::wstring(wow,m)+L"\\mapi32.dll";
                same=_wcsicmp(loaded,alternate.c_str())==0;
            }
        }
#endif
        if(!same)throw Failure{"SystemMapiPath",E_ACCESSDENIED};
        initialize=resolve<decltype(initialize)>("MAPIInitialize","MAPIInitialize@4","SystemMapiExport");
        uninitialize=resolve<decltype(uninitialize)>("MAPIUninitialize","MAPIUninitialize@0","SystemMapiExport");
        freeBuffer=resolve<decltype(freeBuffer)>("MAPIFreeBuffer","MAPIFreeBuffer@4","SystemMapiExport");
        logon=resolve<decltype(logon)>("MAPILogonEx","MAPILogonEx@20","LogonExport");
    }
};
struct Init { SystemMapi& api; explicit Init(SystemMapi& a):api(a){check(api.initialize(nullptr),"Initialize");} ~Init(){api.uninitialize();} };
struct Rows { SystemMapi& api; LPSRowSet p=nullptr; explicit Rows(SystemMapi& a):api(a){} ~Rows(){if(p){for(ULONG i=0;i<p->cRows;++i)api.freeBuffer(p->aRow[i].lpProps);api.freeBuffer(p);}} };
struct Props { SystemMapi& api; LPSPropValue p=nullptr; explicit Props(SystemMapi& a):api(a){} ~Props(){if(p)api.freeBuffer(p);} };
std::string line(std::istream& in,size_t max) {
    std::string s; char c;
    while(in.get(c)){if(c=='\n')return s;if(c=='\r'||s.size()==max||c<32||c>126)throw Failure{"Protocol",E_INVALIDARG};s+=c;}
    throw Failure{"Protocol",E_INVALIDARG};
}
unsigned nibble(char c){if(c>='0'&&c<='9')return c-'0';if(c>='a'&&c<='f')return c-'a'+10;if(c>='A'&&c<='F')return c-'A'+10;throw Failure{"Hex",E_INVALIDARG};}
std::vector<BYTE> hex(const std::string& s){
    if(s.empty()||s.size()%2||s.size()>8192)throw Failure{"Hex",E_INVALIDARG};
    std::vector<BYTE> b;for(size_t i=0;i<s.size();i+=2)b.push_back(static_cast<BYTE>((nibble(s[i])<<4)|nibble(s[i+1])));return b;
}
uint64_t number(const std::string& s){
    if(s.empty()||s.size()>20||!std::all_of(s.begin(),s.end(),[](char c){return c>='0'&&c<='9';}))throw Failure{"Number",E_INVALIDARG};
    try{return std::stoull(s);}catch(...){throw Failure{"Number",E_INVALIDARG};}
}
// ASCII wire field contains exact UTF-16LE code units as hex; no lossy ANSI conversion.
std::wstring decodeProfile(const std::string& text){
    auto b=hex(text);
    if(b.size()%2||b.size()>128)throw Failure{"ProfileEncoding",E_INVALIDARG};
    std::wstring name;name.reserve(b.size()/2);
    for(size_t i=0;i<b.size();i+=2){
        auto u=static_cast<unsigned>(b[i])|(static_cast<unsigned>(b[i+1])<<8);
        if(u<32||u==127)throw Failure{"ProfileEncoding",E_INVALIDARG};
        name.push_back(static_cast<wchar_t>(u));
    }
    for(size_t i=0;i<name.size();++i){
        auto u=static_cast<unsigned>(name[i]);
        if(u>=0xd800&&u<=0xdbff){
            if(++i>=name.size()||name[i]<0xdc00||name[i]>0xdfff)throw Failure{"ProfileEncoding",E_INVALIDARG};
        }else if(u>=0xdc00&&u<=0xdfff)throw Failure{"ProfileEncoding",E_INVALIDARG};
    }
    return name;
}
struct FolderRequest {std::vector<BYTE> id; bool sent;};
struct Request {std::string nonce; DWORD pid; uint64_t start; std::vector<BYTE> store,root; std::wstring profile; std::vector<FolderRequest> folders; std::vector<BYTE> pairSourceFolder,pairDestinationStore,pairDestinationRoot,pairDestinationFolder;};
Request parse(std::istream& in,bool parity=false,bool pair=false) {
    // Windows PowerShell's redirected stdin StreamWriter may emit a UTF-8 BOM.
    // Accept one exact preamble only before the protocol header; payload stays ASCII.
    if(in.peek()==0xef){
        if(in.get()!=0xef||in.get()!=0xbb||in.get()!=0xbf)throw Failure{"Protocol",E_INVALIDARG};
    }
    if(line(in,32)!="OPA-FAST1/3")throw Failure{"Version",E_INVALIDARG};
    auto nonce=line(in,32); if(nonce.size()!=32||hex(nonce).size()!=16)throw Failure{"Nonce",E_INVALIDARG};
    auto pid=number(line(in,10));auto start=number(line(in,20));if(!pid||pid>MAXDWORD||!start)throw Failure{"Process",E_INVALIDARG};
    auto store=hex(line(in,8192));auto root=hex(line(in,8192));
    auto profile=decodeProfile(line(in,256));
    std::vector<FolderRequest> folders;std::set<std::vector<BYTE>> seen;
    if(parity){
        auto count=number(line(in,5));if(count>4096)throw Failure{"FolderRequest",E_INVALIDARG};
        for(uint64_t i=0;i<count;++i){
            auto id=hex(line(in,8192));auto mode=line(in,1);
            if((mode!="R"&&mode!="S")||!seen.insert(id).second)throw Failure{"FolderRequest",E_INVALIDARG};
            folders.push_back({std::move(id),mode=="S"});
        }
    }
    std::vector<BYTE> sf,ds,dr,df;
    if(pair){
        sf=hex(line(in,8192));ds=hex(line(in,8192));dr=hex(line(in,8192));df=hex(line(in,8192));
        if(ds==store)throw Failure{"PairRequest",E_INVALIDARG};
    }
    if(in.peek()!=std::char_traits<char>::eof())throw Failure{"TrailingInput",E_INVALIDARG};
    return {nonce,static_cast<DWORD>(pid),start,std::move(store),std::move(root),std::move(profile),std::move(folders),std::move(sf),std::move(ds),std::move(dr),std::move(df)};
}
std::vector<BYTE> tokenUser(HANDLE process) {
    HANDLE raw=nullptr;if(!OpenProcessToken(process,TOKEN_QUERY,&raw))throw Failure{"Token",E_ACCESSDENIED};
    Handle token{raw};DWORD n=0;GetTokenInformation(token.h,TokenUser,nullptr,0,&n);
    if(!n||n>65536)throw Failure{"Token",E_ACCESSDENIED};
    std::vector<BYTE> b(n);if(!GetTokenInformation(token.h,TokenUser,b.data(),n,&n))throw Failure{"Token",E_ACCESSDENIED};return b;
}
void verifyProcess(HANDLE h,const Request& r) {
    DWORD a=0,b=0;FILETIME ct{},et{},kt{},ut{};BOOL w1=FALSE,w2=FALSE;
    wchar_t path[32768]{};DWORD n=32768;
    if(!h||WaitForSingleObject(h,0)!=WAIT_TIMEOUT||!ProcessIdToSessionId(r.pid,&a)||!ProcessIdToSessionId(GetCurrentProcessId(),&b)||!a||a!=b||
       !GetProcessTimes(h,&ct,&et,&kt,&ut)||((uint64_t(ct.dwHighDateTime)<<32)|ct.dwLowDateTime)!=r.start||
       !QueryFullProcessImageNameW(h,0,path,&n)||!IsWow64Process(h,&w1)||!IsWow64Process(GetCurrentProcess(),&w2)||w1!=w2)
        throw Failure{"ProcessIdentity",E_ACCESSDENIED};
    std::wstring image(path,n);auto slash=image.find_last_of(L"\\/");
    if(slash==std::wstring::npos||_wcsicmp(image.substr(slash+1).c_str(),L"OUTLOOK.EXE")!=0)throw Failure{"ProcessImage",E_ACCESSDENIED};
    auto x=tokenUser(h);auto y=tokenUser(GetCurrentProcess());
    if(!EqualSid(reinterpret_cast<TOKEN_USER*>(x.data())->User.Sid,reinterpret_cast<TOKEN_USER*>(y.data())->User.Sid))throw Failure{"ProcessOwner",E_ACCESSDENIED};
}
bool equal(IMAPISession* s,const std::vector<BYTE>& a,const SBinary& b){
    if(!b.cb||!b.lpb||b.cb>4096)throw Failure{"EntryId",E_FAIL};
    ULONG result=0;check(s->CompareEntryIDs(static_cast<ULONG>(a.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(a.data())),b.cb,reinterpret_cast<LPENTRYID>(b.lpb),0,&result),"CompareStore");return result!=0;
}
// The Outlook status table is ANSI-only. Decode with the process ANSI
// code page and compare with the original UTF-16 profile, never a lossy
// ANSI conversion of the expected name. No fallback on invalid bytes.
bool statusProfileMatches(const char* name,const std::wstring& expected,UINT codePage=CP_ACP){
    if(!name)throw Failure{"ProfileNameEncoding",E_INVALIDARG};
    size_t len=0;while(len<=256&&name[len])++len;
    if(!len||len>256)throw Failure{"ProfileNameEncoding",E_INVALIDARG};
    int count=MultiByteToWideChar(codePage,MB_ERR_INVALID_CHARS,name,static_cast<int>(len),nullptr,0);
    if(count<=0||count>64)throw Failure{"ProfileNameEncoding",E_INVALIDARG};
    std::wstring decoded(static_cast<size_t>(count),L'\0');
    if(MultiByteToWideChar(codePage,MB_ERR_INVALID_CHARS,name,static_cast<int>(len),decoded.data(),count)!=count)
        throw Failure{"ProfileNameEncoding",E_INVALIDARG};
    for(auto ch:decoded)if(ch<32||ch==127||ch==0xfffd)throw Failure{"ProfileNameEncoding",E_INVALIDARG};
    // Require byte-exact round trip; do not accept best-fit/default characters.
    UINT cp=codePage==CP_ACP?GetACP():codePage;
    BOOL usedDefault=FALSE;
    bool utf=(cp==CP_UTF8||cp==54936);
    DWORD flags=utf?WC_ERR_INVALID_CHARS:WC_NO_BEST_FIT_CHARS;
    char bytes[256]{};
    int written=WideCharToMultiByte(cp,flags,decoded.data(),count,bytes,256,nullptr,utf?nullptr:&usedDefault);
    if(written!=static_cast<int>(len)||usedDefault||!std::equal(bytes,bytes+written,name))
        throw Failure{"ProfileNameEncoding",E_INVALIDARG};
    return CompareStringOrdinal(decoded.data(),count,expected.c_str(),static_cast<int>(expected.size()),TRUE)==CSTR_EQUAL;
}
// Fixed synthetic cases only: no MAPI initialization or Outlook access.
void testStatusProfile(){
    auto require=[](bool ok){if(!ok)throw Failure{"ProfileNameSelfTest",E_FAIL};};
    require(statusProfileMatches("Outlook",L"Outlook"));
    require(statusProfileMatches("OUTLOOK",L"Outlook"));
    require(!statusProfileMatches("Other",L"Outlook"));
    require(statusProfileMatches("\xD2\xE5\xF1\xF2",L"\u0422\u0435\u0441\u0442",1251));
    require(!statusProfileMatches("????",L"\u0422\u0435\u0441\u0442",1251));
    require(statusProfileMatches("\xD0\xA2\xD0\xB5\xD1\x81\xD1\x82",L"\u0422\u0435\u0441\u0442",CP_UTF8));
    auto rejected=[](const char* s,UINT cp){
        try{(void)statusProfileMatches(s,L"Outlook",cp);}
        catch(const Failure& e){return std::string(e.stage)=="ProfileNameEncoding";}
        return false;
    };
    require(rejected("\xC0\xAF",CP_UTF8));
    require(rejected("",1251));
    require(rejected("bad\nname",1251));
    require(rejected(std::string(65,'A').c_str(),1251));
}
// A named logon can still return a shared session for a different profile.
// Use the MAPI subsystem status row (not an Exchange-specific profile section).
// Called after the store-table scan, before any store is opened; parent timeout applies.
void verifyProfile(SystemMapi& api,IMAPISession* session,const std::wstring& expected){
    LPMAPITABLE rt=nullptr;auto hr=session->GetStatusTable(0,&rt);
    Ptr<IMAPITable> table(rt);check(hr,"ProfileTable");if(!table)throw Failure{"ProfileTable",E_FAIL};
    SizedSPropTagArray(2,cols)={2,{PR_RESOURCE_TYPE,PR_DISPLAY_NAME_A}};
    check(table->SetColumns(reinterpret_cast<LPSPropTagArray>(&cols),0),"ProfileColumns");
    ULONG total=0,found=0;
    for(;;){
        Rows rows(api);check(table->QueryRows(64,0,&rows.p),"ProfileRows");if(!rows.p)throw Failure{"ProfileRows",E_FAIL};
        if(!rows.p->cRows)break;
        if(rows.p->cRows>64||total+rows.p->cRows>4096)throw Failure{"ProfileRows",E_FAIL};
        total+=rows.p->cRows;
        for(ULONG i=0;i<rows.p->cRows;++i){
            auto& row=rows.p->aRow[i];
            if(row.cValues!=2||!row.lpProps||row.lpProps[0].ulPropTag!=PR_RESOURCE_TYPE)throw Failure{"ProfileRow",E_FAIL};
            if(row.lpProps[0].Value.l!=MAPI_SUBSYSTEM)continue;
            ++found;
            if(row.lpProps[1].ulPropTag!=PR_DISPLAY_NAME_A||!row.lpProps[1].Value.lpszA)throw Failure{"ProfileRow",E_FAIL};
            if(!statusProfileMatches(row.lpProps[1].Value.lpszA,expected))
                throw Failure{"ProfileMismatch",E_FAIL};
        }
    }
    if(found!=1)throw Failure{"ProfileRow",E_FAIL};
}
std::string hexId(const SBinary& b){
    if(!b.cb||b.cb>4096||!b.lpb)throw Failure{"ParityEntryId",E_FAIL};
    const char* digits="0123456789ABCDEF";std::string s;s.reserve(b.cb*2);
    for(ULONG i=0;i<b.cb;++i){s+=digits[b.lpb[i]>>4];s+=digits[b.lpb[i]&15];}
    return s;
}
// Directly open the requested folder in the already verified message store.
// Establish ancestry from actual opened objects, not a flat hierarchy table.
using FolderId=std::vector<BYTE>;
struct FolderIdentity {FolderId key,parent;};
FolderId binaryId(const SPropValue& p,ULONG tag,const char* stage){
    if(p.ulPropTag!=tag||!p.Value.bin.cb||p.Value.bin.cb>4096||!p.Value.bin.lpb)
        throw Failure{stage,E_FAIL};
    return FolderId(p.Value.bin.lpb,p.Value.bin.lpb+p.Value.bin.cb);
}
bool compareFolderIds(IMsgStore* store,const FolderId& a,const FolderId& b){
    ULONG same=0;
    check(store->CompareEntryIDs(static_cast<ULONG>(a.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(a.data())),
        static_cast<ULONG>(b.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(b.data())),0,&same),"ParityFolderCompare");
    return same!=0;
}
Ptr<IUnknown> openParityFolder(IMsgStore* store,const FolderId& id,const char* stage){
    ULONG type=0;LPUNKNOWN obj=nullptr;
    auto hr=store->OpenEntry(static_cast<ULONG>(id.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(id.data())),nullptr,0,&type,&obj);
    Ptr<IUnknown> owner(obj);check(hr,stage);
    if(!owner||type!=MAPI_FOLDER)throw Failure{"ParityFolderType",E_FAIL};
    return owner;
}
FolderIdentity inspectParityFolder(SystemMapi& api,IMAPISession* session,IMsgStore* store,IMAPIFolder* folder,
    const FolderId& requested,const FolderId& expectedStore,const FolderId& rootKey,bool anchor=false){
    SizedSPropTagArray(4,tags)={4,{PR_ENTRYID,PR_RECORD_KEY,PR_STORE_ENTRYID,PR_FOLDER_TYPE}};
    ULONG count=0;Props props(api);
    check(folder->GetProps(reinterpret_cast<LPSPropTagArray>(&tags),0,&count,&props.p),"ParityFolderProps");
    if(count!=4||!props.p)throw Failure{"ParityFolderProps",E_FAIL};
    const auto canonical=binaryId(props.p[0],PR_ENTRYID,"ParityCanonicalId");
    const auto key=binaryId(props.p[1],PR_RECORD_KEY,"ParityRecordKey");
    const auto storeId=binaryId(props.p[2],PR_STORE_ENTRYID,"ParityFolderStore");
    ULONG same=0;
    check(session->CompareEntryIDs(static_cast<ULONG>(expectedStore.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(expectedStore.data())),
        static_cast<ULONG>(storeId.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(storeId.data())),0,&same),"ParityFolderStore");
    if(!same)throw Failure{"ParityFolderStore",E_ACCESSDENIED};
    if(!compareFolderIds(store,requested,canonical))throw Failure{"ParityCanonicalMismatch",E_FAIL};
    const bool atRoot=anchor||key==rootKey;
    if(props.p[3].ulPropTag!=PR_FOLDER_TYPE||(props.p[3].Value.l!=FOLDER_GENERIC&&
       !(atRoot&&props.p[3].Value.l==FOLDER_ROOT)))throw Failure{"ParityFolderType",E_FAIL};
    if(atRoot)return {key,{}};
    SizedSPropTagArray(1,parentTag)={1,{PR_PARENT_ENTRYID}};
    ULONG n=0;Props parent(api);
    check(folder->GetProps(reinterpret_cast<LPSPropTagArray>(&parentTag),0,&n,&parent.p),"ParityParentId");
    if(n!=1||!parent.p)throw Failure{"ParityParentId",E_FAIL};
    return {key,binaryId(parent.p[0],PR_PARENT_ENTRYID,"ParityParentId")};
}
// Record keys are store-scoped; inspectParityFolder checks the store on
// every node before the key is used. Never follow a search folder.
template<class ReadParent>
void verifyParityAncestry(FolderIdentity current,const FolderId& rootKey,ReadParent readParent){
    std::set<FolderId> seen;
    for(size_t depth=0;depth<=64;++depth){
        if(current.key.empty())throw Failure{"ParityRecordKey",E_FAIL};
        if(current.key==rootKey)return;
        if(!seen.insert(current.key).second)throw Failure{"ParityParentCycle",E_FAIL};
        if(current.parent.empty())throw Failure{"ParityParentId",E_FAIL};
        if(depth==64)throw Failure{"ParityParentLimit",E_FAIL};
        current=readParent(current.parent);
    }
    throw Failure{"ParityParentLimit",E_FAIL};
}
void claimParityFolder(const FolderId& key,std::set<FolderId>& used){
    if(key.empty()||!used.insert(key).second)throw Failure{"ParityFolderReuse",E_FAIL};
}
void testParityFolderResolution(){
    auto require=[](bool ok){if(!ok)throw Failure{"ParityFolderSelfTest",E_FAIL};};
    const FolderId root={1};
    auto parents=[](const FolderId& id)->FolderIdentity{
        if(id==FolderId{1})return {{1},{}};
        if(id==FolderId{2})return {{2},{1}};
        if(id==FolderId{3})return {{3},{3}};
        throw Failure{"ParityParentOpen",E_ACCESSDENIED};
    };
    verifyParityAncestry(FolderIdentity{{1},{}},root,parents);
    verifyParityAncestry(FolderIdentity{{4},{2}},root,parents);
    auto rejects=[&](FolderIdentity node,const char* stage){
        try{verifyParityAncestry(node,root,parents);}
        catch(const Failure& e){return std::string(e.stage)==stage;}
        return false;
    };
    require(rejects({{3},{3}},"ParityParentCycle"));
    require(rejects({{4},{}},"ParityParentId"));
    require(rejects({{4},{9}},"ParityParentOpen"));
    bool depthBlocked=false;
    try{verifyParityAncestry(FolderIdentity{{2},{3}},root,[](const FolderId& id)->FolderIdentity{
        return {id,{static_cast<BYTE>(id[0]+1)}};
    });}catch(const Failure& e){depthBlocked=std::string(e.stage)=="ParityParentLimit";}
    require(depthBlocked);
    std::set<FolderId> used;claimParityFolder({2},used);bool duplicate=false;
    try{claimParityFolder({2},used);}catch(const Failure& e){duplicate=std::string(e.stage)=="ParityFolderReuse";}
    require(duplicate);
}
#ifdef OPA_FAST6D1
// Only metadata, never message bodies or writable MAPI objects.
std::string fast6d1SearchKey(const SPropValue& p){
    if(p.ulPropTag==PROP_TAG(PT_ERROR,PROP_ID(PR_SEARCH_KEY)))return "-";
    if(p.ulPropTag!=PR_SEARCH_KEY)throw Failure{"Fast6d1KeyType",E_FAIL};
    if(!p.Value.bin.cb)return "-";
    return hexId(p.Value.bin);
}
uint32_t fast6d1Size(const SPropValue& p){
    if(p.ulPropTag==PROP_TAG(PT_ERROR,PROP_ID(PR_MESSAGE_SIZE)))return 0;
    if(p.ulPropTag!=PR_MESSAGE_SIZE)throw Failure{"Fast6d1SizeType",E_FAIL};
    return p.Value.l>0?static_cast<uint32_t>(p.Value.l):0;
}
void testFast6d1Metadata(){
    BYTE key[]={0xAB,0x01};
    SPropValue p{};p.ulPropTag=PR_SEARCH_KEY;p.Value.bin.cb=2;p.Value.bin.lpb=key;
    if(fast6d1SearchKey(p)!="AB01")throw Failure{"Fast6d1SelfTest",E_FAIL};
    p.ulPropTag=PROP_TAG(PT_ERROR,PROP_ID(PR_SEARCH_KEY));
    if(fast6d1SearchKey(p)!="-")throw Failure{"Fast6d1SelfTest",E_FAIL};
    p.ulPropTag=PR_MESSAGE_SIZE;p.Value.l=123;
    if(fast6d1Size(p)!=123)throw Failure{"Fast6d1SelfTest",E_FAIL};
    p.Value.l=-1;if(fast6d1Size(p)!=0)throw Failure{"Fast6d1SelfTest",E_FAIL};
    p.ulPropTag=PROP_TAG(PT_ERROR,PROP_ID(PR_MESSAGE_SIZE));
    if(fast6d1Size(p)!=0)throw Failure{"Fast6d1SelfTest",E_FAIL};
    bool rejected=false;try{fast6d1SearchKey(p);}catch(const Failure&){rejected=true;}
    if(!rejected)throw Failure{"Fast6d1SelfTest",E_FAIL};
}
#endif
void readParityFolder(SystemMapi& api,IMAPIFolder* folder,bool sent,size_t index,std::ostringstream& out,ULONG& total){
    LPMAPITABLE raw=nullptr;
    auto hr=folder->GetContentsTable(0,&raw);Ptr<IMAPITable> table(raw);check(hr,"ParityContents");if(!table)throw Failure{"ParityContents",E_FAIL};
    ULONG dateTag=sent?PR_CLIENT_SUBMIT_TIME:PR_MESSAGE_DELIVERY_TIME;
#ifdef OPA_FAST6D1
    SizedSPropTagArray(5,cols)={5,{PR_ENTRYID,PR_MESSAGE_CLASS_A,dateTag,PR_SEARCH_KEY,PR_MESSAGE_SIZE}};
    constexpr ULONG parityColumns=5;
#else
    SizedSPropTagArray(3,cols)={3,{PR_ENTRYID,PR_MESSAGE_CLASS_A,dateTag}};
    constexpr ULONG parityColumns=3;
#endif
    check(table->SetColumns(reinterpret_cast<LPSPropTagArray>(&cols),0),"ParityColumns");
    ULONG before=0,after=0,visited=0;check(table->GetRowCount(0,&before),"ParityCount");
    if(before>250000||before>250000-total)throw Failure{"ParityLimit",E_FAIL};
    out<<"F "<<index<<" "<<before<<"\n";
    std::set<std::string> seen;
    for(;;){
        Rows rows(api);check(table->QueryRows(256,0,&rows.p),"ParityRows");
        if(!rows.p||rows.p->cRows>256)throw Failure{"ParityRows",E_FAIL};
        if(!rows.p->cRows)break;
        for(ULONG i=0;i<rows.p->cRows;++i){
            auto& row=rows.p->aRow[i];if(row.cValues!=parityColumns||!row.lpProps||row.lpProps[0].ulPropTag!=PR_ENTRYID)throw Failure{"ParityRow",E_FAIL};
            auto id=hexId(row.lpProps[0].Value.bin);
            if(!seen.insert(id).second||++visited>before||++total>250000)throw Failure{"ParityCount",E_FAIL};
            auto& cls=row.lpProps[1];auto& date=row.lpProps[2];
            bool ordinary=cls.ulPropTag==PR_MESSAGE_CLASS_A&&cls.Value.lpszA&&std::string(cls.Value.lpszA)=="IPM.Note";
            uint64_t ticks=0;if(date.ulPropTag==dateTag)ticks=(uint64_t(date.Value.ft.dwHighDateTime)<<32)|date.Value.ft.dwLowDateTime;
#ifdef OPA_FAST6D1
            const auto key=fast6d1SearchKey(row.lpProps[3]);const auto size=fast6d1Size(row.lpProps[4]);
            if(ordinary&&ticks&&ticks<915148800000000000ULL)out<<"R "<<id<<" "<<ticks<<" "<<key<<" "<<size<<"\n";
            else out<<"E "<<id<<" "<<key<<" "<<size<<"\n";
#else
            if(ordinary&&ticks&&ticks<915148800000000000ULL)out<<"R "<<id<<" "<<ticks<<"\n";
            else out<<"E "<<id<<"\n";
#endif
            if(out.tellp()>static_cast<std::streamoff>(32*1024*1024))throw Failure{"ParityLimit",E_FAIL};
        }
    }
    check(table->GetRowCount(0,&after),"ParityCount");if(visited!=before||after!=before)throw Failure{"ParityCount",E_FAIL};
}
// FAST2b: metadata-only pair scan. Keys stay in native memory; no writer API.
struct KeyStats{
    ULONG rows=0,searchMissing=0,recordMissing=0,searchDuplicates=0,recordDuplicates=0;
    std::set<FolderId> entries,search,record;
    void add(const FolderId& entry,const FolderId& sk,const FolderId& rk){
        if(entry.empty()||!entries.insert(entry).second)throw Failure{"PairRowIdentity",E_FAIL};
        ++rows;
        if(sk.empty())++searchMissing;else if(!search.insert(sk).second)++searchDuplicates;
        if(rk.empty())++recordMissing;else if(!record.insert(rk).second)++recordDuplicates;
    }
};
FolderId optionalPairKey(const SPropValue& p,ULONG tag){
    if(p.ulPropTag==PROP_TAG(PT_ERROR,PROP_ID(tag)))return {};
    if(p.ulPropTag!=tag)throw Failure{"PairKeyType",E_FAIL};
    if(!p.Value.bin.cb)return {};
    return binaryId(p,tag,"PairKeyType");
}
KeyStats scanPairKeys(SystemMapi& api,IMAPIFolder* folder){
    LPMAPITABLE raw=nullptr;auto hr=folder->GetContentsTable(0,&raw);
    Ptr<IMAPITable> table(raw);check(hr,"PairContents");if(!table)throw Failure{"PairContents",E_FAIL};
    SizedSPropTagArray(3,cols)={3,{PR_ENTRYID,PR_SEARCH_KEY,PR_RECORD_KEY}};
    check(table->SetColumns(reinterpret_cast<LPSPropTagArray>(&cols),0),"PairColumns");
    ULONG before=0,after=0;check(table->GetRowCount(0,&before),"PairCount");
    if(before>250000)throw Failure{"PairLimit",E_FAIL};
    KeyStats stats;size_t bytes=0;
    for(;;){
        Rows rows(api);check(table->QueryRows(256,0,&rows.p),"PairRows");
        if(!rows.p||rows.p->cRows>256)throw Failure{"PairRows",E_FAIL};
        if(!rows.p->cRows)break;
        for(ULONG i=0;i<rows.p->cRows;++i){
            auto& row=rows.p->aRow[i];if(row.cValues!=3||!row.lpProps)throw Failure{"PairRows",E_FAIL};
            auto id=binaryId(row.lpProps[0],PR_ENTRYID,"PairRowIdentity");
            auto sk=optionalPairKey(row.lpProps[1],PR_SEARCH_KEY);
            auto rk=optionalPairKey(row.lpProps[2],PR_RECORD_KEY);
            bytes+=id.size()+sk.size()+rk.size();if(bytes>64*1024*1024)throw Failure{"PairLimit",E_FAIL};
            stats.add(id,sk,rk);if(stats.rows>before)throw Failure{"PairCount",E_FAIL};
        }
    }
    check(table->GetRowCount(0,&after),"PairCount");
    if(after!=before||stats.rows!=before)throw Failure{"PairCount",E_FAIL};
    return stats;
}
ULONG intersectionCount(const std::set<FolderId>& a,const std::set<FolderId>& b){
    ULONG n=0;for(const auto& k:a)if(b.count(k))++n;return n;
}
Ptr<IMsgStore> openPairStore(SystemMapi& api,IMAPISession* session,const FolderId& expected){
    LPMAPITABLE raw=nullptr;auto hr=session->GetMsgStoresTable(0,&raw);
    Ptr<IMAPITable> table(raw);check(hr,"StoresTable");if(!table)throw Failure{"StoresTable",E_FAIL};
    SizedSPropTagArray(1,cols)={1,{PR_ENTRYID}};
    check(table->SetColumns(reinterpret_cast<LPSPropTagArray>(&cols),0),"StoreColumns");
    FolderId matched;ULONG matches=0,total=0;
    for(;;){
        Rows rows(api);check(table->QueryRows(128,0,&rows.p),"StoreRows");
        if(!rows.p||rows.p->cRows>128||total+rows.p->cRows>4096)throw Failure{"StoreRows",E_FAIL};
        if(!rows.p->cRows)break;total+=rows.p->cRows;
        for(ULONG i=0;i<rows.p->cRows;++i){
            auto& row=rows.p->aRow[i];if(row.cValues!=1||!row.lpProps||row.lpProps[0].ulPropTag!=PR_ENTRYID)throw Failure{"StoreRow",E_FAIL};
            if(equal(session,expected,row.lpProps[0].Value.bin)){
                ++matches;matched=binaryId(row.lpProps[0],PR_ENTRYID,"PairStoreIdentity");
            }
        }
    }
    if(matches!=1)throw Failure{"StoreNotUnique",E_FAIL};
    LPMDB rawStore=nullptr;hr=session->OpenMsgStore(0,static_cast<ULONG>(matched.size()),reinterpret_cast<LPENTRYID>(matched.data()),nullptr,MDB_NO_DIALOG|MDB_NO_MAIL,&rawStore);
    Ptr<IMsgStore> store(rawStore);check(hr,"OpenStore");if(!store)throw Failure{"OpenStore",E_FAIL};return store;
}
Ptr<IUnknown> openPairFolder(SystemMapi& api,IMAPISession* session,IMsgStore* store,const FolderId& storeId,const FolderId& expectedRoot,const FolderId& folderId){
    SizedSPropTagArray(1,tags)={1,{PR_IPM_SUBTREE_ENTRYID}};ULONG count=0;Props rootProp(api);
    check(store->GetProps(reinterpret_cast<LPSPropTagArray>(&tags),0,&count,&rootProp.p),"RootProperty");
    if(count!=1||!rootProp.p)throw Failure{"RootProperty",E_FAIL};
    auto actualRoot=binaryId(rootProp.p[0],PR_IPM_SUBTREE_ENTRYID,"RootId");
    if(!compareFolderIds(store,expectedRoot,actualRoot))throw Failure{"RootMismatch",E_FAIL};
    auto root=openParityFolder(store,actualRoot,"OpenRoot");
    auto ri=inspectParityFolder(api,session,store,static_cast<IMAPIFolder*>(root.get()),actualRoot,storeId,{},true);
    auto opened=openParityFolder(store,folderId,"ParityRequestedOpen");
    auto identity=inspectParityFolder(api,session,store,static_cast<IMAPIFolder*>(opened.get()),folderId,storeId,ri.key);
    verifyParityAncestry(identity,ri.key,[&](const FolderId& parentId){
        auto parent=openParityFolder(store,parentId,"ParityParentOpen");
        return inspectParityFolder(api,session,store,static_cast<IMAPIFolder*>(parent.get()),parentId,storeId,ri.key);
    });
    return opened;
}
void pairReport(SystemMapi& api,IMAPISession* session,IMsgStore* source,const Request& r,std::ostringstream& out){
    ULONG same=0;check(session->CompareEntryIDs(static_cast<ULONG>(r.store.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(r.store.data())),
        static_cast<ULONG>(r.pairDestinationStore.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(r.pairDestinationStore.data())),0,&same),"PairStoreIdentity");
    if(same)throw Failure{"PairStoreIdentity",E_ACCESSDENIED};
    auto destination=openPairStore(api,session,r.pairDestinationStore);
    auto sf=openPairFolder(api,session,source,r.store,r.root,r.pairSourceFolder);
    auto df=openPairFolder(api,session,destination.get(),r.pairDestinationStore,r.pairDestinationRoot,r.pairDestinationFolder);
    auto a=scanPairKeys(api,static_cast<IMAPIFolder*>(sf.get()));
    auto b=scanPairKeys(api,static_cast<IMAPIFolder*>(df.get()));
    out<<a.rows<<" "<<b.rows<<" "<<a.searchMissing<<" "<<b.searchMissing<<" "<<a.searchDuplicates<<" "<<b.searchDuplicates<<" "
       <<a.recordMissing<<" "<<b.recordMissing<<" "<<a.recordDuplicates<<" "<<b.recordDuplicates<<" "
       <<intersectionCount(a.search,b.search)<<" "<<intersectionCount(a.record,b.record);
}
void testPairKeys(){
    KeyStats a,b;
    a.add({1},{10},{20});a.add({2},{10},{21});a.add({3},{},{21});
    b.add({1},{10},{20});b.add({4},{11},{});
    if(a.rows!=3||a.searchMissing!=1||a.searchDuplicates!=1||a.recordDuplicates!=1||b.recordMissing!=1||
       intersectionCount(a.search,b.search)!=1||intersectionCount(a.record,b.record)!=1)throw Failure{"PairSelfTest",E_FAIL};
    bool rejected=false;try{a.add({1},{12},{22});}catch(const Failure& e){rejected=std::string(e.stage)=="PairRowIdentity";}
    if(!rejected)throw Failure{"PairSelfTest",E_FAIL};
    SPropValue error{};error.ulPropTag=PROP_TAG(PT_ERROR,PROP_ID(PR_SEARCH_KEY));
    if(!optionalPairKey(error,PR_SEARCH_KEY).empty())throw Failure{"PairSelfTest",E_FAIL};
    bool wrongType=false;try{(void)optionalPairKey(error,PR_RECORD_KEY);}catch(const Failure& e){wrongType=std::string(e.stage)=="PairKeyType";}
    if(!wrongType)throw Failure{"PairSelfTest",E_FAIL};
}

// FAST6e2b1 uses the same session, identity checks and table reader as --parity.
// Times are non-overlapping intervals on a monotonic clock, in microseconds.
using ScanClock=std::chrono::steady_clock;
using ScanPoint=ScanClock::time_point;
static uint64_t scanUs(ScanPoint from,ScanPoint to){
    return static_cast<uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(to-from).count());
}
struct ScanTimes {
    uint64_t logon=0,identity=0,openStore=0,hierarchy=0,folderOpen=0,scan=0;
    uint64_t folderRelease=0,storeRelease=0,sessionRelease=0;
    ULONG rows=0;
    ScanPoint last{};
    void mark(uint64_t& field){auto now=ScanClock::now();field+=scanUs(last,now);last=now;}
};
ULONG discoverSession(SystemMapi& api,const Handle& outlook,const Request& r,
                      std::ostringstream* parity,std::ostringstream* pair,ScanTimes* timing){
    LPMAPISESSION raw=nullptr;
    // Match the named-profile flags of Microsoft's MrMAPI. Explicitly request a
    // separate nonmessaging session for the already observed existing profile.
    // No default, UI, credentials, shared-session publication or automatic retry.
    auto profile=r.profile;
    constexpr ULONG flags=MAPI_EXTENDED|MAPI_NO_MAIL|MAPI_UNICODE|MAPI_NEW_SESSION;
    static_assert((flags & (MAPI_LOGON_UI|MAPI_ALLOW_OTHERS|MAPI_FORCE_DOWNLOAD|MAPI_TIMEOUT_SHORT))==0,"Nonmessaging independent logon");
    if(timing)timing->last=ScanClock::now();
    auto hr=api.logon(0,profile.data(),nullptr,flags,&raw);
    if(timing)timing->mark(timing->logon);
    Ptr<IMAPISession> session(raw);check(hr,"IndependentLogon");if(!session)throw Failure{"Session",E_FAIL};
    LPMAPITABLE rt=nullptr;hr=session->GetMsgStoresTable(0,&rt);Ptr<IMAPITable> table(rt);check(hr,"StoresTable");if(!table)throw Failure{"StoresTable",E_FAIL};
    SizedSPropTagArray(1,cols)={1,{PR_ENTRYID}};
    check(table->SetColumns(reinterpret_cast<LPSPropTagArray>(&cols),0),"StoreColumns");
    std::vector<BYTE> matched;ULONG matches=0,total=0;
    for(;;){
        Rows rows(api);check(table->QueryRows(128,0,&rows.p),"StoreRows");if(!rows.p)throw Failure{"StoreRows",E_FAIL};
        if(!rows.p->cRows)break;
        if(rows.p->cRows>128||total+rows.p->cRows>4096)throw Failure{"StoreLimit",E_FAIL};total+=rows.p->cRows;
        for(ULONG i=0;i<rows.p->cRows;++i){auto& row=rows.p->aRow[i];if(row.cValues!=1||!row.lpProps||row.lpProps[0].ulPropTag!=PR_ENTRYID)throw Failure{"StoreRow",E_FAIL};
            const auto& id=row.lpProps[0].Value.bin;if(equal(session.get(),r.store,id)){++matches;matched.assign(id.lpb,id.lpb+id.cb);}}
    }
    if(matches!=1)throw Failure{"StoreNotUnique",E_FAIL};
    verifyProfile(api,session.get(),r.profile);
    verifyProcess(outlook.h,r);
    if(timing)timing->mark(timing->identity);
    LPMDB sm=nullptr;hr=session->OpenMsgStore(0,static_cast<ULONG>(matched.size()),reinterpret_cast<LPENTRYID>(matched.data()),nullptr,MDB_NO_DIALOG|MDB_NO_MAIL,&sm);
    Ptr<IMsgStore> store(sm);check(hr,"OpenStore");if(!store)throw Failure{"OpenStore",E_FAIL};
    if(timing)timing->mark(timing->openStore);
    if(pair){pairReport(api,session.get(),store.get(),r,*pair);verifyProcess(outlook.h,r);return 0;}
    // Match provider's IPM subtree against the root OOM discovered.
    SizedSPropTagArray(1,rootTag)={1,{PR_IPM_SUBTREE_ENTRYID}};ULONG count=0;Props rootProp(api);
    check(store->GetProps(reinterpret_cast<LPSPropTagArray>(&rootTag),0,&count,&rootProp.p),"RootProperty");
    if(count!=1||!rootProp.p||rootProp.p[0].ulPropTag!=PR_IPM_SUBTREE_ENTRYID)throw Failure{"RootProperty",E_FAIL};
    auto& root=rootProp.p[0].Value.bin;if(!root.cb||!root.lpb||root.cb>4096)throw Failure{"RootId",E_FAIL};
    ULONG same=0;check(store->CompareEntryIDs(static_cast<ULONG>(r.root.size()),reinterpret_cast<LPENTRYID>(const_cast<BYTE*>(r.root.data())),root.cb,reinterpret_cast<LPENTRYID>(root.lpb),0,&same),"CompareRoot");
    if(!same)throw Failure{"RootMismatch",E_FAIL};
    ULONG type=0;LPUNKNOWN obj=nullptr;hr=store->OpenEntry(root.cb,reinterpret_cast<LPENTRYID>(root.lpb),nullptr,0,&type,&obj);
    Ptr<IUnknown> owner(obj);check(hr,"OpenRoot");if(!owner||type!=MAPI_FOLDER)throw Failure{"RootType",E_FAIL};
    auto folder=static_cast<IMAPIFolder*>(owner.get());
    LPMAPITABLE ht=nullptr;hr=folder->GetHierarchyTable(CONVENIENT_DEPTH,&ht);Ptr<IMAPITable> hierarchy(ht);check(hr,"Hierarchy");if(!hierarchy)throw Failure{"Hierarchy",E_FAIL};
    check(hierarchy->SetColumns(reinterpret_cast<LPSPropTagArray>(&cols),0),"FolderColumns");
    ULONG folders=0;
    for(;;){Rows rows(api);check(hierarchy->QueryRows(128,0,&rows.p),"FolderRows");if(!rows.p)throw Failure{"FolderRows",E_FAIL};if(!rows.p->cRows)break;
        if(rows.p->cRows>128||folders+rows.p->cRows>100000)throw Failure{"FolderLimit",E_FAIL};
        for(ULONG i=0;i<rows.p->cRows;++i){auto& row=rows.p->aRow[i];if(row.cValues!=1||!row.lpProps||row.lpProps[0].ulPropTag!=PR_ENTRYID||!row.lpProps[0].Value.bin.cb||!row.lpProps[0].Value.bin.lpb)throw Failure{"FolderRow",E_FAIL};}
        folders+=rows.p->cRows;
    }
    if(timing)timing->mark(timing->hierarchy);
    if(parity){
        const FolderId rootId(root.lpb,root.lpb+root.cb);
        const auto rootIdentity=inspectParityFolder(api,session.get(),store.get(),folder,rootId,r.store,{},true);
        std::set<FolderId> used;ULONG total=0;
        for(size_t i=0;i<r.folders.size();++i){
            const auto& req=r.folders[i];
            auto opened=openParityFolder(store.get(),req.id,"ParityRequestedOpen");
            auto requestedFolder=static_cast<IMAPIFolder*>(opened.get());
            auto identity=inspectParityFolder(api,session.get(),store.get(),requestedFolder,req.id,r.store,rootIdentity.key);
            verifyParityAncestry(identity,rootIdentity.key,[&](const FolderId& parentId){
                auto parent=openParityFolder(store.get(),parentId,"ParityParentOpen");
                return inspectParityFolder(api,session.get(),store.get(),static_cast<IMAPIFolder*>(parent.get()),parentId,r.store,rootIdentity.key);
            });
            claimParityFolder(identity.key,used);
            if(timing)timing->mark(timing->folderOpen);
            readParityFolder(api,requestedFolder,req.sent,i,*parity,total);
            if(timing){
                timing->mark(timing->scan);
                opened.reset();
                timing->mark(timing->folderRelease);
            }
        }
        if(timing)timing->rows=total;
        *parity<<"Z "<<total<<"\n";
    }
    verifyProcess(outlook.h,r);
    if(timing){
        timing->last=ScanClock::now();
        hierarchy.reset();owner.reset();
        timing->mark(timing->folderRelease);
        if(rootProp.p){api.freeBuffer(rootProp.p);rootProp.p=nullptr;}
        store.reset();table.reset();
        timing->mark(timing->storeRelease);
        session.reset();
        timing->mark(timing->sessionRelease);
    }
    return folders;
}
ULONG discover(const Request& r,std::ostringstream* parity=nullptr,std::ostringstream* pair=nullptr){
    Handle outlook{OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION|SYNCHRONIZE,FALSE,r.pid)};verifyProcess(outlook.h,r);
    SystemMapi api;Init init(api);
    return discoverSession(api,outlook,r,parity,pair,nullptr);
}
#ifdef OPA_FAST6D1
#include "Fast6e2b1Lifecycle.h"
#include "Fast6e2b2Host.h"
#endif
int main(int argc,char** argv){
    std::string nonce;
    try{
#ifdef OPA_FAST6D1
        if(argc==3&&(std::string(argv[1])=="--plan-host"||std::string(argv[1])=="--plan-fixture")){
            fast6e2b2::run(argv[2],std::string(argv[1])=="--plan-fixture");
            return 0;
        }
#endif
        if(argc!=2)throw Failure{"Arguments",E_INVALIDARG};
        std::string command(argv[1]);
#ifdef OPA_FAST6D1
        if(command=="--selftest-lifecycle"){testLifecycle();return 0;}
        if(command=="--lifecycle-one"||command=="--lifecycle-three"){
            if(_setmode(_fileno(stdin),_O_BINARY)==-1)throw Failure{"InputMode",E_FAIL};
            auto request=parse(std::cin,true,false);nonce=request.nonce;
            runLifecycle(request,command=="--lifecycle-three"?3:1);
            return 0;
        }
        if(command=="--selftest-fast6d1"){testFast6d1Metadata();std::cout<<"OPA-FAST6D1 SelfTest 6\n";return 0;}
        if(command!="--parity"&&command!="--validate-parity-request")throw Failure{"Arguments",E_ACCESSDENIED};
#endif
        if(command!="--probe"&&command!="--validate-request"&&command!="--selftest-profile-status"&&command!="--parity"&&command!="--validate-parity-request"&&command!="--selftest-parity-folders"&&command!="--pair-keys"&&command!="--validate-pair-request"&&command!="--selftest-pair-keys")throw Failure{"Arguments",E_INVALIDARG};
        // ASCII protocol lines use LF; binary mode preserves framing and any Windows UTF-8 preamble.
        if(_setmode(_fileno(stdin),_O_BINARY)==-1)throw Failure{"InputMode",E_FAIL};
        auto r=parse(std::cin,command=="--parity"||command=="--validate-parity-request",command=="--pair-keys"||command=="--validate-pair-request");nonce=r.nonce;
        if(command=="--validate-pair-request"){std::cout<<"OPA-FAST1/3 "<<nonce<<" ValidPairRequest "<<sizeof(void*)*8<<"\n";return 0;}
        if(command=="--selftest-pair-keys"){testPairKeys();std::cout<<"OPA-FAST1/3 "<<nonce<<" PairKeyTests "<<sizeof(void*)*8<<" 4\n";return 0;}
        if(command=="--pair-keys"){std::ostringstream report;discover(r,nullptr,&report);std::cout<<"OPA-FAST1/3 "<<nonce<<" PairKeys "<<sizeof(void*)*8<<" "<<report.str()<<"\n";return 0;}
        if(command=="--validate-parity-request"){std::cout<<"OPA-FAST1/3 "<<nonce<<" ValidParityRequest "<<sizeof(void*)*8<<" "<<r.folders.size()<<"\n";return 0;}
        if(command=="--parity"){std::ostringstream rows;auto n=discover(r,&rows); 
#ifdef OPA_FAST6D1
        std::cout<<"OPA-FAST6D1/1 "<<nonce<<" ParityRows "<<sizeof(void*)*8<<" "<<n<<"\n"<<rows.str();return 0;
#else
        std::cout<<"OPA-FAST1/3 "<<nonce<<" ParityRows "<<sizeof(void*)*8<<" "<<n<<"\n"<<rows.str();return 0;
#endif
        }
        if(command=="--selftest-parity-folders"){testParityFolderResolution();std::cout<<"OPA-FAST1/3 "<<nonce<<" ParityFolderTests "<<sizeof(void*)*8<<" 7\n";return 0;}
        if(command=="--selftest-profile-status"){testStatusProfile();std::cout<<"OPA-FAST1/3 "<<nonce<<" ProfileStatusTests "<<sizeof(void*)*8<<" 10\n";return 0;}
        ULONG n=command=="--probe"?discover(r):0;
        std::cout<<"OPA-FAST1/3 "<<nonce<<" "<<(command=="--probe"?"MatchedStoreRoot":"ValidRequest")<<" "<<sizeof(void*)*8<<" "<<n<<"\n";return 0;
    }catch(const Failure& e){std::cout<<"OPA-FAST1/3 "<<(nonce.empty()?"-":nonce)<<" Blocked "<<e.stage<<" "<<static_cast<uint32_t>(e.hr)<<"\n";return 2;}
    catch(...){std::cout<<"OPA-FAST1/3 - Blocked Unexpected 0\n";return 3;}
}
