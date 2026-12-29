pub const BOOL = c_int;
pub const UINT = c_uint;
pub const DWORD = u32;
pub const WORD = u16;
pub const LONG = i32;
pub const WPARAM = usize;
pub const LPARAM = isize;
pub const LRESULT = isize;
pub const ATOM = u16;
pub const HANDLE = *anyopaque;
pub const HWND = *opaque {};
pub const HWND_MESSAGE: HWND = @ptrFromInt(@as(usize, @bitCast(@as(isize, -3))));
pub const HINSTANCE = *opaque {};
pub const HCURSOR = *opaque {};
pub const HICON = *opaque {};
pub const HBRUSH = *opaque {};
pub const HMENU = *opaque {};
pub const HDROP = *opaque {};
pub const HIMC = *opaque {};
pub const HKEY = *opaque {};
pub const HMONITOR = *opaque {};
pub const HRESULT = i32;

pub const WNDPROC = *const fn (HWND, UINT, WPARAM, LPARAM) callconv(.winapi) LRESULT;
pub const HANDLER_ROUTINE = *const fn (DWORD) callconv(.winapi) BOOL;

pub const POINT = extern struct { x: LONG = 0, y: LONG = 0 };
pub const RECT = extern struct { left: LONG = 0, top: LONG = 0, right: LONG = 0, bottom: LONG = 0 };

pub const MSG = extern struct {
    hwnd: ?HWND,
    message: UINT,
    wParam: WPARAM,
    lParam: LPARAM,
    time: DWORD,
    pt: POINT,
    lPrivate: DWORD,
};

pub const WNDCLASSEXW = extern struct {
    cbSize: UINT = @sizeOf(WNDCLASSEXW),
    style: UINT = 0,
    lpfnWndProc: WNDPROC,
    cbClsExtra: c_int = 0,
    cbWndExtra: c_int = 0,
    hInstance: ?HINSTANCE,
    hIcon: ?HICON = null,
    hCursor: ?HCURSOR = null,
    hbrBackground: ?HBRUSH = null,
    lpszMenuName: ?[*:0]const u16 = null,
    lpszClassName: [*:0]const u16,
    hIconSm: ?HICON = null,
};

pub const TRACKMOUSEEVENT = extern struct {
    cbSize: DWORD = @sizeOf(TRACKMOUSEEVENT),
    dwFlags: DWORD,
    hwndTrack: HWND,
    dwHoverTime: DWORD = 0,
};

pub const COMPOSITIONFORM = extern struct {
    dwStyle: DWORD,
    ptCurrentPos: POINT = .{},
    rcArea: RECT = .{},
};

pub const CANDIDATEFORM = extern struct {
    dwIndex: DWORD = 0,
    dwStyle: DWORD,
    ptCurrentPos: POINT = .{},
    rcArea: RECT = .{},
};

pub const SYSTEM_POWER_STATUS = extern struct {
    ACLineStatus: u8,
    BatteryFlag: u8,
    BatteryLifePercent: u8,
    SystemStatusFlag: u8,
    BatteryLifeTime: DWORD,
    BatteryFullLifeTime: DWORD,
};

pub const HIGHCONTRASTW = extern struct {
    cbSize: UINT = @sizeOf(HIGHCONTRASTW),
    dwFlags: DWORD = 0,
    lpszDefaultScheme: ?[*:0]u16 = null,
};

pub const HDC = *opaque {};
pub const BLACK_BRUSH = 4;

pub const PAINTSTRUCT = extern struct {
    hdc: ?HDC,
    fErase: BOOL,
    rcPaint: RECT,
    fRestore: BOOL,
    fIncUpdate: BOOL,
    rgbReserved: [32]u8,
};

pub const SRWLOCK = extern struct { ptr: ?*anyopaque = null };

pub const WM_NULL = 0x0000;
pub const WM_DESTROY = 0x0002;
pub const WM_NCDESTROY = 0x0082;
pub const WM_MOVE = 0x0003;
pub const WM_SIZE = 0x0005;
pub const WM_SETFOCUS = 0x0007;
pub const WM_KILLFOCUS = 0x0008;
pub const WM_PAINT = 0x000F;
pub const WM_CLOSE = 0x0010;
pub const WM_QUERYENDSESSION = 0x0011;
pub const WM_ERASEBKGND = 0x0014;
pub const WM_ENDSESSION = 0x0016;
pub const WM_SETTINGCHANGE = 0x001A;
pub const WM_SETCURSOR = 0x0020;
pub const WM_GETOBJECT = 0x003D;
pub const WM_DISPLAYCHANGE = 0x007E;
pub const WM_THEMECHANGED = 0x031A;
pub const WM_DWMCOLORIZATIONCOLORCHANGED = 0x0320;
pub const WM_KEYDOWN = 0x0100;
pub const WM_KEYUP = 0x0101;
pub const WM_CHAR = 0x0102;
pub const WM_SYSKEYDOWN = 0x0104;
pub const WM_SYSKEYUP = 0x0105;
pub const WM_SYSCHAR = 0x0106;
pub const WM_IME_STARTCOMPOSITION = 0x010D;
pub const WM_IME_ENDCOMPOSITION = 0x010E;
pub const WM_IME_COMPOSITION = 0x010F;
pub const WM_IME_SETCONTEXT = 0x0281;
pub const WM_IME_REQUEST = 0x0288;
pub const WM_MOUSEMOVE = 0x0200;
pub const WM_LBUTTONDOWN = 0x0201;
pub const WM_LBUTTONUP = 0x0202;
pub const WM_RBUTTONDOWN = 0x0204;
pub const WM_RBUTTONUP = 0x0205;
pub const WM_MBUTTONDOWN = 0x0207;
pub const WM_MBUTTONUP = 0x0208;
pub const WM_MOUSEWHEEL = 0x020A;
pub const WM_MOUSEHWHEEL = 0x020E;
pub const WM_COMMAND = 0x0111;
pub const WM_ENTERMENULOOP = 0x0211;
pub const WM_EXITMENULOOP = 0x0212;
pub const WM_CAPTURECHANGED = 0x0215;
pub const WM_POWERBROADCAST = 0x0218;
pub const WM_DROPFILES = 0x0233;
pub const WM_MOUSELEAVE = 0x02A3;
pub const WM_DPICHANGED = 0x02E0;
pub const WM_APP = 0x8000;

pub const PBT_APMPOWERSTATUSCHANGE = 0x000A;
pub const PBT_APMSUSPEND = 0x0004;
pub const PBT_APMRESUMEAUTOMATIC = 0x0012;

pub const CS_VREDRAW = 0x0001;
pub const CS_HREDRAW = 0x0002;
pub const CS_OWNDC = 0x0020;
pub const WS_OVERLAPPEDWINDOW: DWORD = 0x00CF0000;
pub const WS_THICKFRAME: DWORD = 0x00040000;
pub const WS_MAXIMIZEBOX: DWORD = 0x00010000;
pub const CW_USEDEFAULT: c_int = @bitCast(@as(u32, 0x80000000));
pub const SW_SHOWNORMAL = 1;
pub const GWLP_USERDATA = -21;
pub const SWP_NOSIZE = 0x0001;
pub const SWP_NOMOVE = 0x0002;
pub const SWP_NOZORDER = 0x0004;
pub const SWP_NOACTIVATE = 0x0010;
pub const SWP_FRAMECHANGED = 0x0020;
pub const SIZE_RESTORED = 0;
pub const SIZE_MINIMIZED = 1;
pub const SIZE_MAXIMIZED = 2;
pub const WM_SYSCOMMAND = 0x0112;
pub const SC_MINIMIZE = 0xF020;
pub const SC_MAXIMIZE = 0xF030;
pub const SC_CLOSE = 0xF060;
pub const SC_RESTORE = 0xF120;
pub const SM_CXCURSOR = 13;
pub const SM_CYSIZEFRAME = 33;
pub const SM_CXDOUBLECLK = 36;
pub const SM_CXDRAG = 68;
pub const SM_CXPADDEDBORDER = 92;

pub const WM_NCCALCSIZE = 0x0083;
pub const WM_NCHITTEST = 0x0084;
pub const WM_NCMOUSEMOVE = 0x00A0;
pub const WM_NCLBUTTONDOWN = 0x00A1;
pub const WM_NCLBUTTONUP = 0x00A2;
pub const WM_NCLBUTTONDBLCLK = 0x00A3;
pub const WM_NCMOUSELEAVE = 0x02A2;

pub const HTNOWHERE = 0;
pub const HTCLIENT = 1;
pub const HTCAPTION = 2;
pub const HTMINBUTTON = 8;
pub const HTMAXBUTTON = 9;
pub const HTLEFT = 10;
pub const HTRIGHT = 11;
pub const HTTOP = 12;
pub const HTTOPLEFT = 13;
pub const HTTOPRIGHT = 14;
pub const HTBOTTOM = 15;
pub const HTBOTTOMLEFT = 16;
pub const HTBOTTOMRIGHT = 17;
pub const HTBORDER = 18;
pub const HTCLOSE = 20;
pub const TME_LEAVE = 0x00000002;
pub const TME_NONCLIENT = 0x00000010;

pub const NCCALCSIZE_PARAMS = extern struct {
    rgrc: [3]RECT,
    lppos: ?*anyopaque,
};
pub const MK_LBUTTON = 0x0001;
pub const MK_RBUTTON = 0x0002;
pub const MK_MBUTTON = 0x0010;
pub const USER_DEFAULT_SCREEN_DPI = 96;
pub const DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2: isize = -4;

pub const CF_UNICODETEXT = 13;
pub const GMEM_MOVEABLE = 0x0002;

pub const WM_USER = 0x0400;
pub const IDI_APPLICATION = 32512;
pub const NIM_ADD = 0x00000000;
pub const NIM_MODIFY = 0x00000001;
pub const NIM_DELETE = 0x00000002;
pub const NIM_SETVERSION = 0x00000004;
pub const NIF_MESSAGE = 0x00000001;
pub const NIF_ICON = 0x00000002;
pub const NIF_TIP = 0x00000004;
pub const NIF_INFO = 0x00000010;
pub const NIIF_INFO = 0x00000001;
pub const NOTIFYICON_VERSION_4 = 4;
pub const NIN_BALLOONSHOW = WM_USER + 2;
pub const NIN_BALLOONHIDE = WM_USER + 3;
pub const NIN_BALLOONTIMEOUT = WM_USER + 4;
pub const NIN_BALLOONUSERCLICK = WM_USER + 5;

pub const NOTIFYICONDATAW = extern struct {
    cbSize: DWORD = @sizeOf(NOTIFYICONDATAW),
    hWnd: ?HWND = null,
    uID: UINT = 0,
    uFlags: UINT = 0,
    uCallbackMessage: UINT = 0,
    hIcon: ?HICON = null,
    szTip: [128]u16 = @splat(0),
    dwState: DWORD = 0,
    dwStateMask: DWORD = 0,
    szInfo: [256]u16 = @splat(0),
    /// `uTimeout` before Vista; `uVersion` for `NIM_SETVERSION`.
    uVersion: UINT = 0,
    szInfoTitle: [64]u16 = @splat(0),
    dwInfoFlags: DWORD = 0,
    guidItem: GUID = .{ .data1 = 0, .data2 = 0, .data3 = 0, .data4 = @splat(0) },
    hBalloonIcon: ?HICON = null,
};

comptime {
    if (@sizeOf(usize) == 8 and @sizeOf(NOTIFYICONDATAW) != 976) @compileError("NOTIFYICONDATAW does not match the SDK's layout");
}

pub const CFS_FORCE_POSITION = 0x0020;
pub const CFS_EXCLUDE = 0x0080;
pub const IACE_DEFAULT = 0x0010;
/// The key an IME took. Its own virtual key is lost.
pub const VK_PROCESSKEY = 0xE5;
pub const MAPVK_VSC_TO_VK_EX = 3;
pub const ISC_SHOWUICOMPOSITIONWINDOW = 0x80000000;
pub const GCS_COMPSTR = 0x0008;
pub const GCS_COMPATTR = 0x0010;
pub const GCS_CURSORPOS = 0x0080;
pub const GCS_RESULTSTR = 0x0800;
pub const ATTR_INPUT = 0x00;
pub const ATTR_TARGET_CONVERTED = 0x01;
pub const ATTR_CONVERTED = 0x02;
pub const ATTR_TARGET_NOTCONVERTED = 0x03;
pub const NI_COMPOSITIONSTR = 0x0015;
pub const CPS_CANCEL = 0x0004;
pub const IMR_RECONVERTSTRING = 0x0004;
pub const IMR_CONFIRMRECONVERTSTRING = 0x0005;
pub const IMR_QUERYCHARPOSITION = 0x0006;
pub const IMR_DOCUMENTFEED = 0x0007;

/// Lengths are in UTF-16 units and offsets in bytes, those of the
/// composition and its target from the string's start.
pub const RECONVERTSTRING = extern struct {
    dwSize: DWORD,
    dwVersion: DWORD = 0,
    dwStrLen: DWORD,
    dwStrOffset: DWORD,
    dwCompStrLen: DWORD,
    dwCompStrOffset: DWORD,
    dwTargetStrLen: DWORD,
    dwTargetStrOffset: DWORD,
};

/// In screen pixels.
pub const IMECHARPOSITION = extern struct {
    dwSize: DWORD = @sizeOf(IMECHARPOSITION),
    dwCharPos: DWORD,
    pt: POINT = .{},
    cLineHeight: UINT = 0,
    rcDocument: RECT = .{},
};

comptime {
    if (@sizeOf(RECONVERTSTRING) != 32) @compileError("RECONVERTSTRING does not match the SDK's layout");
    if (@sizeOf(IMECHARPOSITION) != 36) @compileError("IMECHARPOSITION does not match the SDK's layout");
}

pub const SPI_GETKEYBOARDSPEED = 0x000A;
pub const SPI_GETKEYBOARDDELAY = 0x0016;
pub const SPI_GETNONCLIENTMETRICS = 0x0029;
pub const SPI_GETHIGHCONTRAST = 0x0042;
pub const SPI_GETWHEELSCROLLLINES = 0x0068;
pub const SPI_GETCLIENTAREAANIMATION = 0x1042;
pub const HCF_HIGHCONTRASTON = 0x00000001;

pub const LOGFONTW = extern struct {
    lfHeight: LONG = 0,
    lfWidth: LONG = 0,
    lfEscapement: LONG = 0,
    lfOrientation: LONG = 0,
    lfWeight: LONG = 0,
    lfItalic: u8 = 0,
    lfUnderline: u8 = 0,
    lfStrikeOut: u8 = 0,
    lfCharSet: u8 = 0,
    lfOutPrecision: u8 = 0,
    lfClipPrecision: u8 = 0,
    lfQuality: u8 = 0,
    lfPitchAndFamily: u8 = 0,
    lfFaceName: [32]u16 = @splat(0),
};

pub const NONCLIENTMETRICSW = extern struct {
    cbSize: UINT = @sizeOf(NONCLIENTMETRICSW),
    iBorderWidth: c_int = 0,
    iScrollWidth: c_int = 0,
    iScrollHeight: c_int = 0,
    iCaptionWidth: c_int = 0,
    iCaptionHeight: c_int = 0,
    lfCaptionFont: LOGFONTW = .{},
    iSmCaptionWidth: c_int = 0,
    iSmCaptionHeight: c_int = 0,
    lfSmCaptionFont: LOGFONTW = .{},
    iMenuWidth: c_int = 0,
    iMenuHeight: c_int = 0,
    lfMenuFont: LOGFONTW = .{},
    lfStatusFont: LOGFONTW = .{},
    lfMessageFont: LOGFONTW = .{},
    iPaddedBorderWidth: c_int = 0,
};

comptime {
    if (@sizeOf(NONCLIENTMETRICSW) != 504) @compileError("NONCLIENTMETRICSW does not match the SDK's layout");
}

pub const CTRL_C_EVENT = 0;
pub const CTRL_BREAK_EVENT = 1;
pub const CTRL_CLOSE_EVENT = 2;
pub const CTRL_LOGOFF_EVENT = 5;
pub const CTRL_SHUTDOWN_EVENT = 6;

pub const WAIT_OBJECT_0 = 0;
pub const WAIT_TIMEOUT = 258;
pub const INFINITE: DWORD = 0xFFFFFFFF;
pub const CREATE_WAITABLE_TIMER_HIGH_RESOLUTION = 0x00000002;
pub const TIMER_ALL_ACCESS = 0x001F0003;

pub const HKEY_CURRENT_USER: HKEY = @ptrFromInt(0x80000001);
pub const RRF_RT_REG_DWORD = 0x00000010;
pub const KEY_QUERY_VALUE = 0x0001;
pub const KEY_NOTIFY = 0x0010;
pub const REG_NOTIFY_CHANGE_LAST_SET = 0x00000004;
/// The notification outlives the thread that asked for it.
pub const REG_NOTIFY_THREAD_AGNOSTIC = 0x10000000;
pub const WT_EXECUTEDEFAULT = 0x00000000;
pub const WAITORTIMERCALLBACK = *const fn (context: ?*anyopaque, timed_out: u8) callconv(.winapi) void;

pub const LOCALE_NAME_MAX_LENGTH = 85;
pub const LOCALE_IREADINGLAYOUT = 0x00000070;
pub const LOCALE_STIMEFORMAT = 0x00001003;
pub const LOCALE_IFIRSTDAYOFWEEK = 0x0000100C;
pub const longest_time_format = 80;
pub const LOCALE_RETURN_NUMBER = 0x20000000;

pub const QS_SENDMESSAGE = 0x0040;
pub const PM_NOREMOVE = 0x0000;
pub const PM_QS_SENDMESSAGE = QS_SENDMESSAGE << 16;

pub const DWMWA_CLOAKED = 14;
pub const DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
pub const DWMWA_SYSTEMBACKDROP_TYPE = 38;
pub const DWMSBT_MAINWINDOW = 2;
pub const DWMSBT_TRANSIENTWINDOW = 3;

/// The SDK packs this to a byte. The fields after `qpcVBlank` are only bytes for `cbSize`.
pub const DWM_TIMING_INFO = extern struct {
    cbSize: u32 = @sizeOf(DWM_TIMING_INFO),
    rateRefresh: [2]u32 = .{ 0, 0 },
    qpcRefreshPeriod: u64 align(1) = 0,
    rateCompose: [2]u32 = .{ 0, 0 },
    qpcVBlank: u64 align(1) = 0,
    unread: [256]u8 = @splat(0),
};

comptime {
    if (@sizeOf(DWM_TIMING_INFO) != 292) @compileError("DWM_TIMING_INFO does not match the SDK's layout");
}

pub const MARGINS = extern struct { left: c_int, right: c_int, top: c_int, bottom: c_int };

pub const GUID = extern struct { data1: u32, data2: u16, data3: u16, data4: [8]u8 };
pub const LUID = extern struct { low_part: u32 = 0, high_part: i32 = 0 };

pub const MONITOR_DEFAULTTONEAREST = 2;

pub const QDC_ONLY_ACTIVE_PATHS = 2;
pub const DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME = 1;
pub const DISPLAYCONFIG_DEVICE_INFO_GET_SDR_WHITE_LEVEL = 11;

pub const DISPLAYCONFIG_PATH_INFO = extern struct {
    source_adapter_id: LUID,
    source_id: u32,
    source_mode_index: u32,
    source_status_flags: u32,
    target_adapter_id: LUID,
    target_id: u32,
    target_mode_index: u32,
    output_technology: u32,
    rotation: u32,
    scaling: u32,
    refresh_rate: [2]u32,
    scan_line_ordering: u32,
    target_available: BOOL,
    target_status_flags: u32,
    flags: u32,
};

pub const DISPLAYCONFIG_MODE_INFO = extern struct {
    info_type: u32,
    id: u32,
    adapter_id: LUID,
    mode: [6]u64,
};

pub const DISPLAYCONFIG_DEVICE_INFO_HEADER = extern struct {
    type: u32,
    size: u32,
    adapter_id: LUID,
    id: u32,
};

pub const DISPLAYCONFIG_SOURCE_DEVICE_NAME = extern struct {
    header: DISPLAYCONFIG_DEVICE_INFO_HEADER,
    view_gdi_device_name: [32]u16 = @splat(0),
};

pub const DISPLAYCONFIG_SDR_WHITE_LEVEL = extern struct {
    header: DISPLAYCONFIG_DEVICE_INFO_HEADER,
    sdr_white_level: u32 = 0,
};

pub const IDC_ARROW = 32512;
pub const IDC_IBEAM = 32513;
pub const IDC_WAIT = 32514;
pub const IDC_CROSS = 32515;
pub const IDC_SIZENWSE = 32642;
pub const IDC_SIZENESW = 32643;
pub const IDC_SIZEWE = 32644;
pub const IDC_SIZENS = 32645;
pub const IDC_SIZEALL = 32646;
pub const IDC_NO = 32648;
pub const IDC_HAND = 32649;
pub const IDC_APPSTARTING = 32650;
pub const IDC_HELP = 32651;

pub extern "user32" fn RegisterClassExW(class: *const WNDCLASSEXW) callconv(.winapi) ATOM;
pub extern "user32" fn CreateWindowExW(ex_style: DWORD, class_name: [*:0]const u16, window_name: [*:0]const u16, style: DWORD, x: c_int, y: c_int, width: c_int, height: c_int, parent: ?HWND, menu: ?HMENU, instance: ?HINSTANCE, param: ?*anyopaque) callconv(.winapi) ?HWND;
pub extern "user32" fn DestroyWindow(hwnd: HWND) callconv(.winapi) BOOL;
pub extern "user32" fn ShowWindow(hwnd: HWND, command: c_int) callconv(.winapi) BOOL;
pub extern "user32" fn DefWindowProcW(hwnd: HWND, message: UINT, wparam: WPARAM, lparam: LPARAM) callconv(.winapi) LRESULT;
pub extern "user32" fn GetMessageW(msg: *MSG, hwnd: ?HWND, filter_min: UINT, filter_max: UINT) callconv(.winapi) BOOL;
pub extern "user32" fn TranslateMessage(msg: *const MSG) callconv(.winapi) BOOL;
pub extern "user32" fn DispatchMessageW(msg: *const MSG) callconv(.winapi) LRESULT;
pub extern "user32" fn PostMessageW(hwnd: HWND, message: UINT, wparam: WPARAM, lparam: LPARAM) callconv(.winapi) BOOL;
pub extern "user32" fn SendMessageW(hwnd: HWND, message: UINT, wparam: WPARAM, lparam: LPARAM) callconv(.winapi) LRESULT;
pub extern "user32" fn PostQuitMessage(exit_code: c_int) callconv(.winapi) void;
pub extern "user32" fn PeekMessageW(msg: *MSG, hwnd: ?HWND, filter_min: UINT, filter_max: UINT, remove: UINT) callconv(.winapi) BOOL;
pub extern "user32" fn MsgWaitForMultipleObjects(count: DWORD, handles: [*]const HANDLE, wait_all: BOOL, milliseconds: DWORD, wake_mask: DWORD) callconv(.winapi) DWORD;
pub extern "user32" fn GetClientRect(hwnd: HWND, rect: *RECT) callconv(.winapi) BOOL;
pub extern "user32" fn SetWindowPos(hwnd: HWND, after: ?HWND, x: c_int, y: c_int, cx: c_int, cy: c_int, flags: UINT) callconv(.winapi) BOOL;
pub extern "user32" fn AdjustWindowRectExForDpi(rect: *RECT, style: DWORD, menu: BOOL, ex_style: DWORD, dpi: UINT) callconv(.winapi) BOOL;
pub extern "user32" fn GetDpiForWindow(hwnd: HWND) callconv(.winapi) UINT;
pub extern "user32" fn SetProcessDpiAwarenessContext(context: isize) callconv(.winapi) BOOL;
pub extern "user32" fn SetWindowLongPtrW(hwnd: HWND, index: c_int, value: isize) callconv(.winapi) isize;
pub extern "user32" fn GetWindowLongPtrW(hwnd: HWND, index: c_int) callconv(.winapi) isize;
pub extern "user32" fn LoadCursorW(instance: ?HINSTANCE, name: usize) callconv(.winapi) ?HCURSOR;
pub extern "user32" fn LoadIconW(instance: ?HINSTANCE, name: usize) callconv(.winapi) ?HICON;
pub extern "user32" fn CreateCursor(instance: ?HINSTANCE, hotspot_x: c_int, hotspot_y: c_int, width: c_int, height: c_int, and_mask: *const anyopaque, xor_mask: *const anyopaque) callconv(.winapi) ?HCURSOR;
pub extern "user32" fn DestroyCursor(cursor: HCURSOR) callconv(.winapi) BOOL;
pub extern "user32" fn SetCursor(cursor: ?HCURSOR) callconv(.winapi) ?HCURSOR;
pub extern "user32" fn TrackMouseEvent(track: *TRACKMOUSEEVENT) callconv(.winapi) BOOL;
pub extern "user32" fn SetCapture(hwnd: HWND) callconv(.winapi) ?HWND;
pub extern "user32" fn ReleaseCapture() callconv(.winapi) BOOL;
pub extern "user32" fn GetKeyState(virtual_key: c_int) callconv(.winapi) i16;
pub extern "user32" fn ScreenToClient(hwnd: HWND, point: *POINT) callconv(.winapi) BOOL;
pub extern "user32" fn GetWindowRect(hwnd: HWND, rect: *RECT) callconv(.winapi) BOOL;
pub extern "user32" fn IsZoomed(hwnd: HWND) callconv(.winapi) BOOL;
pub extern "user32" fn IsIconic(hwnd: HWND) callconv(.winapi) BOOL;
pub extern "user32" fn IsWindowVisible(hwnd: HWND) callconv(.winapi) BOOL;
pub extern "user32" fn GetSystemMetricsForDpi(index: c_int, dpi: UINT) callconv(.winapi) c_int;
pub extern "user32" fn ClientToScreen(hwnd: HWND, point: *POINT) callconv(.winapi) BOOL;
pub extern "user32" fn GetFocus() callconv(.winapi) ?HWND;
pub extern "user32" fn BeginPaint(hwnd: HWND, paint: *PAINTSTRUCT) callconv(.winapi) ?HDC;
pub extern "user32" fn EndPaint(hwnd: HWND, paint: *const PAINTSTRUCT) callconv(.winapi) BOOL;
pub extern "user32" fn FillRect(hdc: HDC, rect: *const RECT, brush: HBRUSH) callconv(.winapi) c_int;
pub extern "gdi32" fn GetStockObject(object: c_int) callconv(.winapi) ?HBRUSH;
pub extern "user32" fn OpenClipboard(owner: ?HWND) callconv(.winapi) BOOL;
pub extern "user32" fn CloseClipboard() callconv(.winapi) BOOL;
pub extern "user32" fn EmptyClipboard() callconv(.winapi) BOOL;
pub extern "user32" fn GetClipboardData(format: UINT) callconv(.winapi) ?HANDLE;
pub extern "user32" fn SetClipboardData(format: UINT, memory: ?HANDLE) callconv(.winapi) ?HANDLE;
pub extern "user32" fn GetDoubleClickTime() callconv(.winapi) UINT;
pub extern "user32" fn GetCaretBlinkTime() callconv(.winapi) UINT;
pub extern "user32" fn SystemParametersInfoForDpi(action: UINT, param: UINT, value: ?*anyopaque, win_ini: UINT, dpi: UINT) callconv(.winapi) BOOL;
pub extern "user32" fn SystemParametersInfoW(action: UINT, param: UINT, value: ?*anyopaque, win_ini: UINT) callconv(.winapi) BOOL;

pub const MF_STRING = 0x0000;
pub const MF_GRAYED = 0x0001;
pub const MF_CHECKED = 0x0008;
pub const MF_POPUP = 0x0010;
pub const MF_BYPOSITION = 0x0400;
pub const MF_SEPARATOR = 0x0800;
pub const TPM_RIGHTBUTTON = 0x0002;
pub const TPM_NONOTIFY = 0x0080;
pub const TPM_RETURNCMD = 0x0100;

pub extern "user32" fn CreateMenu() callconv(.winapi) ?HMENU;
pub extern "user32" fn CreatePopupMenu() callconv(.winapi) ?HMENU;
pub extern "user32" fn DestroyMenu(menu: HMENU) callconv(.winapi) BOOL;
pub extern "user32" fn AppendMenuW(menu: HMENU, flags: UINT, id: usize, item: ?[*:0]const u16) callconv(.winapi) BOOL;
/// With `TPM_RETURNCMD`, the chosen item's id, or 0 when none was.
pub extern "user32" fn TrackPopupMenuEx(menu: HMENU, flags: UINT, x: c_int, y: c_int, hwnd: HWND, params: ?*const anyopaque) callconv(.winapi) BOOL;
pub extern "user32" fn EndMenu() callconv(.winapi) BOOL;
pub extern "user32" fn SetMenu(hwnd: HWND, menu: ?HMENU) callconv(.winapi) BOOL;
pub extern "user32" fn GetMenu(hwnd: HWND) callconv(.winapi) ?HMENU;
pub extern "user32" fn GetMenuItemCount(menu: HMENU) callconv(.winapi) c_int;
pub extern "user32" fn GetMenuItemID(menu: HMENU, position: c_int) callconv(.winapi) UINT;
pub extern "user32" fn GetMenuStringW(menu: HMENU, item: UINT, buffer: [*]u16, max_units: c_int, flags: UINT) callconv(.winapi) c_int;
pub extern "user32" fn GetMenuState(menu: HMENU, item: UINT, flags: UINT) callconv(.winapi) UINT;
pub extern "user32" fn GetSubMenu(menu: HMENU, position: c_int) callconv(.winapi) ?HMENU;

pub extern "kernel32" fn GetModuleHandleW(name: ?[*:0]const u16) callconv(.winapi) ?HINSTANCE;
pub extern "kernel32" fn CreateEventW(attributes: ?*anyopaque, manual_reset: BOOL, initial_state: BOOL, name: ?[*:0]const u16) callconv(.winapi) ?HANDLE;
pub extern "kernel32" fn SetEvent(event: HANDLE) callconv(.winapi) BOOL;
pub extern "kernel32" fn ResetEvent(event: HANDLE) callconv(.winapi) BOOL;
pub extern "kernel32" fn WaitForSingleObject(handle: HANDLE, milliseconds: DWORD) callconv(.winapi) DWORD;
pub extern "kernel32" fn WaitForMultipleObjects(count: DWORD, handles: [*]const HANDLE, wait_all: BOOL, milliseconds: DWORD) callconv(.winapi) DWORD;
pub extern "kernel32" fn CloseHandle(handle: HANDLE) callconv(.winapi) BOOL;
pub extern "kernel32" fn RegisterWaitForSingleObject(wait: *?HANDLE, object: HANDLE, callback: WAITORTIMERCALLBACK, context: ?*anyopaque, milliseconds: DWORD, flags: DWORD) callconv(.winapi) BOOL;
/// Given `INVALID_HANDLE_VALUE`, returns once every callback has finished.
pub extern "kernel32" fn UnregisterWaitEx(wait: HANDLE, completion: ?HANDLE) callconv(.winapi) BOOL;
pub extern "kernel32" fn GetUserDefaultLocaleName(name: [*]u16, capacity: c_int) callconv(.winapi) c_int;
pub extern "kernel32" fn GetLocaleInfoEx(name: ?[*:0]const u16, kind: DWORD, data: ?[*]u16, capacity: c_int) callconv(.winapi) c_int;
pub extern "kernel32" fn CreateWaitableTimerExW(attributes: ?*anyopaque, name: ?[*:0]const u16, flags: DWORD, access: DWORD) callconv(.winapi) ?HANDLE;
pub extern "kernel32" fn SetWaitableTimer(timer: HANDLE, due_time: *const i64, period: LONG, routine: ?*anyopaque, argument: ?*anyopaque, resume_system: BOOL) callconv(.winapi) BOOL;
pub extern "kernel32" fn CancelWaitableTimer(timer: HANDLE) callconv(.winapi) BOOL;
pub extern "kernel32" fn QueryPerformanceCounter(count: *i64) callconv(.winapi) BOOL;
pub extern "kernel32" fn QueryPerformanceFrequency(frequency: *i64) callconv(.winapi) BOOL;
pub extern "kernel32" fn SetConsoleCtrlHandler(handler: ?HANDLER_ROUTINE, add: BOOL) callconv(.winapi) BOOL;
pub extern "kernel32" fn GlobalAlloc(flags: UINT, bytes: usize) callconv(.winapi) ?HANDLE;
pub extern "kernel32" fn GlobalLock(memory: HANDLE) callconv(.winapi) ?*anyopaque;
pub extern "kernel32" fn GlobalUnlock(memory: HANDLE) callconv(.winapi) BOOL;
pub extern "kernel32" fn GlobalFree(memory: HANDLE) callconv(.winapi) ?HANDLE;
pub extern "kernel32" fn GlobalSize(memory: HANDLE) callconv(.winapi) usize;
pub extern "kernel32" fn CreateMemoryResourceNotification(kind: c_int) callconv(.winapi) ?HANDLE;
pub extern "kernel32" fn QueryMemoryResourceNotification(notification: HANDLE, state: *BOOL) callconv(.winapi) BOOL;
pub extern "kernel32" fn GetSystemPowerStatus(status: *SYSTEM_POWER_STATUS) callconv(.winapi) BOOL;
pub extern "kernel32" fn AcquireSRWLockExclusive(lock: *SRWLOCK) callconv(.winapi) void;
pub extern "kernel32" fn ReleaseSRWLockExclusive(lock: *SRWLOCK) callconv(.winapi) void;
pub extern "kernel32" fn AcquireSRWLockShared(lock: *SRWLOCK) callconv(.winapi) void;
pub extern "kernel32" fn ReleaseSRWLockShared(lock: *SRWLOCK) callconv(.winapi) void;
pub extern "kernel32" fn GetProcessTimes(process: HANDLE, creation: *u64, exit: *u64, kernel: *u64, user: *u64) callconv(.winapi) BOOL;
pub extern "kernel32" fn GetCurrentProcess() callconv(.winapi) HANDLE;
pub extern "kernel32" fn CreateFileW(name: [*:0]const u16, access: DWORD, share: DWORD, security: ?*anyopaque, disposition: DWORD, flags: DWORD, template: ?HANDLE) callconv(.winapi) HANDLE;
pub extern "kernel32" fn ReadDirectoryChangesW(directory: HANDLE, buffer: *anyopaque, buffer_bytes: DWORD, watch_subtree: BOOL, filter: DWORD, bytes_returned: ?*DWORD, overlapped: ?*OVERLAPPED, completion: ?*anyopaque) callconv(.winapi) BOOL;
pub extern "kernel32" fn GetOverlappedResult(file: HANDLE, overlapped: *OVERLAPPED, bytes: *DWORD, wait: BOOL) callconv(.winapi) BOOL;
pub extern "kernel32" fn CancelIoEx(file: HANDLE, overlapped: ?*OVERLAPPED) callconv(.winapi) BOOL;

pub extern "shell32" fn DragAcceptFiles(hwnd: HWND, accept: BOOL) callconv(.winapi) void;
pub extern "shell32" fn DragQueryFileW(drop: HDROP, index: UINT, file: ?[*]u16, capacity: UINT) callconv(.winapi) UINT;
pub extern "shell32" fn DragQueryPoint(drop: HDROP, point: *POINT) callconv(.winapi) BOOL;
pub extern "shell32" fn DragFinish(drop: HDROP) callconv(.winapi) void;
pub extern "shell32" fn Shell_NotifyIconW(message: DWORD, data: *const NOTIFYICONDATAW) callconv(.winapi) BOOL;
pub extern "shell32" fn ShellExecuteW(hwnd: ?HWND, operation: ?[*:0]const u16, file: [*:0]const u16, parameters: ?[*:0]const u16, directory: ?[*:0]const u16, show: c_int) callconv(.winapi) ?HINSTANCE;

pub extern "imm32" fn ImmGetContext(hwnd: HWND) callconv(.winapi) ?HIMC;
pub extern "imm32" fn ImmReleaseContext(hwnd: HWND, context: HIMC) callconv(.winapi) BOOL;
pub extern "imm32" fn ImmSetCompositionWindow(context: HIMC, form: *const COMPOSITIONFORM) callconv(.winapi) BOOL;
pub extern "imm32" fn ImmSetCandidateWindow(context: HIMC, form: *const CANDIDATEFORM) callconv(.winapi) BOOL;
pub extern "imm32" fn ImmAssociateContextEx(hwnd: HWND, context: ?HIMC, flags: DWORD) callconv(.winapi) BOOL;
pub extern "imm32" fn ImmGetCompositionStringW(context: HIMC, kind: DWORD, buffer: ?*anyopaque, buffer_bytes: DWORD) callconv(.winapi) LONG;
pub extern "imm32" fn ImmNotifyIME(context: HIMC, action: DWORD, index: DWORD, value: DWORD) callconv(.winapi) BOOL;
pub extern "user32" fn MapVirtualKeyW(code: UINT, map_type: UINT) callconv(.winapi) UINT;

pub extern "user32" fn MonitorFromWindow(hwnd: HWND, flags: DWORD) callconv(.winapi) ?HMONITOR;
pub extern "user32" fn QueryDisplayConfig(flags: u32, path_count: *u32, paths: [*]DISPLAYCONFIG_PATH_INFO, mode_count: *u32, modes: [*]DISPLAYCONFIG_MODE_INFO, topology: ?*u32) callconv(.winapi) LONG;
pub extern "user32" fn DisplayConfigGetDeviceInfo(packet: *DISPLAYCONFIG_DEVICE_INFO_HEADER) callconv(.winapi) LONG;

pub extern "dwmapi" fn DwmExtendFrameIntoClientArea(hwnd: HWND, margins: *const MARGINS) callconv(.winapi) i32;
pub extern "dwmapi" fn DwmGetColorizationColor(colorization: *DWORD, opaque_blend: *BOOL) callconv(.winapi) HRESULT;
pub extern "dwmapi" fn DwmSetWindowAttribute(hwnd: HWND, attribute: DWORD, value: *const anyopaque, size: DWORD) callconv(.winapi) i32;
pub extern "dwmapi" fn DwmGetWindowAttribute(hwnd: HWND, attribute: DWORD, value: *anyopaque, size: DWORD) callconv(.winapi) HRESULT;
/// Since Windows 8.1, `hwnd` must be null.
pub extern "dwmapi" fn DwmGetCompositionTimingInfo(hwnd: ?HWND, info: *DWM_TIMING_INFO) callconv(.winapi) HRESULT;

pub extern "advapi32" fn RegOpenKeyExW(key: HKEY, sub_key: [*:0]const u16, options: DWORD, access: DWORD, opened: *?HKEY) callconv(.winapi) LONG;
pub extern "advapi32" fn RegCloseKey(key: HKEY) callconv(.winapi) LONG;
pub extern "advapi32" fn RegNotifyChangeKeyValue(key: HKEY, watch_subtree: BOOL, filter: DWORD, event: ?HANDLE, asynchronous: BOOL) callconv(.winapi) LONG;
pub extern "advapi32" fn RegGetValueW(key: HKEY, sub_key: [*:0]const u16, value: [*:0]const u16, flags: DWORD, kind: ?*DWORD, data: ?*anyopaque, size: ?*DWORD) callconv(.winapi) LONG;

pub fn loword(value: anytype) u16 {
    return @truncate(@as(usize, @bitCast(value)));
}

pub fn hiword(value: anytype) u16 {
    return @truncate(@as(usize, @bitCast(value)) >> 16);
}

pub fn pointFromLparam(lparam: LPARAM) [2]i16 {
    return .{ @bitCast(loword(lparam)), @bitCast(hiword(lparam)) };
}

pub fn lparamFromPoint(x: i16, y: i16) LPARAM {
    const packed_point: u32 = @as(u32, @as(u16, @bitCast(y))) << 16 | @as(u16, @bitCast(x));
    return @bitCast(@as(usize, packed_point));
}

pub const OVERLAPPED = extern struct {
    Internal: usize = 0,
    InternalHigh: usize = 0,
    Offset: DWORD = 0,
    OffsetHigh: DWORD = 0,
    hEvent: ?HANDLE = null,
};

pub const FILE_NOTIFY_INFORMATION = extern struct {
    NextEntryOffset: DWORD,
    Action: DWORD,
    FileNameLength: DWORD,
    FileName: [1]u16,
};

pub const INVALID_HANDLE_VALUE: HANDLE = @ptrFromInt(~@as(usize, 0));
pub const FILE_LIST_DIRECTORY = 0x0001;
pub const FILE_SHARE_READ = 0x1;
pub const FILE_SHARE_WRITE = 0x2;
pub const FILE_SHARE_DELETE = 0x4;
pub const OPEN_EXISTING = 3;
pub const FILE_FLAG_BACKUP_SEMANTICS = 0x02000000;
pub const FILE_FLAG_OVERLAPPED = 0x40000000;
pub const FILE_NOTIFY_CHANGE_FILE_NAME = 0x01;
pub const FILE_NOTIFY_CHANGE_DIR_NAME = 0x02;
pub const FILE_NOTIFY_CHANGE_SIZE = 0x08;
pub const FILE_NOTIFY_CHANGE_LAST_WRITE = 0x10;
pub const FILE_NOTIFY_CHANGE_CREATION = 0x40;
pub const FILE_ACTION_ADDED = 1;
pub const FILE_ACTION_REMOVED = 2;
pub const FILE_ACTION_MODIFIED = 3;
pub const FILE_ACTION_RENAMED_OLD_NAME = 4;
pub const FILE_ACTION_RENAMED_NEW_NAME = 5;

pub const S_OK: HRESULT = 0;
pub const S_FALSE: HRESULT = 1;
pub const E_NOTIMPL: HRESULT = @bitCast(@as(u32, 0x80004001));
pub const E_NOINTERFACE: HRESULT = @bitCast(@as(u32, 0x80004002));
pub const E_POINTER: HRESULT = @bitCast(@as(u32, 0x80004003));
pub const E_FAIL: HRESULT = @bitCast(@as(u32, 0x80004005));
pub const E_OUTOFMEMORY: HRESULT = @bitCast(@as(u32, 0x8007000E));
pub const E_INVALIDARG: HRESULT = @bitCast(@as(u32, 0x80070057));
pub const RPC_E_CHANGED_MODE: HRESULT = @bitCast(@as(u32, 0x80010106));

pub fn succeeded(result: HRESULT) bool {
    return result >= 0;
}

pub const COINIT_MULTITHREADED = 0x0;
pub const COINIT_APARTMENTTHREADED = 0x2;
pub const CLSCTX_INPROC_SERVER = 0x1;

pub const IID_IUnknown: GUID = .{ .data1 = 0x00000000, .data2 = 0x0000, .data3 = 0x0000, .data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };

pub fn IUnknownMethods(comptime Interface: type) type {
    return extern struct {
        QueryInterface: *const fn (self: *Interface, iid: *const GUID, object: *?*anyopaque) callconv(.winapi) HRESULT,
        AddRef: *const fn (self: *Interface) callconv(.winapi) u32,
        Release: *const fn (self: *Interface) callconv(.winapi) u32,
    };
}

/// OLE allocates it and the receiver frees it.
pub const BSTR = ?[*:0]u16;

pub const VARTYPE = u16;
pub const VT_EMPTY: VARTYPE = 0;
pub const VT_I4: VARTYPE = 3;
pub const VT_R8: VARTYPE = 5;
pub const VT_BSTR: VARTYPE = 8;
pub const VT_BOOL: VARTYPE = 11;
pub const VT_UNKNOWN: VARTYPE = 13;
pub const VARIANT_TRUE: i16 = -1;
pub const VARIANT_FALSE: i16 = 0;

pub const VARIANT = extern struct {
    vt: VARTYPE = VT_EMPTY,
    reserved: [3]u16 = .{ 0, 0, 0 },
    value: extern union {
        int: i32,
        boolean: i16,
        double: f64,
        string: BSTR,
        unknown: ?*anyopaque,
        /// The largest member, which sets the union's size.
        record: [2]?*anyopaque,
    } = .{ .record = .{ null, null } },
};

pub const SAFEARRAY = opaque {};

pub extern "ole32" fn CoInitializeEx(reserved: ?*anyopaque, flags: DWORD) callconv(.winapi) HRESULT;
pub extern "ole32" fn CoUninitialize() callconv(.winapi) void;
pub extern "ole32" fn CoCreateInstance(class: *const GUID, outer: ?*anyopaque, context: DWORD, iid: *const GUID, object: *?*anyopaque) callconv(.winapi) HRESULT;

pub extern "oleaut32" fn SysAllocStringLen(units: ?[*]const u16, len: UINT) callconv(.winapi) BSTR;
pub extern "oleaut32" fn SysFreeString(string: BSTR) callconv(.winapi) void;
pub extern "oleaut32" fn VariantClear(variant: *VARIANT) callconv(.winapi) HRESULT;
pub extern "oleaut32" fn SafeArrayCreateVector(vt: VARTYPE, lower_bound: LONG, count: u32) callconv(.winapi) ?*SAFEARRAY;
pub extern "oleaut32" fn SafeArrayAccessData(array: *SAFEARRAY, data: *?*anyopaque) callconv(.winapi) HRESULT;
pub extern "oleaut32" fn SafeArrayUnaccessData(array: *SAFEARRAY) callconv(.winapi) HRESULT;
pub extern "oleaut32" fn SafeArrayPutElement(array: *SAFEARRAY, indices: *const LONG, element: *anyopaque) callconv(.winapi) HRESULT;
pub extern "oleaut32" fn SafeArrayDestroy(array: *SAFEARRAY) callconv(.winapi) HRESULT;
pub extern "oleaut32" fn SafeArrayGetUBound(array: *SAFEARRAY, dimension: UINT, bound: *LONG) callconv(.winapi) HRESULT;
