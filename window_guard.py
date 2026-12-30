"""Keep QQ reachable even if the bridge is stopped by closing its console."""
import ctypes as C
from ctypes import wintypes as W
import json
import os
from pathlib import Path
import sys
import threading

user = C.WinDLL("user32", use_last_error=True)
HOTKEY = 1
WM_HOTKEY = 0x0312
MOD_CTRL_ALT_NOREPEAT = 0x4003
SW_SHOWNOACTIVATE, SW_MAXIMIZE, SW_SHOWMINNOACTIVE = 4, 3, 7
SWP_NOSIZE, SWP_NOZORDER, SWP_NOACTIVATE = 1, 4, 16
STATE = Path(os.environ["LOCALAPPDATA"]) / "QQMask" / "window.json"


class Placement(C.Structure):
    _fields_ = [("length", W.UINT), ("flags", W.UINT), ("show", W.UINT),
                ("minimum", W.POINT), ("maximum", W.POINT), ("normal", W.RECT)]

    def __init__(self):
        super().__init__()
        self.length = C.sizeof(self)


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
minimized = api("IsIconic", W.BOOL, W.HWND)
visible = api("IsWindowVisible", W.BOOL, W.HWND)
activate = api("SetForegroundWindow", W.BOOL, W.HWND)
foreground = api("GetForegroundWindow", W.HWND)
register = api("RegisterHotKey", W.BOOL, W.HWND, C.c_int, W.UINT, W.UINT)
unregister = api("UnregisterHotKey", W.BOOL, W.HWND, C.c_int)
peek = api("PeekMessageW", W.BOOL, C.POINTER(W.MSG), W.HWND, W.UINT, W.UINT, W.UINT)
metric = api("GetSystemMetrics", C.c_int, C.c_int)


def require(ok):
    if not ok:
        raise OSError("Window operation failed")


def offscreen_position():
    # The virtual desktop includes monitors to the left or above the primary.
    left, top, width = metric(76), metric(77), metric(78)
    require(width > 0)
    return left + width + 128, top + 32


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
        return bool(visible(self.hwnd) and not minimized(self.hwnd) and monitor(self.hwnd, 0))

    def hide(self):
        p = self.placement()
        if self.saved and not minimized(self.hwnd) and not self.onscreen():
            return
        rect = p.normal
        data = dict(target=self.target, show=p.show,
                    rect=[rect.left, rect.top, rect.right, rect.bottom])
        # Commit a recovery record before changing anything on the desktop.
        STATE.parent.mkdir(parents=True, exist_ok=True)
        temp = STATE.with_suffix(".tmp")
        temp.write_text(json.dumps(data), encoding="utf-8")
        temp.replace(STATE)
        self.saved = data
        if p.show in (2, 3):
            p.show = SW_SHOWNOACTIVATE
            require(self.matches() and set_place(self.hwnd, C.byref(p)))
        x, y = offscreen_position()
        require(self.matches() and move(self.hwnd, None, x, y, 0, 0,
                                       SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE))
        require(not minimized(self.hwnd) and not monitor(self.hwnd, 0))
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
        if not self.onscreen():
            self.restore()
        else:
            self.hide()


def guard(window, stop):
    if not register(None, HOTKEY, MOD_CTRL_ALT_NOREPEAT, ord("Q")):
        print("Ctrl+Alt+Q unavailable. QQ left in place. Use RestoreQQ.cmd if needed.")
        return
    try:
        window.hide()
        print("QQ off-screen. Ctrl+Alt+Q to show or hide.")
        msg = W.MSG()
        ticks = 0
        while not stop.wait(0.05):
            ticks += 1
            if ticks % 20 == 0 and not window.matches():
                print("QQ window changed. Restart the bridge.")
                return
            if peek(C.byref(msg), None, WM_HOTKEY, WM_HOTKEY, 1) and msg.wParam == HOTKEY:
                window.toggle()
                print("QQ off-screen." if window.saved else "QQ restored.")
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
        from bridge import Worker
        worker = Worker(False)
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
        print("Window management stopped. Check the QQ main window or run RestoreQQ.cmd.")
        sys.exit(1)
