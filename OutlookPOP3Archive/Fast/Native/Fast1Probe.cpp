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
namespace mapistub { void ForceOutlookMAPI(bool); }
struct Failure { const char* stage; HRESULT hr; };
void check(HRESULT hr,const char* stage) { if(hr!=S_OK) throw Failure{stage,hr}; }
template<class T> struct Release { void operator()(T* p) const {if(p)p->Release();} };
template<class T> using Ptr=std::unique_ptr<T,Release<T>>;
struct Handle { HANDLE h; ~Handle(){if(h)CloseHandle(h);} };
struct Init { Init(){MAPIINIT_0 i{MAPI_INIT_VERSION,0};check(MAPIInitialize(&i),"Initialize");} ~Init(){MAPIUninitialize();} };
struct Rows { LPSRowSet p=nullptr; ~Rows(){if(p){for(ULONG i=0;i<p->cRows;++i)MAPIFreeBuffer(p->aRow[i].lpProps);MAPIFreeBuffer(p);}} };
struct Props { LPSPropValue p=nullptr; ~Props(){if(p)MAPIFreeBuffer(p);} };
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
struct Request {std::string nonce; DWORD pid; uint64_t start; std::vector<BYTE> store,root;};
Request parse(std::istream& in) {
    // Windows PowerShell's redirected stdin StreamWriter may emit a UTF-8 BOM.
    // Accept one exact preamble only before the protocol header; payload stays ASCII.
    if(in.peek()==0xef){
        if(in.get()!=0xef||in.get()!=0xbb||in.get()!=0xbf)throw Failure{"Protocol",E_INVALIDARG};
    }
    if(line(in,32)!="OPA-FAST1/1")throw Failure{"Version",E_INVALIDARG};
    auto nonce=line(in,32); if(nonce.size()!=32||hex(nonce).size()!=16)throw Failure{"Nonce",E_INVALIDARG};
    auto pid=number(line(in,10));auto start=number(line(in,20));if(!pid||pid>MAXDWORD||!start)throw Failure{"Process",E_INVALIDARG};
    auto store=hex(line(in,8192));auto root=hex(line(in,8192));
    if(in.peek()!=std::char_traits<char>::eof())throw Failure{"TrailingInput",E_INVALIDARG};
    return {nonce,static_cast<DWORD>(pid),start,std::move(store),std::move(root)};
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
ULONG discover(const Request& r){
    Handle outlook{OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION|SYNCHRONIZE,FALSE,r.pid)};verifyProcess(outlook.h,r);
    mapistub::ForceOutlookMAPI(true);Init init;
    LPMAPISESSION raw=nullptr;
    // No default profile, UI, explicit new session, credentials or mail activation.
    auto hr=MAPILogonEx(0,nullptr,nullptr,MAPI_EXTENDED|MAPI_EXPLICIT_PROFILE|MAPI_NO_MAIL|MAPI_TIMEOUT_SHORT,&raw);
    Ptr<IMAPISession> session(raw);check(hr,"SharedLogon");if(!session)throw Failure{"Session",E_FAIL};
    LPMAPITABLE rt=nullptr;hr=session->GetMsgStoresTable(0,&rt);Ptr<IMAPITable> table(rt);check(hr,"StoresTable");if(!table)throw Failure{"StoresTable",E_FAIL};
    SizedSPropTagArray(1,cols)={1,{PR_ENTRYID}};
    check(table->SetColumns(reinterpret_cast<LPSPropTagArray>(&cols),0),"StoreColumns");
    std::vector<BYTE> matched;ULONG matches=0,total=0;
    for(;;){
        Rows rows;check(table->QueryRows(128,0,&rows.p),"StoreRows");if(!rows.p)throw Failure{"StoreRows",E_FAIL};
        if(!rows.p->cRows)break;
        if(rows.p->cRows>128||total+rows.p->cRows>4096)throw Failure{"StoreLimit",E_FAIL};total+=rows.p->cRows;
        for(ULONG i=0;i<rows.p->cRows;++i){auto& row=rows.p->aRow[i];if(row.cValues!=1||!row.lpProps||row.lpProps[0].ulPropTag!=PR_ENTRYID)throw Failure{"StoreRow",E_FAIL};
            const auto& id=row.lpProps[0].Value.bin;if(equal(session.get(),r.store,id)){++matches;matched.assign(id.lpb,id.lpb+id.cb);}}
    }
    if(matches!=1)throw Failure{"StoreNotUnique",E_FAIL};
    verifyProcess(outlook.h,r);
    LPMDB sm=nullptr;hr=session->OpenMsgStore(0,static_cast<ULONG>(matched.size()),reinterpret_cast<LPENTRYID>(matched.data()),nullptr,MDB_NO_DIALOG|MDB_NO_MAIL,&sm);
    Ptr<IMsgStore> store(sm);check(hr,"OpenStore");if(!store)throw Failure{"OpenStore",E_FAIL};
    // Match provider's IPM subtree against the root OOM discovered.
    SizedSPropTagArray(1,rootTag)={1,{PR_IPM_SUBTREE_ENTRYID}};ULONG count=0;Props rootProp;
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
    for(;;){Rows rows;check(hierarchy->QueryRows(128,0,&rows.p),"FolderRows");if(!rows.p)throw Failure{"FolderRows",E_FAIL};if(!rows.p->cRows)break;
        if(rows.p->cRows>128||folders+rows.p->cRows>100000)throw Failure{"FolderLimit",E_FAIL};
        for(ULONG i=0;i<rows.p->cRows;++i){auto& row=rows.p->aRow[i];if(row.cValues!=1||!row.lpProps||row.lpProps[0].ulPropTag!=PR_ENTRYID||!row.lpProps[0].Value.bin.cb||!row.lpProps[0].Value.bin.lpb)throw Failure{"FolderRow",E_FAIL};}
        folders+=rows.p->cRows;
    }
    verifyProcess(outlook.h,r);return folders;
}
int main(int argc,char** argv){
    std::string nonce;
    try{
        if(argc!=2)throw Failure{"Arguments",E_INVALIDARG};
        std::string command(argv[1]);if(command!="--probe"&&command!="--validate-request")throw Failure{"Arguments",E_INVALIDARG};
        // ASCII protocol lines use LF; binary mode preserves framing and any Windows UTF-8 preamble.
        if(_setmode(_fileno(stdin),_O_BINARY)==-1)throw Failure{"InputMode",E_FAIL};
        auto r=parse(std::cin);nonce=r.nonce;
        ULONG n=command=="--probe"?discover(r):0;
        std::cout<<"OPA-FAST1/1 "<<nonce<<" "<<(command=="--probe"?"MatchedStoreRoot":"ValidRequest")<<" "<<sizeof(void*)*8<<" "<<n<<"\n";return 0;
    }catch(const Failure& e){std::cout<<"OPA-FAST1/1 "<<(nonce.empty()?"-":nonce)<<" Blocked "<<e.stage<<" "<<static_cast<uint32_t>(e.hr)<<"\n";return 2;}
    catch(...){std::cout<<"OPA-FAST1/1 - Blocked Unexpected 0\n";return 3;}
}
