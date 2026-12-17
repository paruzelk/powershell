#pragma once
#include <bcrypt.h>
// Operational checks for a trusted local test directory, not a security
// boundary against another process running as the operator.
static std::string fast6e2Wire;
static std::string fast6e2Digest(const std::string& wire){
    BYTE digest[32]{};
    if(BCryptHash(BCRYPT_SHA256_ALG_HANDLE,nullptr,0,
        reinterpret_cast<PUCHAR>(const_cast<char*>(wire.data())),static_cast<ULONG>(wire.size()),digest,32)!=0)
        throw Failure{"Fast6e2Digest",E_FAIL};
    const char* digits="0123456789ABCDEF";std::string text;
    for(auto b:digest){text+=digits[b>>4];text+=digits[b&15];}
    return text;
}
static std::string fast6e2Read(const std::wstring& file){
    Handle h{CreateFileW(file.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT,nullptr)};
    BY_HANDLE_FILE_INFORMATION info{};
    if(h.h==INVALID_HANDLE_VALUE||!GetFileInformationByHandle(h.h,&info)||
        (info.dwFileAttributes&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT))||
        info.nFileSizeHigh||!info.nFileSizeLow||info.nFileSizeLow>16*1024*1024)throw Failure{"Fast6e2Evidence",E_ACCESSDENIED};
    std::string s(info.nFileSizeLow,'\0');DWORD n=0;
    if(!ReadFile(h.h,&s[0],info.nFileSizeLow,&n,nullptr)||n!=info.nFileSizeLow||s.back()!='\n')throw Failure{"Fast6e2Evidence",E_FAIL};
    return s;
}
static void fast6e2Admission(const std::wstring& path){
    const std::wstring suffix=L"\\OutlookPOP3Archive-Transactions\\FastHistory\\";
    const auto pos=path.rfind(suffix);
    if(pos==std::wstring::npos||pos<2||path.size()!=pos+suffix.size()+13||
        path.find(L"..")!=std::wstring::npos||path.find(L':',2)!=std::wstring::npos||
        path.find(L'/')!=std::wstring::npos)throw Failure{"Fast6e2GuardPath",E_ACCESSDENIED};
    auto name=path.substr(pos+suffix.size(),5);
    if(name[0]!=L'G'||name.find_first_not_of(L"0123456789",1)!=std::wstring::npos||name==L"G0000")
        throw Failure{"Fast6e2GuardPath",E_ACCESSDENIED};
    auto root=path.substr(0,pos+suffix.size());
    auto transaction=root.substr(0,root.size()-std::wstring(L"FastHistory\\").size());
    auto attr=GetFileAttributesW((transaction+L"ARCH4.lease").c_str());
    if(attr==INVALID_FILE_ATTRIBUTES||!(attr&FILE_ATTRIBUTE_READONLY))throw Failure{"Fast6e2Fence",E_ACCESSDENIED};
    for(auto lease:{L"ARCH4.lease",L"ARCH7d.worker.lease",L"ARCH7d.supervisor.lease"}){
        auto f=CreateFileW((transaction+lease).c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE,nullptr,OPEN_EXISTING,0,nullptr);
        if(f!=INVALID_HANDLE_VALUE){CloseHandle(f);throw Failure{"Fast6e2Unheld",E_ACCESSDENIED};}
        if(GetLastError()!=ERROR_SHARING_VIOLATION)throw Failure{"Fast6e2Lease",E_ACCESSDENIED};
    }
    auto owner=fast6e2Read(root+L"owner.json"),intent=fast6e2Read(root+name+L".intent.json");
    if(owner.find("\"Schema\":\"OPA.Fast6e2.Owner.1\"")==std::string::npos||
       intent.find("\"Schema\":\"OPA.Fast6e2.Intent.1\"")==std::string::npos||
       intent.find("\"OwnerHash\":\""+fast6e2Digest(owner)+"\"")==std::string::npos||
       intent.find("\"WriterSha256\":\""+fast6e2Digest(fast6e2Wire)+"\"")==std::string::npos)
        throw Failure{"Fast6e2Intent",E_ACCESSDENIED};
    for(auto ext:{L".receipt.json",L".return.json"}){
        if(GetFileAttributesW((root+name+ext).c_str())!=INVALID_FILE_ATTRIBUTES||GetLastError()!=ERROR_FILE_NOT_FOUND)
            throw Failure{"Fast6e2Settled",E_ACCESSDENIED};
    }
}
