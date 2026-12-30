"""QQMask to OneBot v11 text subset. No remote listener."""
import hashlib, itertools, json, os, secrets, subprocess, sys, threading, time
from pathlib import Path
from contextlib import contextmanager
from websockets.sync.server import serve

ids = itertools.count(int(time.time()))
def uid(name):
    return int(hashlib.sha256(name.encode()).hexdigest()[:12],16)+10000

class Worker:
    def __init__(self, writable):
        self.proc = subprocess.Popen(
            ["powershell.exe","-NoProfile","-NonInteractive","-Command",
             "& ([scriptblock]::Create([IO.File]::ReadAllText((Resolve-Path 'worker.ps1'))))"],
            cwd=Path(__file__).parent, env=dict(os.environ, QQ_ALLOW_SEND=str(int(writable))),
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf8")
    def __call__(self, **request):
        self.proc.stdin.write(json.dumps(request)+"\n")
        self.proc.stdin.flush()
        row=self.proc.stdout.readline()
        if not row: raise RuntimeError("Worker stopped")
        data=json.loads(row)
        if "error" in data: raise RuntimeError(data["error"])
        return data

@contextmanager
def window_guard(worker):
    proc=None
    try:
        try:
            target=worker(op="window")
            proc=subprocess.Popen(
                [sys.executable,"-B","-u",str(Path(__file__).with_name("window_guard.py"))],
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
    def __init__(self, worker, writable=False):
        self.worker,self.writable=worker,writable
        self.lock=threading.RLock()
        self.clients=set()
        self.prev={}
        self.history={}
        self.names={}
        self.session=None
        self.current=None
        self.error=""
    def refresh(self):
        with self.lock:
            self.current=None
            s=self.worker(op="read")
            if self.session is None: self.session=s["session"]
            if self.session!=s["session"]: raise RuntimeError("QQ restarted. Restart bridge.")
            rows=s["rows"]
            self.names={uid(n):n for n in rows if n.strip() and rows.count(n)==1}
            n=s["title"]
            k=uid(n)
            if self.names.get(k)!=n: raise RuntimeError("Select a unique chat in recent list")
            lines=list(s["messages"])
            old=self.prev.get(k,[])
            overlap=next((i for i in range(min(len(old),len(lines)),0,-1)
                          if old[-i:]==lines[:i]),0)
            events=self.history.get(k,[])[-overlap:] if overlap else []
            fresh=[]
            for line in lines[overlap:]:
                e=dict(time=int(time.time()),self_id=10001,post_type="message",
                       message_type="private",sub_type="friend",user_id=k,
                       message_id=next(ids),raw_message=line,sender=dict(user_id=k,nickname=n),
                       message=[dict(type="text",data=dict(text=line))])
                events.append(e)
                if overlap or (k in self.prev and not old): fresh.append(e)
            self.prev[k]=lines
            self.history[k]=events
            self.current=k
            return fresh
    def call(self,a,p):
        if a=="get_login_info": return dict(user_id=10001,nickname="QQMask")
        if a=="get_status": return dict(online=bool(self.current),good=bool(self.current))
        if a=="get_version_info": return dict(app_name="QQMask",app_version="0.2",protocol_version="v11")
        if a=="get_group_list": return []
        if a=="get_friend_list":
            return [dict(user_id=k,nickname=n,remark=n) for k,n in self.names.items()]
        if a=="get_friend_msg_history":
            k=int(p["user_id"])
            if k not in self.names: raise ValueError("Unknown chat")
            return dict(messages=self.history.get(k,[])[-max(1,int(p.get("count",30))):])
        if a in ("send_msg","send_private_msg"):
            if not self.writable: raise ValueError("Read-only mode")
            k=int(p["user_id"])
            if k!=self.current or p.get("message_type","private")!="private":
                raise ValueError("Open the matching chat in QQ first")
            parts=p["message"]
            if isinstance(parts,str): parts=[dict(type="text",data=dict(text=parts))]
            if any(x["type"]!="text" for x in parts): raise ValueError("Text only")
            line="".join(x["data"]["text"] for x in parts)
            if not line.strip() or len(line)>200 or not line.isprintable():
                raise ValueError("Single line, 1-200 printable characters")
            self.worker(op="send",title=self.names[k],session=self.session,text=line)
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
    def auth(ws,req):
        if not secrets.compare_digest(req.headers.get("Authorization",""),"Bearer "+token):
            return ws.respond(401,"Unauthorized")
    return serve(b.handle,"127.0.0.1",port,process_request=auth,origins=[None],max_size=65536)

if __name__=="__main__":
    if "--focus-test" in sys.argv:
        w=Worker(False)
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
    writable="--send" in sys.argv
    token=secrets.token_urlsafe(24)
    w=Worker(writable)
    b=Bridge(w,writable)
    try:
        with server(b,token,3101) as svc, window_guard(w):
            print("ws://127.0.0.1:3101   Token:",token)
            print("QQMask 0.2 focus preview", "SEND ENABLED" if writable else "READ ONLY")
            try:
                b.refresh()
                print("Chats:",len(b.names),"Messages:",len(b.history[b.current]))
            except Exception as e: print(e)
            threading.Thread(target=b.poll,daemon=True).start()
            svc.serve_forever()
    except KeyboardInterrupt:
        pass
    finally: w.proc.terminate()
