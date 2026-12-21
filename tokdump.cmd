@echo off
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars32.bat" >nul 2>&1
cl /nologo /EHsc /std:c++20 /MT /O2 /DNDEBUG /D_CRT_SECURE_NO_WARNINGS /I"C:\Users\evgen\TeknoGSC-ref\third_party\gsc-tool\include" tokdump.cpp /link "C:\Users\evgen\TeknoGSC-ref\third_party\gsc-tool\build\bin\x86\release\xsk-gsc.lib" "C:\Users\evgen\TeknoGSC-ref\third_party\gsc-tool\build\bin\x86\release\xsk-utils.lib" "C:\Users\evgen\TeknoGSC-ref\third_party\gsc-tool\build\bin\x86\release\zlib.lib" kernel32.lib user32.lib /OUT:tokdump.exe
