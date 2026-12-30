"""Local MimicQQ client. A new server and capability per launch."""
import argparse
import json
import os
import secrets
import subprocess
import sys
import threading
import time
import webbrowser
from contextlib import nullcontext
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from bridge import APP_NAME, Bridge, MAX_CHATS, Worker, window_guard

ROOT = Path(__file__).parent / "chat"
CHAT_WIDTH, CHAT_HEIGHT = 1200, 800
ASSETS = {"/": ("index.html", "text/html"), "/app.js": ("app.js", "text/javascript"),
          "/style.css": ("style.css", "text/css")}

OPEN_ERRORS = {
    "Clear draft first": "QQ 中有未完成的草稿，请按 Ctrl+Alt+Q 调回 QQ 检查。",
    "Restore QQ first": "QQ 窗口不在显示器范围内。",
    "Open target unavailable": "目标行已变化或出现重名，请核对最新会话列表。",
    "QQ chat name is ambiguous": "发现多个同名会话，已停止切换。",
    "QQ window changed": "QQ 窗口已更换，请重启 MimicQQ。",
    "QQ chat title changed": "QQ 当前会话已变化，请先核对目标。",
    "Foreground changed": "切换期间前台窗口已变化，请保持 MimicQQ 在前台。",
    "Keep MimicQQ in foreground": "请保持 MimicQQ 在前台。",
    "MimicQQ window changed": "当前窗口与本次启动的 MimicQQ 不一致。",
    "Open timeout": "QQ 未在等待时间内显示目标会话。请按 Ctrl+Alt+Q 核对当前会话。",
}


class Client:
    def __init__(self, bridge=None, caption=APP_NAME):
        self.bridge = bridge
        self.caption = caption
        self.closing = False
        self.interactive = threading.Event()

    def state(self, key, direction=None, background=False):
        b = self.bridge
        problem = ""
        try:
            b.sync(direction, self.interactive if background else None)
        except RuntimeError as exc:
            if direction:
                raise
            problem = {
                "QQ restarted. Restart bridge.": "QQ 窗口已变化，请重启 MimicQQ。",
                "Open exactly one official QQ main window": "请打开一个 QQ 主窗口，选择会话后重试。",
                "No contacts. Open QQ chats and enable Narrator once.":
                    "未读取到会话。请打开 QQ 聊天页，必要时开启一次 Windows 讲述人。",
            }.get(str(exc), "请在 QQ 中打开一个最近列表里名称唯一的会话。")
        return self.snapshot(key, problem)

    def snapshot(self, key, problem=""):
        b = self.bridge
        if key is None:
            key = b.current
        messages = b.history.get(key, []) if key in b.names else []
        pages=[]
        if len(b.names)<MAX_CHATS:
            if b.first is not None and b.first>0: pages.append("previous")
            if b.last is not None and b.last<100: pages.append("contacts")
        if key==b.current and b.offset is not None and b.offset>=0:
            if b.offset>0: pages.append("older")
            if b.offset<99.99999: pages.extend(("newer","latest"))
        return dict(caption=self.caption, current=b.current,
                    chats=[dict(id=k, name=n) for k,n in b.names.items()],
                    selected=key, error=problem, pages=pages,
                    messages=[dict(id=m.id, **m.display) for m in messages])

    def request(self, data):
        b = self.bridge
        if b is None:
            if data.get("op") != "state":
                raise ValueError
            return {"demo": True}
        priority = data.get("op") in ("open","send")
        if priority:
            self.interactive.set()
        try:
            return self._request(data)
        finally:
            if priority:
                self.interactive.clear()

    def _request(self, data):
        b = self.bridge
        with b.lock:
            if self.closing:
                raise RuntimeError("Window closed")
            action = data.get("op")
            key = data.get("id")
            if action == "state":
                if self.interactive.is_set():
                    return self.snapshot(key)
                return self.state(key, background=data.get("background") is True)
            if key not in b.names or b.current is None:
                raise ValueError
            if action=="page":
                direction=data["direction"]
                if direction not in ("contacts","previous","older","newer","latest"):
                    raise ValueError
                if direction not in ("contacts","previous") and key!=b.current:
                    raise ValueError
                return self.state(key,direction)
            if action == "open":
                position=b.positions.get(key) if key not in b.visible else None
                try:
                    result=b.worker(op="open", title=b.names[key], session=b.session,
                             previous=b.names[b.current],
                             position=position)
                    if (result.get("opened") and result.get("title")==b.names[key]
                            and result.get("session")==b.session):
                        b.current=key
                        b.offset=None
                        if position is not None:
                            b.visible.clear()
                        return dict(ok=True, state=self.snapshot(key), refresh=True)
                except RuntimeError as exc:
                    reason = str(exc)
                    if reason == "QQ still minimized":
                        return dict(ok=False, minimized=True)
                    if reason != "Open timeout":
                        return dict(ok=False, problem=OPEN_ERRORS.get(reason, "切换失败，请核对 QQ 当前会话。"))
                # A delayed header can settle during focus restoration. Never click twice.
                state = self.state(key)
                if b.current != key:
                    return dict(ok=False, state=state, problem=state["error"] or OPEN_ERRORS["Open timeout"])
                return dict(ok=True, state=state)
            elif action == "send":
                try:
                    b.send_text(key, data["text"])
                except RuntimeError as exc:
                    if str(exc) == "QQ still minimized":
                        return dict(ok=False, minimized=True)
                    if str(exc) == "QQ renderer unavailable":
                        return dict(ok=False, problem="无法定位 QQ 输入窗口，尚未输入或发送。请检查官方 QQ 后再试。")
                    raise
            else:
                raise ValueError
            return {"ok": True}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, body=b"", mime="application/json"):
        self.send_response(status)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.headers.get("Host") != self.server.host or self.path not in ASSETS:
            return self.reply(404)
        file, mime = ASSETS[self.path]
        content = (ROOT / file).read_bytes()
        if self.path == "/":
            content = content.replace(b"<title>MimicQQ</title>",
                                      f"<title>{self.server.client.caption}</title>".encode())
        self.reply(200, content, mime)

    def do_POST(self):
        if (self.path not in ("/api", "/window") or self.headers.get("Host") != self.server.host
                or self.headers.get("Origin") != "http://" + self.server.host
                or self.headers.get_content_type() != "application/json"
                or not secrets.compare_digest(self.headers.get("Authorization", "").encode(),
                                              ("Bearer " + self.server.token).encode())):
            return self.reply(403)
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 4096:
                raise ValueError
            data = json.loads(self.rfile.read(size))
            if not isinstance(data, dict):
                raise ValueError
            if self.path == "/window":
                return self.watch_window()
            result = self.server.client.request(data)
        except (ValueError, TypeError, KeyError, RuntimeError, OSError):
            return self.reply(409, b'{"ok":false}')
        self.reply(200, json.dumps(result).encode())

    def watch_window(self):
        # A streamed response belongs to this document, even while it is minimized.
        with self.server.lock:
            self.server.windows += 1
        try:
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(b"1")
            self.connection.recv(1)
        except OSError:
            pass
        finally:
            with self.server.lock:
                self.server.windows -= 1
                self.server.deadline = time.monotonic() + 1.0


class WindowServer(ThreadingHTTPServer):
    def serve_window(self):
        self.timeout = 0.15
        self.deadline = time.monotonic() + 45
        while True:
            self.handle_request()
            with self.lock:
                if not self.windows and time.monotonic() >= self.deadline:
                    return


def server(client):
    http = WindowServer(("127.0.0.1", 0), Handler)
    http.lock = threading.Lock()
    http.windows = 0
    http.host = f"127.0.0.1:{http.server_port}"
    http.token = secrets.token_urlsafe(32)
    http.client = client
    return http


def size_chat_window(caption):
    """Edge may reuse a browser process and ignore --window-size."""
    import window_guard as win
    from ctypes import wintypes as W
    import ctypes as C

    win.user.SetThreadDpiAwarenessContext(C.c_void_p(-4))
    matches = []

    @C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)
    def collect(hwnd, _):
        title = C.create_unicode_buffer(512)
        if (win.visible(hwnd) and win.caption(hwnd, title, len(title))
                and title.value.startswith(caption)):
            matches.append(hwnd)
        return True

    for _ in range(100):
        win.user.EnumWindows(collect, 0)
        if matches:
            break
        time.sleep(0.1)
    if len(matches) != 1:
        return
    hwnd = W.HWND(matches[0])
    info = win.MonitorInfo()
    info.size = C.sizeof(info)
    if not win.get_monitor_info(win.monitor(hwnd, 2), C.byref(info)):
        return
    if win.user.IsZoomed(hwnd):
        win.user.ShowWindow(hwnd, win.SW_SHOWNOACTIVATE)
    # GetWindowRect includes invisible resize borders. Size the visible frame.
    bounds = W.RECT()
    if C.windll.dwmapi.DwmGetWindowAttribute(hwnd, 9, C.byref(bounds), C.sizeof(bounds)):
        return
    left, top, right, bottom = win.screen_rect(hwnd)
    area = info.work
    width = min(CHAT_WIDTH, area.right-area.left)
    height = min(CHAT_HEIGHT, area.bottom-area.top)
    x = area.left + (area.right-area.left-width)//2
    y = area.top + (area.bottom-area.top-height)//2
    win.move(hwnd, None, x+left-bounds.left, y+top-bounds.top,
             width+right-left-(bounds.right-bounds.left),
             height+bottom-top-(bounds.bottom-bounds.top),
             win.SWP_NOZORDER | win.SWP_NOACTIVATE)


def launch(url, caption):
    for folder, exe in [("ProgramFiles(x86)", "Microsoft/Edge/Application/msedge.exe"),
                        ("ProgramFiles", "Google/Chrome/Application/chrome.exe")]:
        browser = Path(os.environ.get(folder, "")) / exe
        if browser.is_file():
            subprocess.Popen([str(browser), f"--window-size={CHAT_WIDTH},{CHAT_HEIGHT}", "--app=" + url])
            threading.Thread(target=size_chat_window, args=(caption,), daemon=True).start()
            return
    if not webbrowser.open(url):
        raise RuntimeError("Browser unavailable")


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--demo", action="store_true")
    args = parser.parse_args(argv)
    caption = f"{APP_NAME} {secrets.token_hex(5)}"
    worker = None if args.demo else Worker(web_caption=caption)
    try:
        client = Client(Bridge(worker) if worker else None, caption)
        guard = window_guard(worker) if worker else nullcontext()
        with server(client) as http, guard:
            print(APP_NAME, "DEMO" if args.demo else "Chat", "| Close the window to exit")
            launch(f"http://{http.host}/#{http.token}", caption)
            http.serve_window()
            if worker:
                # Give an in-flight operation time to finish, even if UIA stalls.
                client.closing = True
                if client.bridge.lock.acquire(timeout=5):
                    client.bridge.lock.release()
    except KeyboardInterrupt:
        pass
    finally:
        if worker:
            worker.proc.terminate()
            worker.proc.wait(timeout=3)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        if sys.stderr is not None:
            raise
        import ctypes
        ctypes.windll.user32.MessageBoxW(None, "聊天服务异常退出，请检查 QQ 和浏览器后重新启动。", APP_NAME, 16)
