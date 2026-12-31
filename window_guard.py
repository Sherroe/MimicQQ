"""Keep QQ reachable even if the bridge is stopped by closing its console."""
import ctypes as C
from ctypes import wintypes as W
import json
import os
from pathlib import Path
import sys
import threading
from bridge import APP_NAME, RESTORE_TOOL, Worker

user = C.WinDLL("user32", use_last_error=True)
HOTKEY = 1
PARK_HEIGHT = 3200
WM_HOTKEY = 0x0312
MOD_CTRL_ALT_NOREPEAT = 0x4003
SW_SHOWNOACTIVATE, SW_MAXIMIZE, SW_SHOWMINNOACTIVE = 4, 3, 7
SWP_NOSIZE, SWP_NOZORDER, SWP_NOACTIVATE = 1, 4, 16
STATE = Path(os.environ["LOCALAPPDATA"]) / APP_NAME / "window.json"


class Placement(C.Structure):
    _fields_ = [("length", W.UINT), ("flags", W.UINT), ("show", W.UINT),
                ("minimum", W.POINT), ("maximum", W.POINT), ("normal", W.RECT)]

    def __init__(self):
        super().__init__()
        self.length = C.sizeof(self)


class MonitorInfo(C.Structure):
    _fields_ = [("size", W.DWORD), ("screen", W.RECT), ("work", W.RECT), ("flags", W.DWORD)]


def api(name, result, *args):
    fn = getattr(user, name)
    fn.argtypes, fn.restype = args, result
    return fn


get_place = api("GetWindowPlacement", W.BOOL, W.HWND, C.POINTER(Placement))
set_place = api("SetWindowPlacement", W.BOOL, W.HWND, C.POINTER(Placement))
move = api("SetWindowPos", W.BOOL, W.HWND, W.HWND, C.c_int, C.c_int, C.c_int, C.c_int, W.UINT)
owner = api("GetWindowThreadProcessId", W.DWORD, W.HWND, C.POINTER(W.DWORD))
caption = api("GetWindowTextW", C.c_int, W.HWND, W.LPWSTR, C.c_int)
monitor = api("MonitorFromWindow", W.HANDLE, W.HWND, W.DWORD)
monitor_at = api("MonitorFromPoint", W.HANDLE, W.POINT, W.DWORD)
get_monitor_info = api("GetMonitorInfoW", W.BOOL, W.HANDLE, C.POINTER(MonitorInfo))
minimized = api("IsIconic", W.BOOL, W.HWND)
visible = api("IsWindowVisible", W.BOOL, W.HWND)
activate = api("SetForegroundWindow", W.BOOL, W.HWND)
foreground = api("GetForegroundWindow", W.HWND)
register = api("RegisterHotKey", W.BOOL, W.HWND, C.c_int, W.UINT, W.UINT)
unregister = api("UnregisterHotKey", W.BOOL, W.HWND, C.c_int)
peek = api("PeekMessageW", W.BOOL, C.POINTER(W.MSG), W.HWND, W.UINT, W.UINT, W.UINT)
get_rect = api("GetWindowRect", W.BOOL, W.HWND, C.POINTER(W.RECT))
monitor_callback = C.WINFUNCTYPE(W.BOOL, W.HANDLE, W.HDC, C.POINTER(W.RECT), W.LPARAM)
enum_monitors = api("EnumDisplayMonitors", W.BOOL, W.HDC, C.POINTER(W.RECT),
                    monitor_callback, W.LPARAM)


def require(ok):
    if not ok:
        raise OSError("Window operation failed")


def monitor_rects():
    screens = []
    @monitor_callback
    def collect(handle, dc, ptr, data):
        r = ptr.contents
        if r.right > r.left and r.bottom > r.top:
            screens.append((r.left, r.top, r.right, r.bottom))
        return True
    require(enum_monitors(None, None, collect, 0) and screens)
    return screens


def corner_position(screens):
    # The virtual desktop's lower-right corner may be a gap. At the
    # rightmost x, use the lowest monitor that actually contains this x.
    right, bottom = max((r, b) for _, _, r, b in screens)
    return right - 1, bottom - 1


def screen_rect(hwnd):
    rect = W.RECT()
    require(get_rect(hwnd, C.byref(rect)))
    return rect.left, rect.top, rect.right, rect.bottom


def workspace_point(x, y):
    info = MonitorInfo()
    info.size = C.sizeof(info)
    require(get_monitor_info(monitor_at(W.POINT(x, y), 0), C.byref(info)))
    return x + info.screen.left - info.work.left, y + info.screen.top - info.work.top


def load_saved(target):
    try:
        data = json.loads(STATE.read_text(encoding="utf-8"))
        if data["target"] != target:
            return None
        rect = data["rect"]
        if (len(rect) == 4 and all(type(v) is int and abs(v) < 1000000 for v in rect)
                and rect[2] > rect[0] and rect[3] > rect[1] and data["show"] in (1, 2, 3)):
            return data
    except (OSError, ValueError, TypeError, KeyError):
        pass
    return None


class QQWindow:
    def __init__(self, target):
        self.target = target
        self.hwnd = target["hwnd"]
        self.saved = load_saved(target)
        self.previous = None

    def matches(self):
        pid = W.DWORD()
        title = C.create_unicode_buffer(16)
        return (owner(self.hwnd, C.byref(pid)) and pid.value == self.target["pid"]
                and caption(self.hwnd, title, len(title)) and title.value == "QQ")

    def placement(self):
        p = Placement()
        require(self.matches() and get_place(self.hwnd, C.byref(p)))
        return p

    def onscreen(self):
        if not visible(self.hwnd) or minimized(self.hwnd) or not monitor(self.hwnd, 0):
            return False
        x, y, right, bottom = screen_rect(self.hwnd)
        return any(min(right, r) - max(x, l) > 1 and min(bottom, b) - max(y, t) > 1
                   for l, t, r, b in monitor_rects())

    def hide(self):
        p = self.placement()
        x, y = corner_position(monitor_rects())
        # Preserve the original placement across a crash.
        if not self.saved or self.onscreen():
            rect = p.normal
            data = dict(target=self.target, show=p.show,
                        rect=[rect.left, rect.top, rect.right, rect.bottom])
            STATE.parent.mkdir(parents=True, exist_ok=True)
            temp = STATE.with_suffix(".tmp")
            temp.write_text(json.dumps(data), encoding="utf-8")
            temp.replace(STATE)
            self.saved = data
        if p.show in (2, 3):
            # Restore directly at the corner instead of first showing the saved rect.
            left, top = workspace_point(x, y)
            width = p.normal.right - p.normal.left
            height = p.normal.bottom - p.normal.top
            p.normal = W.RECT(left, top, left + width, top + height)
            p.flags = 0
            p.show = SW_SHOWNOACTIVATE
            require(self.matches() and set_place(self.hwnd, C.byref(p)))
        left, top, right, bottom = screen_rect(self.hwnd)
        flags = SWP_NOZORDER | SWP_NOACTIVATE
        require(self.matches() and move(self.hwnd, None, x, y, right-left,
                                       max(PARK_HEIGHT, bottom-top), flags))
        require(not minimized(self.hwnd) and monitor(self.hwnd, 0)
                and screen_rect(self.hwnd)[:2] == (x, y))
        # When the shortcut brought QQ forward, return to that same application
        # on the way back. Never override a subsequent switch to a third window.
        if self.previous:
            hwnd, pid = self.previous
            self.previous = None
            current = W.DWORD()
            if (owner(hwnd, C.byref(current)) and current.value == pid
                    and visible(hwnd) and not minimized(hwnd) and foreground() == self.hwnd):
                activate(hwnd)

    def restore(self, *, exiting=False):
        if exiting:
            if not self.saved or not self.matches():
                return
            if self.onscreen() and load_saved(self.target) is None:
                return  # RestoreQQ.cmd has already returned the window.
        else:
            hwnd = foreground()
            pid = W.DWORD()
            if hwnd and hwnd != self.hwnd and owner(hwnd, C.byref(pid)):
                self.previous = hwnd, pid.value
        p = self.placement()
        if self.saved:
            # Placement uses workspace coordinates, never pass these to SetWindowPos.
            p.normal = W.RECT(*self.saved["rect"])
            p.show = self.saved["show"]
        if exiting and p.show == 2:
            p.show = SW_SHOWMINNOACTIVE
        elif p.show != SW_MAXIMIZE:
            p.show = SW_SHOWNOACTIVATE
        require(self.matches() and set_place(self.hwnd, C.byref(p)))
        if p.show != SW_SHOWMINNOACTIVE and not self.onscreen():
            # Recovery if a display was disconnected or QQ started off-screen.
            require(self.matches() and move(self.hwnd, None, 40, 40, 0, 0,
                                           SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE))
            require(self.onscreen())
        if not exiting and self.matches():
            activate(self.hwnd)
        if self.saved and load_saved(self.target) == self.saved:
            STATE.unlink(missing_ok=True)
        self.saved = None

    def toggle(self):
        # A matching record may survive a display layout change.
        if (self.saved and load_saved(self.target) == self.saved) or not self.onscreen():
            self.restore()
        else:
            self.hide()


def guard(window, stop):
    if not register(None, HOTKEY, MOD_CTRL_ALT_NOREPEAT, ord("Q")):
        print(f"Ctrl+Alt+Q unavailable. QQ left in place. Use {RESTORE_TOOL} if needed.")
        return
    try:
        window.hide()
        print("QQ parked at 1x1 corner. Ctrl+Alt+Q to show or hide.")
        msg = W.MSG()
        ticks = 0
        while not stop.wait(0.05):
            ticks += 1
            if ticks % 20 == 0 and not window.matches():
                print("QQ window changed. Restart the bridge.")
                return
            if peek(C.byref(msg), None, WM_HOTKEY, WM_HOTKEY, 1) and msg.wParam == HOTKEY:
                window.toggle()
                print("QQ parked at 1x1 corner." if window.saved else "QQ restored.")
            elif minimized(window.hwnd) and visible(window.hwnd):
                window.hide()
    finally:
        try:
            window.restore(exiting=True)
        finally:
            unregister(None, HOTKEY)


def watch_bridge(stop):
    # CREATE_NO_WINDOW keeps this helper alive on console close. EOF also
    # arrives if the bridge crashes or is killed without running finally.
    try:
        os.read(sys.stdin.fileno(), 1)
    finally:
        stop.set()


def main():
    user.SetThreadDpiAwarenessContext(C.c_void_p(-4))
    if sys.argv[1:] == ["--restore"]:
        worker = Worker()
        try:
            target = worker(op="window")
        finally:
            worker.proc.terminate()
        QQWindow(target).restore()
        print("QQ restored.")
        return
    target = json.loads(sys.stdin.readline())
    stop = threading.Event()
    threading.Thread(target=watch_bridge, args=(stop,), daemon=True).start()
    guard(QQWindow(target), stop)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError):
        print(f"Window management stopped. Check the QQ main window or run {RESTORE_TOOL}.")
        sys.exit(1)
