"""Local MimicQQ client. A new server and capability per launch."""
import argparse
import json
import os
import re
import secrets
import subprocess
import sys
import tempfile
import threading
import time
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote

from bridge import APP_NAME, AttachmentError, Bridge, MAX_CHATS, Worker, chat_text, window_guard

ROOT = Path(__file__).parent / "chat"
CHAT_WIDTH, CHAT_HEIGHT = 1200, 800
MAX_ATTACHMENT = 100 * 1024 * 1024
MIXED_TYPE = "application/x-mimicqq-mixed"
IMAGES_TYPE = "application/x-mimicqq-images"
MAX_MANIFEST = 64 * 1024
ASSETS = {"/": ("index.html", "text/html"), "/app.js": ("app.js", "text/javascript"),
          "/style.css": ("style.css", "text/css")}

ATTACHMENT_DRAFT_ERRORS = {
    "Conflicting draft", "Image draft changed", "Unexpected draft component",
    "Unknown attachment draft", "Attachment draft changed",
}

ATTACHMENT_ERRORS = {
    "Next image unavailable": "后续图片未能粘贴，已停止。请按 Ctrl+Alt+Q 核对 QQ 输入框里已有的图片。",
    "Attachment submitted separately": "QQ 可能已单独提交附件，已停止后续操作。请先核对聊天记录，避免重复发送。",
    "Mixed draft mismatch": "QQ 中的文字未完整匹配，未点击发送。请核对 QQ 草稿。",
    "Draft node retired": "QQ 正在重新加载图文草稿，未点击发送。请核对 QQ 草稿。",
    "Check QQ after attachment": "添加附件后 QQ 前台窗口或会话发生变化，已停止。请核对 QQ 草稿和聊天记录。",
    "Attachment target changed": "提交前 QQ 会话发生变化，未点击发送。",
    "Attachment invoke uncertain": "已尝试点击 QQ 发送按钮，结果未确认。请先核对聊天记录，不要重复发送。",
    "Attachment not cleared": "已点击 QQ 发送按钮，未能确认输入框清空。请先核对聊天记录，不要重复发送。",
    "Attachment unconfirmed": "等待 QQ 加载附件超时，未点击发送。请按 Ctrl+Alt+Q 核对草稿和记录。",
}

def attachment_problem(exc):
    reason = str(exc)
    if reason in ATTACHMENT_DRAFT_ERRORS:
        return "QQ 输入框内容与本次草稿未能匹配，未点击发送。请按 Ctrl+Alt+Q 查看 QQ 草稿和记录，避免重复提交。"
    problem = ATTACHMENT_ERRORS.get(reason) or send_problem(reason)
    if problem:
        return problem
    # Never expose raw UIA errors, which can contain paths or user text.
    if isinstance(exc, AttachmentError):
        stage = {"prepare":"准备附件", "images":"核对附件", "caption":"写入或核对文字",
                 "verify":"提交前复核", "submit":"调用发送按钮", "clear":"确认发送结果"}.get(exc.phase)
        if stage:
            status = "发送结果未确认" if exc.phase in ("submit","clear") else "未点击发送"
            code = f"（诊断码 A{exc.line}）" if type(exc.line) is int else ""
            return f"{stage}时中断{code}，{status}。请按 Ctrl+Alt+Q 核对 QQ 输入框和记录。"
    return "附件请求中断，结果未确认。请核对 QQ 输入框和记录，避免重复发送。"

SEND_ERRORS = {
    "Reply expired": "原消息不在 QQ 当前页或内容已变化，未发送。请重新加载后选择回复。",
    "Reply unavailable": "未找到 QQ 的引用菜单，未发送。请检查这条消息是否支持引用。",
    "Reply author mismatch": "QQ 引用中的昵称或 @ 与原消息作者不匹配，未点击发送。请按 Ctrl+Alt+Q 核对引用。",
    "Reply mismatch": "未能核对 QQ 的引用和正文，未点击发送。请按 Ctrl+Alt+Q 检查草稿。",
    "Reply draft exists": "QQ 输入框已有草稿，请先在 QQ 中处理正文、引用和 @，再重新回复。",
    "Send button unavailable": "未能确认 QQ 发送按钮可用，未点击发送。请核对 QQ 草稿。",
    "QQ renderer unavailable": "无法定位 QQ 输入窗口，尚未输入或发送。请检查官方 QQ 后再试。",
    "Lost focus. Check QQ draft before continuing.": "QQ 输入框在提交前失去焦点，未点击发送。请按 Ctrl+Alt+Q 核对草稿。",
    "Clipboard unavailable": "无法安全暂存剪贴板，尚未粘贴。请检查剪贴板占用。",
    "Check QQ and clipboard": "剪贴板已变化或无法恢复。请检查 QQ 草稿、聊天记录和剪贴板，避免重复发送。",
    "Paste stopped: keys": "检测到快捷键仍按下，未执行粘贴。请松开 Ctrl、Shift、Alt、Win、A 和 V 键后再试。",
    "Paste stopped: clipboard": "剪贴板内容或所属窗口已变化，未执行粘贴。请核对 QQ 草稿。",
    "Paste stopped: foreground": "粘贴前 QQ 未处于前台，未执行粘贴。请核对 QQ 窗口状态。",
    "Paste stopped: blocked": "Windows 未接受粘贴按键，未执行粘贴。请检查 QQ 与独立窗口的运行权限。",
}

def send_problem(reason):
    if reason in ("Incomplete or conflicting QQ draft. Check manually.", "Chat or draft changed",
                  "QQ draft changed. Check manually."):
        return "未能确认 QQ 当前会话和草稿，未点击发送。请核对 QQ 输入框。"
    return SEND_ERRORS.get(reason) or OPEN_ERRORS.get(reason)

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

MEDIA_ERRORS = {
    "Media DPI unavailable": "无法统一屏幕缩放坐标，已取消打开图片以避免误点。",
    "Media expired": "QQ 已更新这条消息，请刷新后再点图片。",
    "Media outside message list": "图片已移出 QQ 当前消息页，请重新加载该页。",
    "Media moved": "QQ 消息还在滚动，请等位置稳定后再点图片。",
    "Media click failed": "无法操作 QQ 图片，请确认窗口和前台状态。",
    "Foreground changed": "前台窗口已变化，已取消打开图片。",
}


class Client:
    def __init__(self, bridge, caption=APP_NAME):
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
                "Open exactly one official QQ main window": "请先登录官方 QQ，只保留一个主窗口并打开聊天页。",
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
        if b.current is not None and key==b.current and b.offset is not None and b.offset>=0:
            if b.offset>0: pages.append("older")
            if b.offset<99.99999: pages.extend(("newer","latest"))
        return dict(caption=self.caption, current=b.current,
                    chats=[dict(id=k, name=n, unread=b.unread.get(k,0)) for k,n in b.names.items()],
                    selected=key, error=problem, pages=pages,
                    messages=[dict(id=m.id, **m.display) for m in messages])

    def request(self, data):
        priority = data.get("op") in ("open","send","reply","picture","video")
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
            if b.current is None and not b.contacts_only:
                raise ValueError
            if action=="page":
                direction=data["direction"]
                if direction in ("contacts","previous"):
                    if key not in b.names and not (key is None and b.contacts_only):
                        raise ValueError
                elif direction not in ("older","newer","latest") or b.current is None or key!=b.current:
                    raise ValueError
                return self.state(key,direction)
            if key not in b.names or (b.current is None and action!="open"):
                raise ValueError
            if action=="thumbnail":
                if self.interactive.is_set():
                    return dict(ok=False)
                try:
                    result=b.view_media(key,data["message"],data["index"],data.get("kind","picture"),thumbnail=True)
                except (ValueError, RuntimeError):
                    return dict(ok=False)
                jpeg=result.get("jpeg")
                if not isinstance(jpeg,str) or not jpeg or len(jpeg)>256*1024:
                    return dict(ok=False)
                return dict(ok=True,jpeg=jpeg)
            if action in ("picture","video"):
                label="视频" if action=="video" else "图片"
                try:
                    result=b.view_media(key,data["message"],data["index"],action)
                except ValueError:
                    return dict(ok=False, problem=f"{label}已过期，请回到当前会话重新加载。")
                except RuntimeError as exc:
                    reason=str(exc)
                    problem=MEDIA_ERRORS.get(reason) or OPEN_ERRORS.get(reason) or "查看图片时 QQ 窗口状态发生变化，请核对当前会话。"
                    return dict(ok=False, problem=problem.replace("图片",label))
                if not result.get("opened"):
                    if action=="video":
                        return dict(ok=False, problem="未确认 QQ 播放器已打开，视频可能正在下载。请检查 QQ。")
                    return dict(ok=False, problem="未确认 QQ 图片查看器已打开，请检查 QQ。")
                return dict(ok=True)
            if action == "open":
                position=b.positions.get(key) if key not in b.visible else None
                try:
                    result=b.worker(op="open", title=b.names[key], session=b.session,
                             previous=b.names.get(b.current),
                             position=position)
                    if (result.get("opened") and result.get("title")==b.names[key]
                            and result.get("session")==b.session):
                        b.current=key
                        b.contacts_only=False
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
            elif action in ("send","reply"):
                try:
                    if action=="reply":
                        if type(data.get("message")) is not int:
                            raise ValueError
                        b.send_text(key, data["text"], multiline=True, reply_to=data["message"])
                    else:
                        b.send_text(key, data["text"], multiline=True)
                except RuntimeError as exc:
                    reason = str(exc)
                    if reason == "QQ still minimized":
                        return dict(ok=False, minimized=True)
                    problem = send_problem(reason)
                    if problem:
                        return dict(ok=False, problem=problem)
                    raise
            else:
                raise ValueError
            return {"ok": True}


def check_attachment(name, kind, size):
    # The native Open dialog accepts wildcards, shell shortcuts and device paths.
    if (kind not in ("image", "file") or not 0 < size <= MAX_ATTACHMENT
            or not name or name != name.strip() or name.endswith(".")
            or not name.isprintable() or re.search(r'[<>:"/\\|?*%]', name)
            or re.fullmatch(r"CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(?:COM|LPT)[0-9¹²³]",
                            name.split(".")[0].rstrip(), re.I)
            or name.lower().endswith((".lnk", ".url", ".pif", ".scf", ".library-ms", ".search-ms"))
            or kind == "image" and Path(name).suffix.lower() not in
                {".png", ".jpg", ".jpeg", ".bmp", ".webp", ".gif"}):
        raise ValueError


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

    def read_attachment(self, size, target=None):
        self.connection.settimeout(15)
        while size:
            block = self.rfile.read(min(size, 1024 * 1024))
            if not block:
                raise ValueError
            if target is not None:
                target.write(block)
            size -= len(block)

    def attachment(self, size):
        client = self.server.client
        def reject(problem):
            # Windows may reset a connection closed with unread request bytes.
            if 0 < size <= MAX_ATTACHMENT + 800 + MAX_MANIFEST:
                self.read_attachment(size)
            return dict(ok=False, problem=problem)
        try:
            # Keep text out of URLs and headers. A distinct media type also
            # makes an older service reject mixed messages instead of sending a corrupt file.
            mime = self.headers.get_content_type()
            batch = mime == IMAGES_TYPE
            manifest = int(self.headers.get("X-Manifest-Bytes", "0"))
            prefix = int(self.headers.get("X-Text-Bytes", "0"))
            if (not 0 <= prefix <= 800 or not 0 <= manifest <= MAX_MANIFEST
                    or batch != bool(manifest) or not 0 < size-prefix-manifest <= MAX_ATTACHMENT
                    or not batch and (mime == MIXED_TYPE) != bool(prefix)):
                return reject("请检查文字长度和附件大小。")
            text = ""
            self.connection.settimeout(15)
            if prefix:
                size -= prefix
                try:
                    text = chat_text(self.rfile.read(prefix).decode("utf-8"))
                except ValueError:
                    return reject("附件文字最多 200 个字符，可换行。请检查文字内容，未提交附件。")
            key = int(self.headers.get("X-Chat", ""))
            kind = self.headers.get("X-Kind")
            source = self.headers.get("X-Source", "picker")
            if source not in ("picker", "paste"):
                return reject("附件来源无法识别，未提交附件。")
            if batch:
                size -= manifest
                items = json.loads(self.rfile.read(manifest).decode("utf-8"))
                if (kind != "image" or source != "paste" or not isinstance(items, list)
                        or not 2 <= len(items) <= 20
                        or any(not isinstance(item,list) or len(item)!=2
                               or not isinstance(item[0],str) or type(item[1]) is not int for item in items)
                        or sum(length for _,length in items) != size):
                    return reject("图片列表或大小不匹配，未提交。")
            else:
                items = [(unquote(self.headers.get("X-Name", ""), errors="strict"),size)]
            for name,length in items:
                check_attachment(name, kind, length)
        except ValueError:
            return reject("请检查文件名、格式和大小。暂不支持快捷方式、空文件或超过 100 MB 的文件。")
        if client.closing or key != client.bridge.current:
            return reject("当前会话已变化，未提交附件。")
        if not self.server.upload.acquire(blocking=False):
            return reject("有附件正在提交，请等待处理完成。")
        try:
            if self.server.staged_bytes + size > 1024**3:
                return reject("本次启动的附件暂存已达 1 GB，请在 QQ 传输完成后重启独立窗口。")
            paths = []
            handed_off = False
            try:
                # Separate directories preserve repeated names such as image.png.
                for name,_ in items:
                    path = Path(tempfile.mkdtemp(dir=self.server.staging.name)) / name
                    paths.append(path)
                    if len(str(path).encode("utf-16-le")) >= 520:
                        return reject("文件名太长，请缩短后再试。")
                for path,(_,length) in zip(paths,items):
                    with path.open("xb") as target:
                        self.read_attachment(length, target)
                client.interactive.set()
                try:
                    with client.bridge.lock:
                        if client.closing or key != client.bridge.current:
                            return dict(ok=False, problem="当前会话已变化，未提交附件。")
                        # QQ can read a submitted file asynchronously.
                        handed_off = True
                        self.server.staged_bytes += size
                        result = client.bridge.send_attachment(key, kind, paths[0], source, text, paths[1:])
                        return dict(ok=result.get("submitted") is True)
                except RuntimeError as exc:
                    return dict(ok=False, problem=attachment_problem(exc))
                finally:
                    client.interactive.clear()
            finally:
                if not handed_off:
                    for path in paths:
                        path.unlink(missing_ok=True)
                        path.parent.rmdir()
        finally:
            self.server.upload.release()

    def do_POST(self):
        upload = self.path == "/attachment"
        if (self.path not in ("/api", "/window", "/attachment") or self.headers.get("Host") != self.server.host
                or self.headers.get("Origin") != "http://" + self.server.host
                or self.headers.get_content_type() not in (("application/octet-stream", MIXED_TYPE, IMAGES_TYPE) if upload else ("application/json",))
                or not secrets.compare_digest(self.headers.get("Authorization", "").encode(),
                                              ("Bearer " + self.server.token).encode())):
            return self.reply(403)
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if upload:
                result = self.attachment(size)
                return self.reply(200, json.dumps(result).encode())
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
    def server_close(self):
        super().server_close()
        if hasattr(self, "staging"):
            self.staging.cleanup()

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
    http.upload = threading.Lock()
    http.staged_bytes = 0
    http.staging = tempfile.TemporaryDirectory(prefix="MimicQQ-", ignore_cleanup_errors=True)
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


def find_browser():
    for exe in ("Microsoft/Edge/Application/msedge.exe","Google/Chrome/Application/chrome.exe"):
        for folder in ("ProgramFiles(x86)","ProgramFiles","LOCALAPPDATA"):
            root=os.environ.get(folder)
            if root and (Path(root)/exe).is_file():
                return Path(root)/exe
    return None


def launch(url, caption):
    browser=find_browser()
    if browser:
        subprocess.Popen([str(browser), f"--window-size={CHAT_WIDTH},{CHAT_HEIGHT}", "--app=" + url])
        threading.Thread(target=size_chat_window, args=(caption,), daemon=True).start()
        return
    if not webbrowser.open(url):
        raise RuntimeError("Browser unavailable")


def main(argv=None):
    argparse.ArgumentParser().parse_args(argv)
    if os.environ.get("MIMICQQ_PORTABLE")=="1" and not find_browser():
        raise SystemExit(23)
    caption = f"{APP_NAME} {secrets.token_hex(5)}"
    worker = Worker(web_caption=caption)
    try:
        client = Client(Bridge(worker), caption)
        with server(client) as http, window_guard(worker):
            print(APP_NAME, "Chat", "| Close the window to exit")
            launch(f"http://{http.host}/#{http.token}", caption)
            http.serve_window()
            # Give an in-flight operation time to finish, even if UIA stalls.
            client.closing = True
            if client.bridge.lock.acquire(timeout=5):
                client.bridge.lock.release()
    except KeyboardInterrupt:
        pass
    finally:
        worker.proc.terminate()
        worker.proc.wait(timeout=3)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        if os.environ.get("MIMICQQ_PORTABLE")=="1":
            raise SystemExit(1)
        if sys.stderr is not None:
            raise
        import ctypes
        ctypes.windll.user32.MessageBoxW(None, "聊天服务异常退出，请检查 QQ 和浏览器后重新启动。", APP_NAME, 16)
