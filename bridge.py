"""Shared QQ desktop bridge and local OneBot v11 adapter."""
import hashlib, itertools, json, os, re, secrets, subprocess, sys, threading, time
from collections import Counter, OrderedDict
from dataclasses import dataclass
from pathlib import Path
from contextlib import contextmanager

APP_NAME = "MimicQQ"
APP_VERSION = "0.4.0"
RESTORE_TOOL = "RestoreQQ.exe" if os.environ.get("MIMICQQ_PORTABLE") == "1" else "RestoreQQ.cmd"
MAX_CHATS, PER_CHAT, MAX_MESSAGES, MAX_BYTES = 500, 500, 20_000, 50*1024*1024
LATEST_OFFSET = 99.99999
ids = itertools.count(int(time.time()))
def uid(name):
    return int(hashlib.sha256(name.encode()).hexdigest()[:12],16)+10000

def chat_text(text):
    """Normalize only line endings, preserving blank lines and indentation."""
    if not isinstance(text, str):
        raise ValueError("Expected text")
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    if len(text) > 200 or "\ufffc" in text or not text.replace("\n", "").isprintable():
        raise ValueError("Expected up to 200 printable characters or line breaks")
    return text

@dataclass(slots=True)
class Message:
    id: int
    time: int
    raw: str
    display: dict
    size: int
    row_id: str = ""
    pictures: tuple = ()
    videos: tuple = ()
    item_id: str = ""
    page_offset: float | None = None

    def same_media(self, row):
        return (self.pictures==tuple(row.get("pictures",()))
                and self.videos==tuple(row.get("videos",())))

    def onebot(self, key, name):
        return dict(time=self.time, self_id=10001, post_type="message",
                    message_type="private", sub_type="friend", user_id=key,
                    message_id=self.id, raw_message=self.raw,
                    sender=dict(user_id=key, nickname=name),
                    message=[dict(type="text", data=dict(text=self.raw))])

def matching_rows(previous, records, shared, known_text=()):
    """Bodies already align. Require evidence before accepting changes in QQ's labels."""
    anchors=set()
    required=0
    for message,row in zip(previous,records):
        row_id=row.get("rowId","")
        same_row=bool(row_id and row_id==message.row_id)
        if not same_row and (row_id in shared or message.row_id in shared):
            return False  # A still-live row is aligned to a different occurrence.
        old=message.display
        if message.item_id and row.get("itemId"):
            if message.item_id!=row["itemId"]: return False
            if old["mine"]==row["mine"] and old.get("parts")==row.get("parts"):
                continue
        preview=message.display.get("preview") or row.get("preview")
        if same_row and preview:
            # A placeholder can acquire its body on a later UIA read.
            continue
        same_media=message.same_media(row)
        if message.raw==row["raw"] and same_media:
            # Avatar labels are display metadata and do not appear in raw.
            # Equal bodies from different people are not a history overlap.
            if not same_row and old["sender"] and row["sender"] and old["sender"]!=row["sender"]:
                return False
            if preview and row_id and message.row_id:
                # Two identical labels alone cannot identify different files, etc.
                required=max(required,1)
            elif not preview and not message.pictures and not message.videos:
                anchors.add(message.raw)
            continue
        # An explicit nickname can replace the avatar label on a live row.
        if (same_row and same_media and old["mine"]==row["mine"]
                and old.get("parts")==row.get("parts")):
            continue
        if (old["mine"]!=row["mine"] or old["badge"]!=row["badge"]
                or old["stamp"] and row["stamp"] and old["stamp"]!=row["stamp"]):
            return False
        # QQ sometimes publishes a prefix before the full group nickname.
        a,b=old["sender"],row["sender"]
        if not (a.startswith(b) or b.startswith(a)):
            return False
        if not same_row:
            # Rebuilt images alone need a text anchor. A partial name or
            # missing timestamp needs two distinct unchanged text messages.
            required=max(required,1 if message.raw==row["raw"] else 2)
    if len(anchors)<required:
        anchors.update(known_text)
    return len(anchors)>=required


def merge_badge(previous, current):
    """QQ can publish the level and the title in separate reads of one header."""
    if not current or not previous or current==previous:
        return current or previous
    def split(label):
        level=re.match(r"^LV\.?\s*\d+(?=\s|$)",label,re.I)
        return (level[0],label[level.end():].strip()) if level else ("",label)
    old_level,old_title=split(previous)
    level,title=split(current)
    return f"{level or old_level} {title or old_title}".strip()


def unique_positions(values):
    """A repeated ID cannot identify a particular occurrence."""
    positions = {}
    for i, value in enumerate(values):
        if value:
            positions[value] = None if value in positions else i
    return positions


def identity_matches(previous, records, old, new):
    """Map incoming indices to cached indices, preferring unique QQ item IDs."""
    items = unique_positions(m.item_id for m in previous)
    matches = {}
    for item, j in unique_positions(r.get("itemId") for r in records).items():
        i = items.get(item)
        if i is not None and j is not None:
            matches[j] = i

    def ordered(pairs):
        indices = [pairs[j] for j in sorted(pairs)]
        return all(i < k for i,k in zip(indices,indices[1:]))

    if not ordered(matches):
        return {}
    if len(matches) == min(len(previous),len(records)):
        return matches

    # UIA can recycle runtime IDs. Never let one override a QQ item match.
    rows = unique_positions(m.row_id for m in previous)
    live = {}
    taken = set(matches.values())
    for row, j in unique_positions(r.get("rowId") for r in records).items():
        i = rows.get(row)
        if i is None or j is None or j in matches or i in taken:
            continue
        if previous[i].item_id and records[j].get("itemId"):
            continue
        if old[i] == new[j]:
            live[j] = i
    combined = matches | live
    return combined if ordered(combined) else matches


def align_messages(previous, records, older):
    """Return the old slice covered by this page and its new-to-old row matches."""
    shared={m.row_id for m in previous if m.row_id}.intersection(r.get("rowId") for r in records)
    previews=shared.intersection(
        {m.row_id for m in previous if m.display.get("preview")} |
        {r.get("rowId") for r in records if r.get("preview")})
    old=[m.row_id if m.row_id in previews else
         (m.display["text"],len(m.pictures),len(m.videos)) for m in previous]
    new=[r["rowId"] if r.get("rowId") in previews else
         (r["text"],len(r.get("pictures",())),len(r.get("videos",()))) for r in records]

    matches = identity_matches(previous, records, old, new)
    if matches:
        # Already aligned plain text still supplies evidence for neighboring
        # rows whose runtime IDs changed (notably images without item IDs).
        known_text = {previous[i].raw for j,i in matches.items()
                      if previous[i].raw == records[j]["raw"]
                      and not (previous[i].pictures or previous[i].videos
                               or previous[i].display.get("preview") or records[j].get("preview"))}

        def extend(j, i, step, limit):
            # Validate a whole run together: partial names and rebuilt images
            # may need the neighboring unchanged text as evidence.
            pairs = []
            for _ in range(limit):
                j += step
                i += step
                if old[i] != new[j]:
                    break
                if previous[i].item_id and records[j].get("itemId"):
                    break  # All reliable item matches are already accounted for.
                pairs.append((j,i))
            if pairs and matching_rows([previous[i] for _,i in pairs],
                                       [records[j] for j,_ in pairs],shared,known_text):
                matches.update(pairs)
                return len(pairs)
            return 0

        # Inside two ordered anchors the live page is authoritative, even
        # when a row disappeared or was inserted. Keep both off-page ends.
        bounds = [(-1,-1), *sorted(matches.items()), (len(new),len(old))]
        for (j0,i0),(j1,i1) in zip(bounds,bounds[1:]):
            gap = min(j1-j0,i1-i0)-1
            if gap and j0 >= 0:
                gap -= extend(j0,i0,1,gap)
            if gap and j1 < len(new):
                extend(j1,i1,-1,gap)
        return min(matches.values()), max(matches.values())+1, matches

    # With no reliable ordering, retain the conservative contiguous overlap.
    start=-len(new) if older else len(old)
    best=0
    offsets=range(1-len(new),len(old))
    for i in offsets if older else reversed(offsets):
        left,right=max(0,i),min(len(old),i+len(new))
        if right-left>best and old[left:right]==new[left-i:right-i]:
            if not matching_rows(previous[left:right],records[left-i:right-i],shared):
                continue
            start,best=i,right-left
            if best==min(len(old),len(new)): break
    left=max(0,start)
    right=min(len(old),start+len(new))
    return left,right,{i-start:i for i in range(left,right)}


def merge_messages(previous, records, older, page_offset=None):
    """Refresh a window of history and report only additions beyond the old tail."""
    if not records:
        return previous, []
    left,right,matches=align_messages(previous,records,older)
    last_match=max(matches,default=-1)
    # A withdrawn tail has no later common row to bound the change. Only
    # replace it when QQ reports the bottom and supplies a new identified tail.
    if (matches and right<len(previous) and not older
            and page_offset is not None and page_offset>=LATEST_OFFSET
            and last_match+1<len(records)
            and all(row.get("itemId") for row in records[last_match:])
            and previous[right-1].item_id==records[last_match]["itemId"]):
        right=len(previous)
    merged=previous[:left]
    at_tail=right==len(previous) and not older
    fresh=[]
    for j,row in enumerate(records):
        display={key:row[key] for key in ("stamp","badge","sender","text","mine")}
        if row.get("preview"):
            display["preview"]=True
        if j in matches:
            prior=previous[matches[j]]
            header=prior.display
            same_item=prior.item_id and prior.item_id==row.get("itemId")
            same_row=prior.row_id and prior.row_id==row.get("rowId")
            same_parts=header["mine"]==row["mine"] and header.get("parts")==row.get("parts")
            changed=not prior.same_media(row) and not (same_item and same_parts)
            # History overlap alone does not identify an author's header.
            if ((same_item or same_row) and same_parts and not changed and header["text"]==row["text"]
                    and not (header["stamp"] and row["stamp"] and header["stamp"]!=row["stamp"])
                    and not (header["sender"] and row["sender"] and header["sender"]!=row["sender"])):
                display["sender"]=row["sender"] or header["sender"]
                display["badge"]=merge_badge(header["badge"],row["badge"])
            msg=Message(next(ids) if changed else prior.id,prior.time,row["raw"],display,0)
        else:
            msg=Message(next(ids),int(time.time()),row["raw"],display,0)
            if at_tail and j>last_match: fresh.append(msg)
        msg.row_id=row.get("rowId","")
        msg.item_id=row.get("itemId","")
        msg.size=len(msg.row_id)+len(msg.item_id)+len(msg.raw.encode())
        msg.size+=sum(len(t.encode()) for t in display.values() if isinstance(t,str))
        if row.get("pictures") or row.get("videos"):
            msg.pictures=tuple(row.get("pictures",()))
            msg.page_offset=page_offset
            msg.videos=tuple(row.get("videos",()))
            msg.size+=sum(map(len,msg.pictures+msg.videos))
        if row.get("parts"):
            display["parts"]=row["parts"]
            msg.size+=len(json.dumps(display["parts"]))
            if row.get("quoteCount"):
                display["quoteCount"]=row["quoteCount"]
        merged.append(msg)
    merged.extend(previous[right:])
    return merged,fresh


class AttachmentError(RuntimeError):
    def __init__(self, message, phase, line):
        super().__init__(message)
        self.phase = phase
        self.line = line


class Worker:
    def __init__(self, *, web_caption=""):
        powershell = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
        self.proc = subprocess.Popen(
            [str(powershell),"-NoProfile","-NonInteractive","-Command",
             "& ([scriptblock]::Create([IO.File]::ReadAllText((Resolve-Path 'worker.ps1'))))"],
            cwd=Path(__file__).parent, env=dict(os.environ, QQ_WEB_CAPTION=web_caption),
            creationflags=subprocess.CREATE_NO_WINDOW if web_caption or sys.stderr is None else 0,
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
        if "error" in data:
            if request.get("op") == "attachment" and "phase" in data:
                raise AttachmentError(data["error"], data["phase"], data.get("line"))
            raise RuntimeError(data["error"])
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
        except (OSError,RuntimeError) as exc:
            if os.environ.get("MIMICQQ_PORTABLE")=="1":
                # The launcher translates startup failures without exposing worker output.
                raise SystemExit(21 if str(exc)=="Open exactly one official QQ main window" else 22)
            print("[Window] Could not start. Check QQ and restart the bridge.",file=sys.stderr)
        yield
    finally:
        if proc:
            try: proc.stdin.close()
            except OSError: pass
            try: proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                print(f"[Window] Check QQ or run {RESTORE_TOOL}.",file=sys.stderr)

class Bridge:
    def __init__(self, worker):
        self.worker=worker
        self.lock=threading.RLock()
        self.clients=set()
        self.history={}
        self.thumbnails=OrderedDict()
        self.names={}
        self.unread={}
        self.session=None
        self.current=None
        self.contacts_only=False
        self.error=""
        self.positions={}
        self.visible=set()
        self.first=self.last=None
        self.offset=None
        self.payload=0
        self.empty=set()

    def update_unread(self, rows, unread):
        # Counts are aligned with this read's rows, never with the sorted client list.
        if not isinstance(unread,list) or len(unread)!=len(rows):
            return
        occurrences=Counter(rows)
        for name,count in zip(rows,unread):
            key=uid(name)
            if (occurrences[name]!=1 or self.names.get(key)!=name
                    or type(count) is not int or count<0):
                continue
            if count:
                self.unread[key]=count
            else:
                self.unread.pop(key,None)

    def remember_contacts(self, rows, position, *, active=None, prepend=False, unread=None):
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
        self.unread={k:v for k,v in self.unread.items() if k in self.names}
        self.update_unread(rows,unread)
        self.empty.intersection_update(self.names)
        for k in list(self.history):
            if k not in self.names:
                self.payload-=sum(m.size for m in self.history.pop(k))
        return set(page)

    def sync(self, direction=None, interrupt=None):
        with self.lock:
            if direction:
                k=self.current
                if k is None and not (self.contacts_only and direction in ("contacts","previous")):
                    raise RuntimeError("No active chat")
                req=dict(op="page", direction=direction, title=self.names.get(k), session=self.session)
                if direction in ("contacts","previous"):
                    before=direction=="previous"
                    position=self.first if before else self.last
                    page=self.worker(**req,position=position or 0)
                    self.remember_contacts(page["rows"],page["position"],active=k,prepend=before,
                                           unread=page.get("unread"))
                    if k is not None and k not in self.names:
                        self.current=None
                        raise RuntimeError("Select a unique chat in recent list")
                    return []
                s=self.worker(**req)
                if s["title"]!=self.names[k]: raise RuntimeError("Chat changed")
            else:
                # Only a successful read may authorize opening the first chat.
                # A missing current chat after a worker error is not sufficient.
                self.contacts_only=False
                if interrupt is not None and self.current is not None:
                    try:
                        s=self.worker(op="read",background=True,interrupt=interrupt)
                    except RuntimeError as exc:
                        if str(exc)=="Poll interrupted": return []
                        self.current=None
                        raise
                    if (s.get("unchanged") and s["session"]==self.session
                            and s["title"]==self.names[self.current]):
                        self.update_unread(s.get("rows",[]),s.get("unread"))
                        return []
                    self.current=None
                    if s.get("unchanged"): raise RuntimeError("Chat changed")
                else:
                    self.current=None
                    s=self.worker(op="read")
            if self.session is None: self.session=s["session"]
            if self.session!=s["session"]: raise RuntimeError("QQ restarted. Restart bridge.")
            n=s["title"]
            if n is None:
                if direction or s.get("contactsOnly") is not True:
                    raise RuntimeError("Open a chat first")
                self.visible=self.remember_contacts(s["rows"],s.get("position"),unread=s.get("unread"))
                self.offset=None
                self.contacts_only=True
                return []
            k=uid(n)
            self.visible=self.remember_contacts(s["rows"],s.get("position"),active=k,unread=s.get("unread"))
            if self.names.get(k)!=n: raise RuntimeError("Select a unique chat in recent list")
            self.offset=s.get("offset")
            records=s["messages"]
            previous=self.history.get(k,[])
            older=direction=="older" or (not direction and self.offset is not None and 0<=self.offset<LATEST_OFFSET)
            messages,fresh=merge_messages(previous,records,older,self.offset)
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

    def view_media(self, key, message_id, index, kind, *, thumbnail=False):
        with self.lock:
            if (kind not in ("picture","video") or type(key) is not int or key!=self.current or type(message_id) is not int
                    or type(index) is not int):
                raise ValueError("Invalid media request")
            msg=next((m for m in self.history.get(key,()) if m.id==message_id),None)
            if not msg or not msg.row_id:
                raise ValueError("Message unavailable")
            items=msg.videos if kind=="video" else msg.pictures
            if not 0<=index<len(items):
                raise ValueError("Media unavailable")
            request=dict(title=self.names[key],session=self.session,
                         rowId=msg.row_id,mediaId=items[index],index=index,
                         parts=msg.display["parts"],mine=msg.display["mine"])
            if not thumbnail:
                return self.worker(op=kind,**request)
            request.update(op="thumbnail",kind=kind)
            if not msg.item_id:
                return self.worker(**request)
            # Only reuse thumbnails requested in this session for an exact history entry.
            cache_key=(self.session,key,msg.id,msg.item_id,kind,index)
            if cache_key in self.thumbnails:
                self.thumbnails.move_to_end(cache_key)
                return dict(jpeg=self.thumbnails[cache_key])
            result=self.worker(**request,itemId=msg.item_id,position=msg.page_offset)
            jpeg=result.get("jpeg")
            if isinstance(jpeg,str) and 0<len(jpeg)<=256*1024:
                self.thumbnails[cache_key]=jpeg
                if len(self.thumbnails)>32:
                    self.thumbnails.popitem(last=False)
            return result

    def send_attachment(self, key, kind, path, source="picker", text="", additional=()):
        """Only the local client supplies a staged file, never a OneBot path."""
        with self.lock:
            text = chat_text(text)
            if (type(key) is not int or key != self.current or key not in self.names
                    or not self.session or kind not in ("image", "file")
                    or source not in ("picker", "paste") or not path.is_file()
                    or additional and (kind != "image" or source != "paste" or len(additional) > 19
                                       or not all(item.is_file() for item in additional))):
                raise ValueError("Attachment target unavailable")
            batch = {"additional":[str(item) for item in additional]} if additional else {}
            return self.worker(op="attachment", title=self.names[key], session=self.session,
                               kind=kind, path=str(path), source=source, text=text, **batch)

    def send_text(self, key, text, *, multiline=False, reply_to=None):
        with self.lock:
            if key is None or key != self.current:
                raise ValueError("Open the matching chat in QQ first")
            text = chat_text(text)
            if not text.strip() or (not multiline and "\n" in text):
                raise ValueError("Invalid message text")
            if reply_to is not None:
                # Only the local history supplies QQ IDs and expected content.
                msg=next((m for m in self.history.get(key,()) if m.id==reply_to),None)
                if (not multiline or type(reply_to) is not int or not msg
                        or not re.fullmatch(r"[0-9]{15,22}",msg.item_id)):
                    raise RuntimeError("Reply expired")
                source=msg.display
                self.worker(op="reply",title=self.names[key],session=self.session,text=text,
                            itemId=msg.item_id,mine=source["mine"],body=source["text"],
                            parts=source.get("parts"))
                return
            self.worker(op="send",title=self.names[key],session=self.session,text=text)

    def call(self,a,p):
        if a=="get_login_info": return dict(user_id=10001,nickname=APP_NAME)
        if a=="get_status": return dict(online=bool(self.current),good=bool(self.current))
        if a=="get_version_info": return dict(app_name=APP_NAME,app_version=APP_VERSION,protocol_version="v11")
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
            print(APP_NAME, APP_VERSION, "| VS Code")
            try:
                b.sync()
                print("Chats:",len(b.names),"Messages:",len(b.history[b.current]))
            except Exception as e: print(e)
            threading.Thread(target=b.poll,daemon=True).start()
            svc.serve_forever()
    except KeyboardInterrupt:
        pass
    finally: w.proc.terminate()
