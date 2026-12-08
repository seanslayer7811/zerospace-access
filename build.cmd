@echo off
rem Builds build\ZeroSpaceAccess.dll (speech and key bridge) and runs its self-tests.
setlocal
rem vcvars looks for vswhere.exe on the PATH; the installer folder isn't always there.
set "PATH=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer;%PATH%"
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
cd /d "%~dp0"
if not exist build mkdir build
cl /nologo /std:c++17 /utf-8 /EHsc /O2 /MT /W4 /DUNICODE /D_UNICODE /LD src\native.cpp /Fobuild\native.obj /Febuild\ZeroSpaceAccess.dll /link user32.lib ole32.lib /IMPLIB:build\ZeroSpaceAccess.lib >build\compile.log 2>&1
if errorlevel 1 (type build\compile.log & exit /b 1)
cl /nologo /std:c++17 /utf-8 /EHsc /O2 /MT /W4 /DUNICODE /D_UNICODE /DACCESS_TEST src\native.cpp /Fobuild\test.obj /Febuild\native-tests.exe /link user32.lib ole32.lib >build\test-compile.log 2>&1
if errorlevel 1 (type build\test-compile.log & exit /b 1)
build\native-tests.exe
exit /b %errorlevel%
