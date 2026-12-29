"""ctypes helpers for the Windows parts Qt does not cover.

Every function is safe to call off Windows (tests, a Linux dev box): it
does nothing and returns a neutral answer.
"""

from __future__ import annotations

import ctypes
import sys
import time

GWL_EXSTYLE = -20
WS_EX_TOPMOST = 0x00000008
WS_EX_TOOLWINDOW = 0x00000080
WS_EX_NOACTIVATE = 0x08000000
WS_EX_TRANSPARENT = 0x00000020
WS_EX_LAYERED = 0x00080000

SWP_NOSIZE, SWP_NOMOVE, SWP_NOACTIVATE, SWP_FRAMECHANGED = 0x0001, 0x0002, 0x0010, 0x0020
HWND_TOPMOST = -1
SW_RESTORE = 9

# SHQueryUserNotificationState results.
QUNS_NOT_PRESENT = 1
QUNS_BUSY = 2                      # a fullscreen app (not D3D) is in front
QUNS_RUNNING_D3D_FULL_SCREEN = 3   # a fullscreen game
QUNS_PRESENTATION_MODE = 4
QUNS_ACCEPTS_NOTIFICATIONS = 5
QUNS_QUIET_TIME = 6
QUNS_APP = 7

FULLSCREEN_STATES = {QUNS_BUSY, QUNS_RUNNING_D3D_FULL_SCREEN, QUNS_PRESENTATION_MODE}

ON_WINDOWS = sys.platform == "win32"

if ON_WINDOWS:
    import ctypes
    from ctypes import wintypes

    _user32 = ctypes.WinDLL("user32", use_last_error=True)
    _shell32 = ctypes.WinDLL("shell32")
    # GetWindowLongPtrW only exists in 64-bit user32; 32-bit has GetWindowLongW.
    _get_long = getattr(_user32, "GetWindowLongPtrW", _user32.GetWindowLongW)
    _set_long = getattr(_user32, "SetWindowLongPtrW", _user32.SetWindowLongW)
    _get_long.restype = ctypes.c_ssize_t
    _get_long.argtypes = [wintypes.HWND, ctypes.c_int]
    _set_long.restype = ctypes.c_ssize_t
    _set_long.argtypes = [wintypes.HWND, ctypes.c_int, ctypes.c_ssize_t]
    _user32.SetWindowPos.argtypes = [wintypes.HWND, wintypes.HWND, ctypes.c_int, ctypes.c_int,
                                     ctypes.c_int, ctypes.c_int, ctypes.c_uint]
    _user32.GetForegroundWindow.restype = wintypes.HWND
    _user32.IsWindow.argtypes = [wintypes.HWND]
    _user32.IsWindow.restype = wintypes.BOOL
    _user32.SetForegroundWindow.argtypes = [wintypes.HWND]
    _user32.SetForegroundWindow.restype = wintypes.BOOL
    _user32.ShowWindow.argtypes = [wintypes.HWND, ctypes.c_int]
    _user32.ShowWindow.restype = wintypes.BOOL
    _user32.GetTopWindow.restype = wintypes.HWND
    _user32.GetTopWindow.argtypes = [wintypes.HWND]
    _user32.GetWindow.restype = wintypes.HWND
    _user32.GetWindow.argtypes = [wintypes.HWND, ctypes.c_uint]
    _user32.IsWindowVisible.argtypes = [wintypes.HWND]
    _user32.IsIconic.argtypes = [wintypes.HWND]
    _user32.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
    _user32.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
    _user32.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
    _user32.MonitorFromWindow.restype = wintypes.HANDLE
    _user32.MonitorFromWindow.argtypes = [wintypes.HWND, wintypes.DWORD]
    _user32.GetMonitorInfoW.argtypes = [wintypes.HANDLE, ctypes.c_void_p]
    _user32.GetDpiForWindow.argtypes = [wintypes.HWND]


def set_no_activate(hwnd: int, on: bool = True) -> None:
    """WS_EX_NOACTIVATE (+ TOOLWINDOW, TOPMOST): the window takes clicks but
    never the keyboard, so a card appearing while you type in the terminal
    does not eat keystrokes. Qt's WindowDoesNotAcceptFocus alone still
    activates on some re-shows and resizes (WINDOWS.md section 3)."""
    if not ON_WINDOWS or not hwnd:
        return
    style = _get_long(hwnd, GWL_EXSTYLE)
    want = style | WS_EX_TOOLWINDOW | WS_EX_TOPMOST
    want = want | WS_EX_NOACTIVATE if on else want & ~WS_EX_NOACTIVATE
    if want != style:
        _set_long(hwnd, GWL_EXSTYLE, want)
        _user32.SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0,
                             SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED)


def click_through_style(style: int, on: bool) -> int:
    """The extended style with WS_EX_TRANSPARENT set or cleared. Only on a
    layered window (Qt's translucent windows are): there it makes every
    click fall through to the window below; WS_EX_LAYERED itself is never
    touched, as adding it without alpha would make the window invisible."""
    if not style & WS_EX_LAYERED:
        return style
    return style | WS_EX_TRANSPARENT if on else style & ~WS_EX_TRANSPARENT


def set_click_through(hwnd: int, on: bool) -> bool:
    """Let clicks pass through the window (the stepped-aside line over a
    browser's tabs), or take them again. Returns whether it now is."""
    if not ON_WINDOWS or not hwnd:
        return False
    style = _get_long(hwnd, GWL_EXSTYLE)
    want = click_through_style(style, on)
    if want != style:
        _set_long(hwnd, GWL_EXSTYLE, want)
    return bool(want & WS_EX_TRANSPARENT)


def keep_topmost(hwnd: int) -> None:
    """Re-assert topmost without activating: another topmost window (a
    screenshot tool, Teams) can land above us."""
    if ON_WINDOWS and hwnd:
        _user32.SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE)


def foreground_window() -> int:
    return int(_user32.GetForegroundWindow() or 0) if ON_WINDOWS else 0


def is_window(hwnd: int) -> bool:
    return bool(ON_WINDOWS and hwnd and _user32.IsWindow(hwnd))


def set_foreground(hwnd: int) -> bool:
    """Restore and activate a live window; report whether it became foreground."""
    if not is_window(hwnd):
        return False
    if _user32.IsIconic(hwnd):
        _user32.ShowWindow(hwnd, SW_RESTORE)
    _user32.SetForegroundWindow(hwnd)
    deadline = time.monotonic() + 0.3
    while foreground_window() != hwnd and time.monotonic() < deadline:
        time.sleep(0.02)
    return foreground_window() == hwnd


def notification_state() -> int:
    """SHQueryUserNotificationState, or QUNS_ACCEPTS_NOTIFICATIONS when it
    cannot be read."""
    if not ON_WINDOWS:
        return QUNS_ACCEPTS_NOTIFICATIONS
    state = ctypes.c_int(0)
    try:
        if _shell32.SHQueryUserNotificationState(ctypes.byref(state)) != 0:
            return QUNS_ACCEPTS_NOTIFICATIONS
    except (AttributeError, OSError):
        return QUNS_ACCEPTS_NOTIFICATIONS
    return state.value


def fullscreen_in_front() -> bool:
    """A game, a fullscreen video or a presentation is in front: hide the idle
    pill (WINDOWS.md, Fullscreen). Cards that need an answer still show."""
    return notification_state() in FULLSCREEN_STATES


# --- the window under the notch (stepping aside) ---------------------------------------

#: The desktop and the taskbar: showing under the notch is not a window in
#: the way, so the notch stays as it is.
SHELL_CLASSES = frozenset({"Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd"})
GW_HWNDNEXT = 2
DWMWA_EXTENDED_FRAME_BOUNDS = 9
DWMWA_CLOAKED = 14
MONITOR_DEFAULTTONEAREST = 2


def under_notch(windows, zone) -> bool:
    """Whether a real window sits under the notch. `windows` are (class name,
    extended style, (x, y, w, h)) in z-order, top first; the first one that
    overlaps `zone` decides. Tool windows and click-through overlays are
    looked past (they are not what the user is reaching for); the desktop
    or the taskbar means nothing is in the way."""
    from . import notchgeom as geom
    for cls, ex, rect in windows:
        if not geom.overlaps(rect, zone):
            continue
        if cls in SHELL_CLASSES:
            return False
        if ex & (WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT):
            continue
        return True
    return False


def _rect_of(hwnd) -> tuple[int, int, int, int]:
    """The visible frame (without the invisible resize border Windows 10
    and 11 add), falling back to GetWindowRect."""
    r = wintypes.RECT()
    try:
        if ctypes.windll.dwmapi.DwmGetWindowAttribute(wintypes.HWND(hwnd), DWMWA_EXTENDED_FRAME_BOUNDS,
                                                      ctypes.byref(r), ctypes.sizeof(r)) != 0:
            raise OSError
    except (AttributeError, OSError):
        _user32.GetWindowRect(hwnd, ctypes.byref(r))
    return (r.left, r.top, r.right - r.left, r.bottom - r.top)


def _cloaked(hwnd) -> bool:
    """A hidden UWP window or one on another virtual desktop: visible to
    IsWindowVisible, but not on screen."""
    v = ctypes.c_int(0)
    try:
        ctypes.windll.dwmapi.DwmGetWindowAttribute(wintypes.HWND(hwnd), DWMWA_CLOAKED,
                                                   ctypes.byref(v), ctypes.sizeof(v))
    except (AttributeError, OSError):
        return False
    return v.value != 0


def _z_order(own_pid: int, limit: int = 1000):
    """Visible, unminimized, uncloaked top-level windows of other processes,
    top of the z-order first, as under_notch() takes them."""
    pid = wintypes.DWORD()
    name = ctypes.create_unicode_buffer(64)
    h = _user32.GetTopWindow(None)
    for _ in range(limit):
        if not h:
            return
        if _user32.IsWindowVisible(h) and not _user32.IsIconic(h):
            _user32.GetWindowThreadProcessId(h, ctypes.byref(pid))
            if pid.value != own_pid and not _cloaked(h):
                _user32.GetClassNameW(h, name, 64)
                yield name.value, int(_get_long(h, GWL_EXSTYLE)), _rect_of(h)
        h = _user32.GetWindow(h, GW_HWNDNEXT)


def _monitor_of(hwnd):
    """The physical rect and scale (DPI / 96) of the monitor `hwnd` is on."""

    class MONITORINFO(ctypes.Structure):
        _fields_ = [("cbSize", wintypes.DWORD), ("rcMonitor", wintypes.RECT),
                    ("rcWork", wintypes.RECT), ("dwFlags", wintypes.DWORD)]

    mon = _user32.MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST)
    info = MONITORINFO()
    info.cbSize = ctypes.sizeof(info)
    if not mon or not _user32.GetMonitorInfoW(mon, ctypes.byref(info)):
        return None
    try:
        dpi = int(_user32.GetDpiForWindow(hwnd)) or 96
    except (AttributeError, OSError):
        dpi = 96
    r = info.rcMonitor
    return (r.left, r.top, r.right - r.left, r.bottom - r.top), dpi / 96.0


def window_under_notch(own_hwnd: int) -> bool:
    """A window of another app overlaps the top centre of the notch's
    monitor (a maximized browser's tab strip), so the idle pill should step
    aside. Not only the foreground window: a maximized browser behind a
    terminal on another monitor counts too. False off Windows or on error."""
    if not ON_WINDOWS or not own_hwnd:
        return False
    try:
        import os
        from . import notchgeom as geom
        m = _monitor_of(own_hwnd)
        if m is None:
            return False
        return under_notch(_z_order(os.getpid()), geom.under_zone_px(*m))
    except (AttributeError, OSError, ValueError):
        return False


def system_uses_light_theme() -> bool:
    """The taskbar's theme, for picking the tray icon: light taskbar wants
    the dark mark. Defaults to dark (the Windows 11 default)."""
    if not ON_WINDOWS:
        return False
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER,
                            r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize") as k:
            value, _ = winreg.QueryValueEx(k, "SystemUsesLightTheme")
            return bool(value)
    except OSError:
        return False


def set_app_user_model_id(aumid: str) -> None:
    """Toasts and the taskbar group under this id; it must match the Start
    Menu shortcut the installer writes."""
    if not ON_WINDOWS:
        return
    try:
        _shell32.SetCurrentProcessExplicitAppUserModelID(ctypes.c_wchar_p(aumid))
    except (AttributeError, OSError):
        pass


WDA_NONE = 0x0
WDA_EXCLUDEFROMCAPTURE = 0x11


def exclude_from_capture(hwnd: int, on: bool) -> bool:
    """Keep a window out of screen shares, recordings and screenshots (the
    Mac's sharingType = .none). Windows 10 2004 and later; returns False
    where it is not available, and the window then simply shows in them."""
    if sys.platform != "win32" or not hwnd:
        return False
    try:
        user32 = ctypes.windll.user32
        user32.SetWindowDisplayAffinity.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
        return bool(user32.SetWindowDisplayAffinity(ctypes.c_void_p(hwnd), WDA_EXCLUDEFROMCAPTURE if on else WDA_NONE))
    except (AttributeError, OSError):
        return False
