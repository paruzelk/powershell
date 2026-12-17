cmake_minimum_required(VERSION 3.20)
project(OPAFast1 LANGUAGES CXX)
if(NOT WIN32 OR NOT MSVC)
  message(FATAL_ERROR "Windows MSVC required")
endif()
set(MAPI_STUB_ROOT "" CACHE PATH "Pinned Microsoft MAPIStubLibrary checkout")
if(NOT EXISTS "${MAPI_STUB_ROOT}/include/MAPIX.h")
  message(FATAL_ERROR "MAPIStubLibrary headers required")
endif()
# Use pinned MAPI headers only; resolve public functions from system MAPI32 at runtime.
add_executable(OPAFast1Probe Native/Fast1Probe.cpp)
target_include_directories(OPAFast1Probe PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast1Probe PRIVATE cxx_std_17)
target_compile_definitions(OPAFast1Probe PRIVATE UNICODE _UNICODE)
target_compile_options(OPAFast1Probe PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast1Probe PRIVATE advapi32)

# Separate one-shot pilot; never linked into the read-only helper.
add_executable(OPAFast2cPilot Native/Fast2cPilot.cpp)
target_include_directories(OPAFast2cPilot PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast2cPilot PRIVATE cxx_std_17)
target_compile_definitions(OPAFast2cPilot PRIVATE UNICODE _UNICODE)
target_compile_options(OPAFast2cPilot PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast2cPilot PRIVATE advapi32)

# FAST3a recovery binary: compile out all writable store/folder/CopyMessages code.
add_executable(OPAFast3aObserver Native/Fast2cPilot.cpp)
target_include_directories(OPAFast3aObserver PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast3aObserver PRIVATE cxx_std_17)
target_compile_definitions(OPAFast3aObserver PRIVATE UNICODE _UNICODE OPA_FAST3A_OBSERVER)
target_compile_options(OPAFast3aObserver PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast3aObserver PRIVATE advapi32)

# FAST3b bounded continuation target, separate from accepted pilot and observer.
add_executable(OPAFast3bWriter Native/Fast2cPilot.cpp)
target_include_directories(OPAFast3bWriter PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast3bWriter PRIVATE cxx_std_17)
target_compile_definitions(OPAFast3bWriter PRIVATE UNICODE _UNICODE OPA_FAST3B_WRITER)
target_compile_options(OPAFast3bWriter PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast3bWriter PRIVATE advapi32)

# FAST4 distinct filtered writer and independent observer.
foreach(target OPAFast4Writer OPAFast4Observer)
  add_executable(${target} Native/Fast2cPilot.cpp)
  target_include_directories(${target} PRIVATE "${MAPI_STUB_ROOT}/include")
  target_compile_features(${target} PRIVATE cxx_std_17)
  target_compile_definitions(${target} PRIVATE UNICODE _UNICODE OPA_FAST4)
  target_compile_options(${target} PRIVATE /utf-8 /EHsc)
  target_link_libraries(${target} PRIVATE advapi32)
endforeach()
target_compile_definitions(OPAFast4Writer PRIVATE OPA_FAST3B_WRITER)
target_compile_definitions(OPAFast4Observer PRIVATE OPA_FAST3A_OBSERVER)

# FAST5 large-group isolated writer and independent observer.
foreach(target OPAFast5Writer OPAFast5Observer)
  add_executable(${target} Native/Fast2cPilot.cpp)
  target_include_directories(${target} PRIVATE "${MAPI_STUB_ROOT}/include")
  target_compile_features(${target} PRIVATE cxx_std_17)
  target_compile_definitions(${target} PRIVATE UNICODE _UNICODE OPA_FAST4 OPA_FAST5)
  target_compile_options(${target} PRIVATE /utf-8 /EHsc)
  target_link_libraries(${target} PRIVATE advapi32)
endforeach()
target_compile_definitions(OPAFast5Writer PRIVATE OPA_FAST3B_WRITER)
target_compile_definitions(OPAFast5Observer PRIVATE OPA_FAST3A_OBSERVER)

# FAST5b read-only combined planning/observation and measured one-shot writer.
foreach(target OPAFast5bWriter OPAFast5bObserver)
  add_executable(${target} Native/Fast2cPilot.cpp)
  target_include_directories(${target} PRIVATE "${MAPI_STUB_ROOT}/include")
  target_compile_features(${target} PRIVATE cxx_std_17)
  target_compile_definitions(${target} PRIVATE UNICODE _UNICODE OPA_FAST4 OPA_FAST5 OPA_FAST5B)
  target_compile_options(${target} PRIVATE /utf-8 /EHsc)
  target_link_libraries(${target} PRIVATE advapi32)
endforeach()
target_compile_definitions(OPAFast5bWriter PRIVATE OPA_FAST3B_WRITER)
target_compile_definitions(OPAFast5bObserver PRIVATE OPA_FAST3A_OBSERVER)

# FAST5c diagnostics only: no writable objects or CopyMessages.
add_executable(OPAFast5cObserver Native/Fast2cPilot.cpp)
target_include_directories(OPAFast5cObserver PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast5cObserver PRIVATE cxx_std_17)
target_compile_definitions(OPAFast5cObserver PRIVATE UNICODE _UNICODE OPA_FAST4 OPA_FAST5 OPA_FAST5B OPA_FAST5C OPA_FAST3A_OBSERVER)
target_compile_options(OPAFast5cObserver PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast5cObserver PRIVATE advapi32)

# FAST5d bounded read-only MAPI initialization host.
add_executable(OPAFast5dHost Native/Fast5dHost.cpp)
target_include_directories(OPAFast5dHost PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast5dHost PRIVATE cxx_std_17)
target_compile_definitions(OPAFast5dHost PRIVATE UNICODE _UNICODE OPA_FAST4 OPA_FAST5 OPA_FAST5B OPA_FAST5C OPA_FAST3A_OBSERVER OPA_FAST5D_HOST)
target_compile_options(OPAFast5dHost PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast5dHost PRIVATE advapi32)

# FAST6d1: native metadata reader only; no CopyMessages or writable MAPI code.
add_executable(OPAFast6d1Reader Native/Fast1Probe.cpp)
target_include_directories(OPAFast6d1Reader PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast6d1Reader PRIVATE cxx_std_17)
target_compile_definitions(OPAFast6d1Reader PRIVATE UNICODE _UNICODE OPA_FAST6D1)
target_compile_options(OPAFast6d1Reader PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast6d1Reader PRIVATE advapi32)

# FAST6d2: exact-group native transport for the existing isolated profile only.
foreach(target OPAFast6d2Writer OPAFast6d2Observer)
  add_executable(${target} Native/Fast2cPilot.cpp)
  target_include_directories(${target} PRIVATE "${MAPI_STUB_ROOT}/include")
  target_compile_features(${target} PRIVATE cxx_std_17)
  target_compile_definitions(${target} PRIVATE UNICODE _UNICODE OPA_FAST4 OPA_FAST5 OPA_FAST5B OPA_FAST6D2)
  target_compile_options(${target} PRIVATE /utf-8 /EHsc)
  target_link_libraries(${target} PRIVATE advapi32)
endforeach()
target_compile_definitions(OPAFast6d2Writer PRIVATE OPA_FAST3B_WRITER)
# Preserve observer's compile-time denial of all writable MAPI operations.
target_compile_definitions(OPAFast6d2Observer PRIVATE OPA_FAST3A_OBSERVER)

# FAST6d4: multi-route preclaim host, read-only, no writer code.
add_executable(OPAFast6d4Host Native/Fast6d4Host.cpp)
target_include_directories(OPAFast6d4Host PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast6d4Host PRIVATE cxx_std_17)
target_compile_definitions(OPAFast6d4Host PRIVATE UNICODE _UNICODE OPA_FAST4 OPA_FAST5 OPA_FAST5B OPA_FAST5C OPA_FAST3A_OBSERVER OPA_FAST5D_HOST OPA_FAST6D2)
target_compile_options(OPAFast6d4Host PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast6d4Host PRIVATE advapi32)

# FAST6e1: real-profile exact group observer; no writable MAPI code.
add_executable(OPAFast6e1Observer Native/Fast2cPilot.cpp)
target_include_directories(OPAFast6e1Observer PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast6e1Observer PRIVATE cxx_std_17)
target_compile_definitions(OPAFast6e1Observer PRIVATE UNICODE _UNICODE OPA_FAST4 OPA_FAST5 OPA_FAST5B OPA_FAST6D2 OPA_FAST6E1_OBSERVER OPA_FAST3A_OBSERVER)
target_compile_options(OPAFast6e1Observer PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast6e1Observer PRIVATE advapi32)

# FAST6e2: separate ordinary-profile pilot. Existing observer remains read-only.
add_executable(OPAFast6e2Writer Native/Fast2cPilot.cpp)
target_include_directories(OPAFast6e2Writer PRIVATE "${MAPI_STUB_ROOT}/include")
target_compile_features(OPAFast6e2Writer PRIVATE cxx_std_17)
target_compile_definitions(OPAFast6e2Writer PRIVATE UNICODE _UNICODE OPA_FAST4 OPA_FAST5 OPA_FAST5B OPA_FAST6D2 OPA_FAST6E2_WRITER OPA_FAST3B_WRITER)
target_compile_options(OPAFast6e2Writer PRIVATE /utf-8 /EHsc)
target_link_libraries(OPAFast6e2Writer PRIVATE advapi32 bcrypt)
