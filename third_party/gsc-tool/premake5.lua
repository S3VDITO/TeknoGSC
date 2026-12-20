-- TeknoGSC build of xensik's gsc-tool as static libraries (x86), for linking into d3d9.dll.
-- Only what the loader needs is built: xsk-utils, zlib and xsk-gsc for IW5 PC/server.
-- The stock gsc-tool project files (xsk-tool.exe, arc engines, tests) are intentionally left out.

workspace "xsk"
    location "build"
    objdir    "%{wks.location}/obj/%{cfg.buildcfg}/%{prj.name}"
    targetdir "%{wks.location}/bin/%{cfg.platform}/%{cfg.buildcfg}"
    targetname "%{prj.name}"
    configurations { "release" }
    platforms { "x86" }
    cppdialect "C++20"
    staticruntime "On"
    warnings "Off"
    characterset "MBCS"

    -- same as upstream gsc-tool release builds
    filter "configurations:release"
        optimize "Full"
        symbols "Off"
        defines { "NDEBUG" }
    filter {}

    filter "platforms:x86"
        architecture "x86"
    filter {}

project "zlib"
    kind "StaticLib"
    language "C"
    files { "deps/zlib/*.h", "deps/zlib/*.c" }
    defines { "ZLIB_DLL" }
    includedirs { "deps/zlib" }

project "xsk-utils"
    kind "StaticLib"
    language "C++"
    files { "src/utils/**.hpp", "src/utils/**.cpp" }
    includedirs { "include", "deps/zlib" }

project "xsk-gsc"
    kind "StaticLib"
    language "C++"
    files {
        "src/gsc/*.hpp", "src/gsc/*.cpp",
        "src/gsc/common/**.hpp", "src/gsc/common/**.cpp",
        "src/gsc/engine/iw5_pc*.cpp",
        "src/arc/common/**.hpp", "src/arc/common/**.cpp",
    }
    includedirs { "include" }
