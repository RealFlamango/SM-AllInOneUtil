@echo off
setlocal
set "VCVARS=C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
if not exist "%VCVARS%" set "VCVARS=C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat"
call "%VCVARS%" >nul
set "OUT=%~dp0..\Bin"
set "WORK=%TEMP%\AllInOneUtil-build"
if not exist "%OUT%" mkdir "%OUT%"
if not exist "%WORK%" mkdir "%WORK%"
pushd "%WORK%"
cl /nologo /LD /O2 /MD /I "%~dp0MinHook\include" "%~dp0src\Main.cpp" "%~dp0src\Core.cpp" "%~dp0src\MiddleClick.cpp" "%~dp0src\PaintBridge.cpp" "%~dp0src\Input.cpp" "%~dp0src\Keybinds.cpp" "%~dp0MinHook\src\buffer.c" "%~dp0MinHook\src\hook.c" "%~dp0MinHook\src\trampoline.c" "%~dp0MinHook\src\hde\hde64.c" /link user32.lib shell32.lib ole32.lib /OUT:"%OUT%\AllInOneUtil.dll"
popd
rmdir /s /q "%WORK%"
