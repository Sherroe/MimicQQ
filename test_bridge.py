import threading,json
from websockets.sync.client import connect
from websockets.exceptions import InvalidStatus
from bridge import Bridge,server,uid
snapshot=dict(title="测试",rows=["测试","其他","同名","同名"],messages=["一"],session="123")
sent=[]
def fake(**kw):
    if kw["op"]=="read":return snapshot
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
        assert call("get_login_info")["user_id"]
        assert len(call("get_friend_list"))==2
        assert call("get_group_list")==[]
        k=uid("测试")
        assert call("get_friend_msg_history",user_id=k)["messages"][0]["raw_message"]=="一"
        snapshot["messages"].append("二")
        assert len(b.refresh())==1 and not b.refresh()
        call("send_msg",False,user_id=k,message="测试")
        b.writable=True
        call("send_msg",False,user_id=uid("其他"),message="测试")
        call("send_msg",False,user_id=k,message=[dict(type="image")])
        call("send_msg",False,user_id=k,message="a\nb")
        call("send_msg",user_id=k,message=[dict(type="text",data=dict(text="测试Hello"))])
        assert len(sent)==1 and sent[0]["text"]=="测试Hello"
    s.shutdown()
print("PASS: mock OneBot + loopback WebSocket")
