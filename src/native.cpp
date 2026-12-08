// ZeroSpace Access native bridge: speech (NVDA, SAPI fallback) and the
// keyboard hook for browse mode. Loaded by main.lua through package.loadlib.
//
// The two Lua entry points never touch lua_State, so this DLL does not bind
// to the host's Lua ABI. Lua writes a small packet file and calls command();
// pump() writes the keys captured since the last call to events.txt.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <sapi.h>
#include <string>
#include <deque>
#include <mutex>
#include <fstream>
#include <atomic>
#include <cmath>

static HMODULE self;
static std::wstring base, dllDir;
static std::once_flag initFlag;
static std::mutex lock;
static std::wstring pendingSpeech;
static bool pendingInterrupt=true;
static HANDLE wake;
static HWND gameWindow;
static WNDPROC original;
static std::atomic<bool> browsing{false};
static std::atomic<bool> textEditing{false};
static std::atomic<int> horizontalNavigation{0}; // 0: Left/Right go to the game (text fields), 1: they move between controls, 2: they adjust the control (sliders, selectors)
static std::atomic<ULONGLONG> heartbeat{0};
static std::atomic<bool> scannerActive{false}; // a scanner result is current: Home goes to it
static bool swallowed[256]{};
static std::deque<std::string> input;

static void Log(const std::string& s) {
    std::ofstream f(base+L"native.log",std::ios::app);f<<GetTickCount64()<<" "<<s<<"\n";
}
static bool Foreground() {
    DWORD pid=0;GetWindowThreadProcessId(GetForegroundWindow(),&pid);
    return pid==GetCurrentProcessId();
}
static std::wstring Utf8(const std::string& s) {
    int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s.data(),(int)s.size(),nullptr,0);
    if(n<=0 || n>16000)return {};
    std::wstring text(n,0);MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,s.data(),(int)s.size(),&text[0],n);return text;
}
// Which mod action a key press is, or "" to leave the key to the game.
// F6, F7 and F8 are always the mod's. The rest only while browse mode is on.
static std::string Route(unsigned key,bool shift,bool modified,bool mode,bool editing,int horizontal=0) {
    if(modified)return "";
    if(key==VK_F6)return "toggle";
    if(key==VK_F7)return "read";
    if(key==VK_F8)return "repeat";
    if(!mode)return "";
    if(key==VK_TAB)return shift?"previous":"next";
    if(editing)return ""; // Typing in a text field keeps Enter, the arrows and Home/End.
    if(key==VK_RETURN)return "activate";
    if(key==VK_DOWN)return "next";
    if(key==VK_UP)return "previous";
    if(horizontal==1 && key==VK_RIGHT)return "next";
    if(horizontal==1 && key==VK_LEFT)return "previous";
    if(horizontal==2 && key==VK_RIGHT)return "increase";
    if(horizontal==2 && key==VK_LEFT)return "decrease";
    if(key==VK_HOME)return "first";
    if(key==VK_END)return "last";
    if(key==VK_NEXT)return "nextgroup";
    if(key==VK_PRIOR)return "previousgroup";
    return "";
}
static LRESULT CALLBACK WindowProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l) {
    if(msg==WM_KILLFOCUS) { browsing=false;std::lock_guard<std::mutex> guard(lock);input.push_back("lostfocus"); }
    if(msg==WM_KEYUP && w<256 && swallowed[w]) { swallowed[w]=false;return 0; }
    if(msg==WM_CHAR && w==L'\t' && (browsing || textEditing))return 0;
    if(msg==WM_KEYDOWN && w<256) {
        bool healthy=GetTickCount64()-heartbeat.load()<2000; // Lua stalled: keys stay the game's.
        if(!healthy && browsing.exchange(false)){std::lock_guard<std::mutex> guard(lock);input.push_back("lostfocus");}
        if(w==VK_ESCAPE && browsing && !(l&(1LL<<30))){std::lock_guard<std::mutex> guard(lock);input.push_back("escape");} // Not swallowed: the game goes back.
        // "/" opens and closes the talent window. Not swallowed: the game's own
        // "Open talent tree" binding gets it too, and the mod only steps in
        // when the game did nothing (see the "talents" event in main.lua).
        if(w==VK_OEM_2 && healthy && !textEditing && !(l&(1LL<<30)) &&
           ((GetKeyState(VK_SHIFT)|GetKeyState(VK_CONTROL)|GetKeyState(VK_MENU))&0x8000)==0){std::lock_guard<std::mutex> guard(lock);if(input.size()<16)input.push_back("talents");}
        // The in-game scanner, while browse mode is off: Ctrl+Page Up/Down
        // change category, Page Up/Down move through what it found.
        // Home, once the scanner has a result: the camera and the mouse go to it.
        if(healthy && !browsing && !textEditing && scannerActive && w==VK_HOME &&
           ((GetKeyState(VK_SHIFT)|GetKeyState(VK_CONTROL)|GetKeyState(VK_MENU))&0x8000)==0) {
            if(!(l&(1LL<<30))){std::lock_guard<std::mutex> guard(lock);if(input.size()<16)input.push_back("scanfocus");}
            swallowed[w]=true;return 0;
        }
        if(healthy && !browsing && !textEditing && (w==VK_PRIOR || w==VK_NEXT)) {
            bool ctrl=(GetKeyState(VK_CONTROL)&0x8000)!=0;
            bool other=((GetKeyState(VK_SHIFT)|GetKeyState(VK_MENU))&0x8000)!=0;
            if(!other) {
                std::string scan=ctrl?(w==VK_NEXT?"scancategorynext":"scancategoryprevious"):(w==VK_NEXT?"scannext":"scanprevious");
                {std::lock_guard<std::mutex> guard(lock);if(input.size()<16)input.push_back(scan);}
                swallowed[w]=true;return 0;
            }
        }
        std::string action=healthy?Route((unsigned)w,(GetKeyState(VK_SHIFT)&0x8000)!=0,
            ((GetKeyState(VK_CONTROL)|GetKeyState(VK_MENU))&0x8000)!=0,browsing,textEditing,horizontalNavigation):"";
        if(!action.empty()) {
            bool repeat=(l&(1LL<<30))!=0;
            if(!repeat || action=="next" || action=="previous" || action=="increase" || action=="decrease") {
                std::lock_guard<std::mutex> guard(lock);if(input.size()<16)input.push_back(action);
            }
            swallowed[w]=true;return 0;
        }
    }
    return CallWindowProcW(original,hwnd,msg,w,l);
}
static BOOL CALLBACK FindWindow(HWND hwnd,LPARAM) {
    DWORD pid=0;DWORD thread=GetWindowThreadProcessId(hwnd,&pid);wchar_t cls[128]{};GetClassNameW(hwnd,cls,128);
    if(pid==GetCurrentProcessId() && thread==GetCurrentThreadId() && IsWindowVisible(hwnd) && wcscmp(cls,L"UnrealWindow")==0) {
        auto old=(WNDPROC)SetWindowLongPtrW(hwnd,GWLP_WNDPROC,(LONG_PTR)WindowProc);
        if(old){original=old;gameWindow=hwnd;Log("Game window input hook installed");return FALSE;}
    }
    return TRUE;
}
static DWORD WINAPI SpeechWorker(void*) {
    CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    HMODULE nvda=LoadLibraryW((dllDir+L"nvdaControllerClient.dll").c_str());
    using Speak=long(WINAPI*)(const wchar_t*);using Void=long(WINAPI*)();
    auto speak=nvda?(Speak)GetProcAddress(nvda,"nvdaController_speakText"):nullptr;
    auto cancel=nvda?(Void)GetProcAddress(nvda,"nvdaController_cancelSpeech"):nullptr;
    auto running=nvda?(Void)GetProcAddress(nvda,"nvdaController_testIfRunning"):nullptr;
    ISpVoice* voice=nullptr;
    CoCreateInstance(CLSID_SpVoice,nullptr,CLSCTX_ALL,IID_ISpVoice,(void**)&voice);
    Log(speak?"NVDA controller client loaded":"NVDA controller client could not load; SAPI only");
    for(;;) {
        WaitForSingleObject(wake,INFINITE);std::wstring text;bool interrupt;
        {std::lock_guard<std::mutex> guard(lock);text.swap(pendingSpeech);interrupt=pendingInterrupt;pendingInterrupt=true;}
        if(text.empty() || !Foreground())continue;
        bool nvdaUp=speak && (!running || running()==0);
        if(nvdaUp) {if(interrupt && cancel)cancel();if(speak(text.c_str())==0)continue;}
        if(voice)voice->Speak(text.c_str(),SPF_ASYNC|SPF_IS_NOT_XML|(interrupt?SPF_PURGEBEFORESPEAK:0),nullptr);
    }
}
// Presses a control with a real mouse click at its centre, in screen pixels.
// Only while the game is the foreground window and the point is inside its
// client area; the release is queued on a timer so the game thread never sleeps.
static bool mouseDown=false;
static bool Click(double x,double y) {
    if(mouseDown || !std::isfinite(x) || !std::isfinite(y) || !gameWindow || !Foreground())return false;
    RECT r{};GetClientRect(gameWindow,&r);POINT a{r.left,r.top},b{r.right,r.bottom};ClientToScreen(gameWindow,&a);ClientToScreen(gameWindow,&b);
    if(x<a.x || x>=b.x || y<a.y || y>=b.y){Log("Click rejected: outside the game client area");return false;}
    if(!SetCursorPos((int)std::lround(x),(int)std::lround(y)))return false;
    INPUT down{};down.type=INPUT_MOUSE;down.mi.dwFlags=MOUSEEVENTF_LEFTDOWN;
    if(SendInput(1,&down,sizeof(down))!=1)return false;
    mouseDown=true;
    if(!SetTimer(gameWindow,0x5A5341,50,[](HWND hwnd,UINT,UINT_PTR id,DWORD){
        KillTimer(hwnd,id);INPUT up{};up.type=INPUT_MOUSE;up.mi.dwFlags=MOUSEEVENTF_LEFTUP;
        SendInput(1,&up,sizeof(up));mouseDown=false;
    })) {INPUT up{};up.type=INPUT_MOUSE;up.mi.dwFlags=MOUSEEVENTF_LEFTUP;SendInput(1,&up,sizeof(up));mouseDown=false;}
    return true;
}
static void Init() {
    std::call_once(initFlag,[] {
        wchar_t path[32768]{};GetModuleFileNameW(self,path,32768);dllDir=path;dllDir=dllDir.substr(0,dllDir.find_last_of(L"\\/")+1);
        wchar_t local[32768]{};GetEnvironmentVariableW(L"LOCALAPPDATA",local,32768);base=std::wstring(local)+L"\\ZeroSpace Access\\";
        CreateDirectoryW(base.c_str(),nullptr);
        HMODULE pinned;GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_PIN,(LPCWSTR)&Init,&pinned);
        wake=CreateEventW(nullptr,FALSE,FALSE,nullptr);
        if(wake){HANDLE thread=CreateThread(nullptr,0,SpeechWorker,nullptr,0,nullptr);if(thread)CloseHandle(thread);}
        Log("ZeroSpace Access bridge 0.1 loaded inside process "+std::to_string(GetCurrentProcessId()));
    });
}
// Called every Lua tick on the game thread: hooks the window once it exists
// and hands the queued key actions to Lua.
// The first line of events.txt says whether this call came in on the game
// window's thread. Lua skips the whole tick otherwise, since widget calls from
// any other thread race the game. Key actions are only handed out on the game
// thread; an off-thread call leaves them queued.
extern "C" __declspec(dllexport) int luaopen_zsa_pump(void*) {
    Init();heartbeat=GetTickCount64();
    if(!gameWindow || !IsWindow(gameWindow)){gameWindow=nullptr;EnumWindows(FindWindow,0);}
    bool onGameThread=gameWindow && GetWindowThreadProcessId(gameWindow,nullptr)==GetCurrentThreadId();
    std::ofstream f(base+L"events.txt",std::ios::trunc);
    if(!onGameThread){f<<"thread off\n";return 0;}
    std::deque<std::string> events;
    {std::lock_guard<std::mutex> guard(lock);events.swap(input);}
    f<<"thread ok\n";for(auto& e:events)f<<e<<"\n";
    return 0;
}
// Packet file: first line is the kind, the rest is the payload.
//   speak <text>          interrupt current speech and say text
//   queue <text>          say text after current speech
//   mode <browsing> <editing> <leftright> [scanner]   leftright: 0 game, 1 move between controls, 2 adjust the control; scanner: 1 when Home goes to the scanner's result
//   cursor <x> <y> <width> <height>   move the mouse to x,y of a viewport width by height (scaled to the game window's client area)
extern "C" __declspec(dllexport) int luaopen_zsa_command(void*) {
    Init();std::ifstream f(base+L"packet.txt",std::ios::binary);std::string kind;std::getline(f,kind);
    if(kind=="speak" || kind=="queue") {
        std::string text((std::istreambuf_iterator<char>(f)),{});
        if(text.size()>32000)return 0;
        {std::lock_guard<std::mutex> guard(lock);
         if(kind=="queue" && !pendingSpeech.empty())pendingSpeech+=L". ";else pendingSpeech.clear();
         pendingSpeech+=Utf8(text);pendingInterrupt=kind=="speak";}
        if(wake)SetEvent(wake);
    } else if(kind=="mode") {int enabled=0,editing=0,horizontal=0,scanner=0;f>>enabled;f>>editing;f>>horizontal;if(!(f>>scanner))scanner=0;browsing=enabled==1;textEditing=editing==1;horizontalNavigation=horizontal;scannerActive=scanner==1;}
    else if(kind=="cursor") {
        double x=0,y=0,vw=0,vh=0;bool ok=false;
        if((f>>x>>y>>vw>>vh) && std::isfinite(x) && std::isfinite(y) && vw>0 && vh>0 && gameWindow && Foreground()) {
            RECT r{};GetClientRect(gameWindow,&r);
            double cw=r.right-r.left,ch=r.bottom-r.top;
            // Kept inside the window, so the mouse never leaves the game.
            x=std::fmin(std::fmax(x*cw/vw,0.0),cw-1);y=std::fmin(std::fmax(y*ch/vh,0.0),ch-1);
            POINT p{(LONG)std::lround(x),(LONG)std::lround(y)};
            ok=ClientToScreen(gameWindow,&p) && SetCursorPos(p.x,p.y);
        }
        Log(ok?"Mouse moved":"Mouse move rejected");
    }
    else if(kind=="click") {
        double x=0,y=0;bool ok=(bool)(f>>x>>y) && Click(x,y);
        std::ofstream result(base+L"action.txt",std::ios::trunc);result<<(ok?"sent":(Foreground()?"rejected":"background"));
        Log(ok?"Mouse click sent":"Mouse click rejected");
    }
    return 0;
}
BOOL WINAPI DllMain(HINSTANCE module,DWORD reason,void*) {if(reason==DLL_PROCESS_ATTACH){self=module;DisableThreadLibraryCalls(module);}return TRUE;}

#ifdef ACCESS_TEST
#include <cassert>
#include <cstdio>
int wmain() {
    assert(Route(VK_TAB,false,false,true,false)=="next");
    assert(Route(VK_TAB,true,false,true,false)=="previous");
    assert(Route(VK_TAB,false,false,true,true)=="next");
    assert(Route(VK_DOWN,false,false,true,false)=="next");
    assert(Route(VK_UP,false,false,true,false)=="previous");
    assert(Route(VK_DOWN,false,false,true,true).empty());
    assert(Route(VK_RIGHT,false,false,true,false).empty());
    assert(Route(VK_RIGHT,false,false,true,false,1)=="next");
    assert(Route(VK_LEFT,false,false,true,false,1)=="previous");
    assert(Route(VK_RIGHT,false,false,true,false,2)=="increase");
    assert(Route(VK_LEFT,false,false,true,false,2)=="decrease");
    assert(Route(VK_LEFT,false,false,true,true,1).empty());
    assert(Route(VK_HOME,false,false,true,false)=="first");
    assert(Route(VK_END,false,false,true,false)=="last");
    assert(Route(VK_NEXT,false,false,true,false)=="nextgroup");
    assert(Route(VK_PRIOR,false,false,true,false)=="previousgroup");
    assert(Route(VK_NEXT,false,false,true,true).empty());
    assert(Route(VK_NEXT,false,false,false,false).empty());
    assert(Route(VK_RETURN,false,false,true,false)=="activate");
    assert(Route(VK_RETURN,false,false,true,true).empty());
    assert(Route(VK_RETURN,false,false,false,false).empty());
    assert(Route(VK_TAB,false,false,false,false).empty());
    assert(Route(VK_F6,false,false,false,false)=="toggle");
    assert(Route(VK_F7,false,false,false,false)=="read");
    assert(Route(VK_F8,false,false,false,false)=="repeat");
    assert(Route(VK_F7,false,true,false,false).empty());
    assert(Route('A',false,false,true,false).empty());
    assert(Utf8("caf\xc3\xa9")==L"café");
    assert(Utf8("\xff").empty());
    puts("29 native routing checks passed; no game or speech started.");
}
#endif
