"""Shared QQ desktop bridge and local OneBot v11 adapter."""
import hashlib, itertools, json, os, secrets, subprocess, sys, threading, time
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
from contextlib import contextmanager

APP_NAME = "MimicQQ"
MAX_CHATS, PER_CHAT, MAX_MESSAGES, MAX_BYTES = 500, 500, 20_000, 50*1024*1024
ids = itertools.count(int(time.time()))
def uid(name):
    return int(hashlib.sha256(name.encode()).hexdigest()[:12],16)+10000

@dataclass(slots=True)
class Message:
    id: int
    time: int
    raw: str
    display: dict
    size: int

    def onebot(self, key, name):
        return dict(time=self.time, self_id=10001, post_type="message",
                    message_type="private", sub_type="friend", user_id=key,
                    message_id=self.id, raw_message=self.raw,
                    sender=dict(user_id=key, nickname=name),
                    message=[dict(type="text", data=dict(text=self.raw))])

def merge_messages(previous, records, older):
    """Align contiguous windows, including a page contained inside cached history."""
    old=[m.raw for m in previous]
    new=[r["raw"] for r in records]
    if not new:
        return previous, []
    start=-len(new) if older else len(old)
    best=0
    offsets=range(1-len(new),len(old))
    for i in offsets if older else reversed(offsets):
        left,right=max(0,i),min(len(old),i+len(new))
        if right-left>best and old[left:right]==new[left-i:right-i]:
            start,best=i,right-left
            if best==min(len(old),len(new)): break
    merged=previous[:max(0,start)]
    fresh=[]
    for i,row in enumerate(records,start):
        display={key:row[key] for key in ("stamp","badge","sender","text","mine")}
        if 0<=i<len(previous):
            prior=previous[i]
            msg=Message(prior.id,prior.time,prior.raw,display,0)
        else:
            msg=Message(next(ids),int(time.time()),row["raw"],display,0)
            if i>=len(previous): fresh.append(msg)
        msg.size=len(msg.raw.encode())+sum(len(t.encode()) for t in display.values() if isinstance(t,str))
        merged.append(msg)
    merged.extend(previous[max(0,start+len(new)):])
    return merged,fresh


class Worker:
    def __init__(self, *, web_caption=""):
        self.proc = subprocess.Popen(
            ["powershell.exe","-NoProfile","-NonInteractive","-Command",
             "& ([scriptblock]::Create([IO.File]::ReadAllText((Resolve-Path 'worker.ps1'))))"],
            cwd=Path(__file__).parent, env=dict(os.environ, QQ_WEB_CAPTION=web_caption),
            creationflags=subprocess.CREATE_NO_WINDOW if web_caption else 0,
            stderr=subprocess.DEVNULL if sys.stderr is None else None,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf8")
    def __call__(self, interrupt=None, **request):
        self.proc.stdin.write(json.dumps(request)+"\n")
        self.proc.stdin.flush()
        while True:
            row=self.proc.stdout.readline()
            if not row: raise RuntimeError("Worker stopped")
            data=json.loads(row)
            if not data.get("checkpoint"): break
            self.proc.stdin.write("false\n" if interrupt and interrupt.is_set() else "true\n")
            self.proc.stdin.flush()
        if "error" in data: raise RuntimeError(data["error"])
        return data

@contextmanager
def window_guard(worker):
    proc=None
    try:
        try:
            target=worker(op="window")
            interpreter=Path(sys.executable)
            if interpreter.name.lower()=="pythonw.exe":
                interpreter=interpreter.with_name("python.exe")
            proc=subprocess.Popen(
                [str(interpreter),"-B","-u",str(Path(__file__).with_name("window_guard.py"))],
                stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                creationflags=subprocess.CREATE_NO_WINDOW,text=True,encoding="utf8")
            def report():
                for line in proc.stdout:
                    print("[Window]",line.rstrip(),file=sys.stderr)
            threading.Thread(target=report,daemon=True).start()
            proc.stdin.write(json.dumps(target)+"\n")
            proc.stdin.flush()
        except (OSError,RuntimeError):
            print("[Window] Could not start. Check QQ and restart the bridge.",file=sys.stderr)
        yield
    finally:
        if proc:
            try: proc.stdin.close()
            except OSError: pass
            try: proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                print("[Window] Check QQ or run RestoreQQ.cmd.",file=sys.stderr)

class Bridge:
    def __init__(self, worker):
        self.worker=worker
        self.lock=threading.RLock()
        self.clients=set()
        self.history={}
        self.names={}
        self.session=None
        self.current=None
        self.error=""
        self.positions={}
        self.visible=set()
        self.first=self.last=None
        self.offset=100
        self.payload=0
        self.empty=set()

    def remember_contacts(self, rows, position, *, active=None, prepend=False):
        counts=Counter(rows)
        page={uid(n):n for n,count in counts.items() if n.strip() and count==1}
        for n,count in counts.items():
            if count>1:
                self.names.pop(uid(n),None)
        if position is not None and position>=0:
            self.first=min(self.first,position) if self.first is not None else position
            self.last=max(self.last,position) if self.last is not None else position
            self.positions.update(dict.fromkeys(page,position))
        if prepend or position==0:
            self.names=page | self.names
        else:
            self.names.update(page)
        while len(self.names)>MAX_CHATS:
            victim=next(k for k in reversed(self.names) if k!=active)
            del self.names[victim]
        self.positions={k:v for k,v in self.positions.items() if k in self.names}
        self.empty.intersection_update(self.names)
        for k in list(self.history):
            if k not in self.names:
                self.payload-=sum(m.size for m in self.history.pop(k))
        return set(page)

    def sync(self, direction=None, interrupt=None):
        with self.lock:
            if direction:
                k=self.current
                if k is None: raise RuntimeError("No active chat")
                req=dict(op="page", direction=direction, title=self.names[k], session=self.session)
                if direction in ("contacts","previous"):
                    before=direction=="previous"
                    position=self.first if before else self.last
                    page=self.worker(**req,position=position or 0)
                    self.remember_contacts(page["rows"],page["position"],active=k,prepend=before)
                    if k not in self.names:
                        self.current=None
                        raise RuntimeError("Select a unique chat in recent list")
                    return []
                s=self.worker(**req)
                if s["title"]!=self.names[k]: raise RuntimeError("Chat changed")
            else:
                if interrupt is not None and self.current is not None:
                    try:
                        s=self.worker(op="read",background=True,interrupt=interrupt)
                    except RuntimeError as exc:
                        if str(exc)=="Poll interrupted": return []
                        self.current=None
                        raise
                    if (s.get("unchanged") and s["session"]==self.session
                            and s["title"]==self.names[self.current]):
                        return []
                    self.current=None
                    if s.get("unchanged"): raise RuntimeError("Chat changed")
                else:
                    self.current=None
                    s=self.worker(op="read")
            if self.session is None: self.session=s["session"]
            if self.session!=s["session"]: raise RuntimeError("QQ restarted. Restart bridge.")
            n=s["title"]
            k=uid(n)
            self.visible=self.remember_contacts(s["rows"],s.get("position"),active=k)
            if self.names.get(k)!=n: raise RuntimeError("Select a unique chat in recent list")
            self.offset=s.get("offset")
            records=s["messages"]
            previous=self.history.get(k,[])
            older=direction=="older" or (not direction and self.offset is not None and 0<=self.offset<99.99999)
            messages,fresh=merge_messages(previous,records,older)
            incremental=k in self.history and (k in self.empty or not previous or len(fresh)<len(records))
            if records: self.empty.discard(k)
            else: self.empty.add(k)
            self.store(k,messages,older)
            self.current=k
            return fresh if incremental and not direction else []

    def store(self,k,messages,older):
        self.payload-=sum(m.size for m in self.history.pop(k,[]))
        messages=messages[:PER_CHAT] if older else messages[-PER_CHAT:]
        self.payload+=sum(m.size for m in messages)
        self.history[k]=messages
        count=sum(map(len,self.history.values()))
        while count>MAX_MESSAGES or self.payload>MAX_BYTES:
            victim=next(iter(self.history))
            batch=self.history[victim]
            if not batch:
                del self.history[victim]
                continue
            removed=batch.pop(-1 if victim==k and older else 0)
            self.payload-=removed.size
            count-=1

    def refresh(self):
        """Project only new messages into events for the OneBot listener."""
        with self.lock:
            fresh = self.sync()
            key = self.current
            return [m.onebot(key, self.names[key]) for m in fresh]

    def send_text(self, key, text):
        with self.lock:
            if key is None or key != self.current:
                raise ValueError("Open the matching chat in QQ first")
            if not isinstance(text,str) or not text.strip() or len(text)>200 or not text.isprintable():
                raise ValueError("Single line, 1-200 printable characters")
            self.worker(op="send",title=self.names[key],session=self.session,text=text)

    def call(self,a,p):
        if a=="get_login_info": return dict(user_id=10001,nickname=APP_NAME)
        if a=="get_status": return dict(online=bool(self.current),good=bool(self.current))
        if a=="get_version_info": return dict(app_name=APP_NAME,app_version="0.2",protocol_version="v11")
        if a=="get_group_list": return []
        if a=="get_friend_list":
            return [dict(user_id=k,nickname=n,remark=n) for k,n in self.names.items()]
        if a=="get_friend_msg_history":
            k=int(p["user_id"])
            if k not in self.names: raise ValueError("Unknown chat")
            recent=self.history.get(k,[])[-max(1,int(p.get("count",30))):]
            return dict(messages=[m.onebot(k,self.names[k]) for m in recent])
        if a in ("send_msg","send_private_msg"):
            k=int(p["user_id"])
            if p.get("message_type","private")!="private":
                raise ValueError("Open the matching chat in QQ first")
            parts=p["message"]
            if isinstance(parts,list):
                if any(x["type"]!="text" for x in parts): raise ValueError("Text only")
                parts="".join(x["data"]["text"] for x in parts)
            self.send_text(k,parts)
            return dict(message_id=next(ids))
        raise ValueError("Unsupported action")
    def handle(self,ws):
        with self.lock: self.clients.add(ws)
        try:
            for raw in ws:
                echo=None
                try:
                    req=json.loads(raw)
                    echo=req.get("echo")
                    action=req["action"]
                    timing=action in ("send_msg","send_private_msg")
                    if timing: start=time.perf_counter()
                    with self.lock:
                        if timing: acquired=time.perf_counter()
                        try:
                            data=self.call(action,req.get("params") or {})
                        finally:
                            if timing:
                                end=time.perf_counter()
                                print(f"[Send] queue={(acquired-start)*1000:.0f}ms "
                                      f"total={(end-start)*1000:.0f}ms",file=sys.stderr)
                    result=dict(status="ok",retcode=0,data=data)
                except Exception as exc:
                    msg=str(exc) if isinstance(exc,(RuntimeError,ValueError)) else "Invalid request"
                    result=dict(status="failed",retcode=1400,data=None,message=msg,wording=msg)
                ws.send(json.dumps(dict(result,echo=echo)))
        finally:
            with self.lock: self.clients.discard(ws)
    def poll(self):
        while True:
            try:
                events=self.refresh()
                if self.error: print("QQ connected")
                self.error=""
                with self.lock: clients=list(self.clients)
                for ws in clients:
                    for e in events:
                        try: ws.send(json.dumps(e))
                        except Exception: break
            except Exception as exc:
                if str(exc)!=self.error: print("QQ:",exc)
                self.error=str(exc)
            time.sleep(1)

def server(b,token,port):
    from websockets.sync.server import serve
    def auth(ws,req):
        if not secrets.compare_digest(req.headers.get("Authorization",""),"Bearer "+token):
            return ws.respond(401,"Unauthorized")
    return serve(b.handle,"127.0.0.1",port,process_request=auth,origins=[None],max_size=65536)

if __name__=="__main__":
    if "--focus-test" in sys.argv:
        w=Worker()
        try:
            info=w(op="focus-prepare")
            print("Switch to VS Code within 5 seconds. No typing or sending.")
            time.sleep(5)
            print(w(op="focus-test",session=info["session"],title=info["title"])["test"])
        except RuntimeError as err:
            print("Test stopped:",err)
            sys.exit(1)
        finally:
            w.proc.terminate()
        sys.exit()
    token=secrets.token_urlsafe(24)
    w=Worker()
    b=Bridge(w)
    try:
        with server(b,token,3101) as svc, window_guard(w):
            print("ws://127.0.0.1:3101   Token:",token)
            print(APP_NAME, "0.2 | VS Code")
            try:
                b.sync()
                print("Chats:",len(b.names),"Messages:",len(b.history[b.current]))
            except Exception as e: print(e)
            threading.Thread(target=b.poll,daemon=True).start()
            svc.serve_forever()
    except KeyboardInterrupt:
        pass
    finally: w.proc.terminate()
