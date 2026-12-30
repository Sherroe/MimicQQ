import json
import sys
import threading
from pathlib import Path

from websockets.sync.client import connect
from websockets.exceptions import InvalidStatus

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from bridge import Bridge,server,uid
snapshot=dict(title="测试",rows=["测试","其他","同名","同名"],messages=["一"],session="123")
sent=[]
def fake(**kw):
    if kw["op"]=="read":
        return dict(snapshot, messages=[dict(raw=t, text=t, stamp="", badge="", sender="", mine=False)
                                        for t in snapshot["messages"]])
    sent.append(kw)
b=Bridge(fake)
assert not b.refresh()
with server(b,"abc",0) as s:
    threading.Thread(target=s.serve_forever,daemon=True).start()
    url="ws://127.0.0.1:"+str(s.socket.getsockname()[1])
    try: connect(url)
    except InvalidStatus as e: assert e.response.status_code==401
    else: raise AssertionError()
    with connect(url,additional_headers={"Authorization":"Bearer abc"}) as c:
        def call(a,ok=True,**p):
            c.send(json.dumps(dict(action=a,params=p,echo="X")))
            r=json.loads(c.recv(timeout=2))
            assert r["echo"]=="X" and (r["status"]=="ok")==ok,r
            return r["data"]
        assert call("get_login_info")==dict(user_id=10001,nickname="MimicQQ")
        assert call("get_version_info")["app_name"]=="MimicQQ"
        assert len(call("get_friend_list"))==2
        assert call("get_group_list")==[]
        k=uid("测试")
        assert call("get_friend_msg_history",user_id=k)["messages"][0]["raw_message"]=="一"
        snapshot["messages"].append("二")
        fresh=b.refresh()
        assert len(fresh)==1 and not b.refresh()
        history=call("get_friend_msg_history",user_id=k)["messages"]
        assert fresh==history[-1:] and fresh[0]["raw_message"]=="二"
        snapshot["messages"]=["二","三"]
        assert [e["raw_message"] for e in b.refresh()]==["三"]
        history=call("get_friend_msg_history",user_id=k)["messages"]
        assert [m["raw_message"] for m in history]==["一","二","三"]
        assert history[1]==fresh[0]
        snapshot["messages"]=["无重叠"]
        assert not b.refresh()
        snapshot["messages"]=[]
        assert not b.refresh()
        snapshot["messages"]=["恢复"]
        assert [e["raw_message"] for e in b.refresh()]==["恢复"]
        call("send_msg",False,user_id=uid("其他"),message="测试")
        call("send_msg",False,user_id=k,message=[dict(type="image")])
        call("send_msg",False,user_id=k,message="a\nb")
        call("send_msg",user_id=k,message=[dict(type="text",data=dict(text="测试Hello"))])
        assert len(sent)==1 and sent[0]["text"]=="测试Hello"
    s.shutdown()
print("PASS: mock OneBot + loopback WebSocket")
