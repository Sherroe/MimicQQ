"""No desktop interaction. Test the local HTTP client with a simulated QQ."""
import json
import sys
import threading
import unittest
from http.client import HTTPConnection
from pathlib import Path
from urllib.parse import quote
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from bridge import AttachmentError, Bridge, uid
from chat import Client, MAX_ATTACHMENT, check_attachment, launch, main, server


class Fake:
    def __init__(self):
        self.title = "A"
        self.calls = []
        self.reads = 0
        self.messages = [self.row("<test>")]

    @staticmethod
    def row(text, mine=False, stamp="", badge="", sender=""):
        return dict(raw=" ".join(filter(None, (stamp,badge,sender,text))), text=text,
                    mine=mine, stamp=stamp, badge=badge, sender=sender)

    def __call__(self, op, **args):
        if op == "read":
            self.reads += 1
            return dict(title=self.title, rows=["A","B","C","C"], messages=self.messages, session="1")
        self.calls.append(op)
        if op == "open":
            assert args["previous"] == self.title
            self.title = args["title"]
            return dict(opened=True,title=self.title,session="1")


class Tests(unittest.TestCase):
    @patch.dict("os.environ", MIMICQQ_PORTABLE="1")
    def test_portable_startup_errors(self):
        with patch("chat.find_browser", return_value=None), patch("chat.Worker") as worker:
            with self.assertRaises(SystemExit) as missing:
                main([])
            self.assertEqual(missing.exception.code, 23)
            worker.assert_not_called()
        for message, code in (("Open exactly one official QQ main window", 21), ("Worker stopped", 22)):
            with patch("chat.find_browser", return_value=True), patch("chat.Worker") as worker, \
                    patch("chat.launch") as launch_window, self.assertRaises(SystemExit) as stopped:
                worker.return_value.side_effect = RuntimeError(message)
                main([])
            self.assertEqual(stopped.exception.code, code)
            launch_window.assert_not_called()
            worker.return_value.proc.terminate.assert_called_once()

    def test_chat_window_size(self):
        for available in ([True], [False, True]):
            with patch.object(Path, "is_file", side_effect=available), patch("chat.subprocess.Popen") as popen, \
                    patch("chat.threading.Thread") as task:
                launch("http://localhost/", "MimicQQ test")
                task.return_value.start.assert_called_once()
                self.assertEqual(popen.call_args.args[0][1:], ["--window-size=1200,800", "--app=http://localhost/"])

    def test_window_guard_lifecycle(self):
        with patch("chat.Worker") as worker, patch("chat.window_guard") as guard, \
                patch("chat.launch"), patch("chat.server") as http:
            def running():
                guard.return_value.__enter__.assert_called_once()
                guard.return_value.__exit__.assert_not_called()
            http.return_value.__enter__.return_value.serve_window.side_effect = running
            main([])
            caption = http.call_args.args[0].caption
            self.assertRegex(caption, r"^MimicQQ [a-f0-9]{10}$")
            self.assertEqual(worker.call_args.kwargs["web_caption"], caption)
            guard.assert_called_once_with(worker.return_value)
            guard.return_value.__exit__.assert_called_once()
            worker.return_value.proc.terminate.assert_called_once()
            worker.return_value.proc.wait.assert_called_once()

    def setUp(self):
        self.fake = Fake()
        self.bridge = Bridge(self.fake)
        self.client = Client(self.bridge)

    def test_unknown_chat_blocked(self):
        state = self.client.request(dict(op="state"))
        self.assertEqual(state["current"], uid("A"))
        self.assertEqual(len(state["chats"]), 2)
        for op in ("open", "send"):
            with self.assertRaises(ValueError):
                self.client.request(dict(op=op, id=uid("C"), text="hello"))
        self.assertEqual(self.fake.calls, [])

    def test_start_without_selection_then_open_paged_contact(self):
        initial=dict(session="1", title=None, contactsOnly=True, rows=["A","B"], unread=[3,0],
                     messages=[], offset=None, position=20)
        with patch.object(self.bridge,"worker",return_value=initial) as worker:
            state=self.client.request(dict(op="state"))
            worker.assert_called_once_with(op="read")
            self.assertEqual(state["error"],"")
            self.assertIsNone(state["selected"])
            self.assertIsNone(state["current"])
            self.assertFalse(state["messages"])
            self.assertFalse(self.bridge.history)
            self.assertEqual(state["pages"],["previous","contacts"])
            self.assertEqual(state["chats"][0],dict(id=uid("A"),name="A",unread=3))
            for op in ("send","reply","picture","thumbnail","video","page"):
                with self.assertRaises(ValueError):
                    self.client.request(dict(op=op,id=uid("A"),text="test",direction="older"))
            self.assertEqual(worker.call_count,1)
            worker.return_value=dict(rows=["D"],unread=[7],position=100)
            page=self.client.request(dict(op="page",direction="contacts",id=None))
            worker.assert_called_with(op="page",direction="contacts",session="1",title=None,position=20)
            self.assertEqual(page["chats"][-1]["unread"],7)
            worker.return_value=dict(opened=True,title="D",session="1")
            opened=self.client.request(dict(op="open",id=uid("D")))
            worker.assert_called_with(op="open",session="1",previous=None,title="D",position=100)
            self.assertTrue(opened["ok"])
            self.assertEqual(opened["state"]["current"],uid("D"))
            self.assertFalse(self.bridge.contacts_only)
            worker.return_value=dict(session="1",title="D",rows=["D"],messages=[self.fake.row("hello")])
            state=self.client.request(dict(op="state",id=uid("D")))
            self.assertEqual(state["messages"][0]["text"],"hello")

    def test_failed_read_cannot_authorize_first_open(self):
        initial=dict(session="1",title=None,contactsOnly=True,rows=["A"],messages=[])
        with patch.object(self.bridge,"worker",side_effect=[initial,RuntimeError("QQ window changed")]) as worker:
            self.client.request(dict(op="state"))
            self.assertTrue(self.client.request(dict(op="state"))["error"])
            for op in ("page","open"):
                with self.assertRaises(ValueError):
                    self.client.request(dict(op=op,direction="contacts",id=uid("A")))
            self.assertEqual(worker.call_count,2)

    def test_switch_and_send(self):
        self.client.request(dict(op="state"))
        send = dict(op="send", id=uid("B"), text="hello")
        with self.assertRaises(ValueError):
            self.client.request(send)
        opened = self.client.request(dict(op="open", id=uid("B")))
        self.assertEqual(self.fake.reads, 1)
        self.assertTrue(opened["refresh"])
        self.assertEqual(opened["state"]["current"], uid("B"))
        self.assertEqual(opened["state"]["messages"], [])
        self.assertEqual(self.client.request(dict(op="state"))["messages"][0]["text"], "<test>")
        for text in ("", "\n \n", "a\tb", "a\0b", "\ufffc", "x"*199+"\nb", ["not text"]):
            with self.assertRaises(ValueError):
                self.client.request(dict(send, text=text))
        self.client.request(send)
        self.assertEqual(self.fake.calls, ["open", "send"])
        with patch.object(self.bridge, "worker") as worker:
            self.client.request(dict(send, text="第一行\r\n\r\n  第二行 🙂"))
            worker.assert_called_once_with(op="send", session="1", title="B", text="第一行\n\n  第二行 🙂")
            worker.side_effect = RuntimeError("Clipboard unavailable")
            stopped = self.client.request(dict(send, text="first\nlast"))
            self.assertFalse(stopped["ok"])
            self.assertIn("尚未粘贴", stopped["problem"])
            for reason in ("Incomplete or conflicting QQ draft. Check manually.",
                           "Send button unavailable", "Lost focus. Check QQ draft before continuing."):
                worker.side_effect = RuntimeError(reason)
                stopped = self.client.request(dict(send, text="first\nlast"))
                self.assertFalse(stopped["ok"])
                self.assertIn("未点击发送", stopped["problem"])
            worker.side_effect = RuntimeError("Delivery uncertain. Check QQ before retry.")
            with self.assertRaises(RuntimeError):
                self.client.request(send)
        self.fake.messages.append(self.fake.row("hello"))
        state = self.client.request(dict(op="state"))
        self.assertFalse(state["messages"][-1]["mine"])
        self.fake.messages.append(self.fake.row("hello", mine=True))
        self.assertTrue(self.client.request(dict(op="state"))["messages"][-1]["mine"])

    def test_group_fields_and_history(self):
        row = self.fake.row("same", True, "12:15", "LV.2 Admin", "A B")
        self.fake.messages = [row, self.fake.row("same", sender="C")]
        first, second = self.client.request(dict(op="state"))["messages"]
        self.assertEqual(first, dict(id=first["id"], text="same", mine=True,
                                     stamp="12:15", badge="LV.2 Admin", sender="A B"))
        self.assertEqual(second["badge"], "")
        self.assertFalse(second["mine"])
        self.assertEqual(self.bridge.history[uid("A")][0].onebot(1,"A")["raw_message"], row["raw"])
        row["mine"] = False
        refreshed = self.client.request(dict(op="state"))["messages"][0]
        self.assertEqual(refreshed, dict(first, mine=False))

    def test_received_quote_keeps_parts_without_media(self):
        parts=["[引用]","Alice","Hi @Bob","@Alice","Thanks"]
        row=dict(self.fake.row(" ".join(parts)),rowId="r",preview=True,parts=parts,quoteCount=3)
        self.fake.messages=[row]
        msg,=self.client.request(dict(op="state"))["messages"]
        self.assertEqual(msg["parts"][:msg["quoteCount"]],parts[:3])
        self.assertEqual(msg["parts"][msg["quoteCount"]:],parts[3:])
        self.assertEqual(msg["text"],row["text"])
        self.assertEqual(self.bridge.history[uid("A")][0].raw,row["raw"])

    def test_native_reply_never_falls_back_to_send(self):
        self.fake.messages=[dict(self.fake.row("same"),rowId=str(i),itemId=str(10**17+i))
                            for i in range(2)]+[self.fake.row("missing id")]
        rows=self.client.request(dict(op="state"))["messages"]
        self.assertNotIn("itemId",rows[1])
        action=dict(op="reply",id=uid("A"),message=rows[1]["id"],text="ok\nthanks",itemId="forged")
        with patch.object(self.bridge,"worker") as worker:
            for override in (dict(message=-1),dict(message=rows[2]["id"])):
                self.assertFalse(self.client.request(action|override)["ok"])
            for override in (dict(message=None),dict(message=True),dict(id=uid("B")),dict(text=" ")):
                with self.assertRaises(ValueError):
                    self.client.request(action|override)
            worker.assert_not_called()
            self.assertTrue(self.client.request(action)["ok"])
            worker.assert_called_once_with(op="reply",title="A",session="1",itemId=str(10**17+1),
                                           body="same",mine=False,parts=None,text="ok\nthanks")
            worker.side_effect=RuntimeError("Reply mismatch")
            self.assertIn("引用",self.client.request(action)["problem"])
            self.assertEqual(worker.call_count,2)
            self.assertEqual(worker.call_args.kwargs["op"],"reply")
            worker.side_effect=RuntimeError("Reply author mismatch")
            stopped=self.client.request(action)
            self.assertFalse(stopped["ok"])
            self.assertIn("原消息作者",stopped["problem"])
            self.assertIn("未点击发送",stopped["problem"])
            self.assertEqual(worker.call_count,3)

    def test_picture_targets_and_stale_requests(self):
        def picture(row, *ids):
            return dict(self.fake.row(""),raw="[图片]"*len(ids),rowId=row,
                        pictures=list(ids),parts=list(range(len(ids))))
        self.fake.messages=[picture("a","11"),picture("b","22"),picture("c","33","44")]
        rows=self.client.request(dict(op="state"))["messages"]
        self.assertEqual(rows[-1]["parts"],[0,1])
        self.assertNotIn("pictures",rows[-1])
        for message in rows:
            self.assertNotIn("rowId",message)
        self.fake.messages=self.fake.messages[1:]+[picture("d","55")]
        new=self.client.request(dict(op="state"))["messages"]
        self.assertEqual(new[:3],rows)
        self.assertEqual(len(new),4)
        action=dict(op="picture",id=uid("A"),message=rows[2]["id"],index=1)
        with patch.object(self.bridge,"worker",return_value=dict(opened=True)) as worker:
            for override in (dict(id=uid("B")),dict(index=-1),dict(index=2),
                             dict(index=True),dict(message=-1),dict(message="c")):
                self.assertFalse(self.client.request(action|override)["ok"])
            worker.assert_not_called()
            self.assertTrue(self.client.request(action)["ok"])
            worker.assert_called_once_with(op="picture",title="A",session="1",rowId="c",
                                           mediaId="44",index=1,parts=[0,1],mine=False)
            worker.return_value=dict(opened=False)
            self.assertFalse(self.client.request(action)["ok"])
            self.assertEqual(worker.call_count,2)
        self.assertFalse(self.client.interactive.is_set())
        self.fake.messages.append(self.fake.row("anchor"))
        first=self.client.request(dict(op="state"))["messages"]
        self.fake.messages[0]=picture("new","66")
        self.fake.messages[1]=picture("new2","77","88")
        self.fake.messages[2]=picture("new3","99")
        rebuilt=self.client.request(dict(op="state"))["messages"]
        self.assertEqual(len(first),len(rebuilt))
        self.assertEqual(first[-1],rebuilt[-1])
        self.assertNotEqual(first[-2]["id"],rebuilt[-2]["id"])
        self.assertFalse(self.client.request(action)["ok"])

    def test_thumbnail_uses_live_picture_only(self):
        self.fake.messages=[dict(self.fake.row(""),raw="[图片][图片]",rowId="r",
                                 pictures=["first","second"],parts=[0,1])]
        row=self.client.request(dict(op="state"))["messages"][0]
        action=dict(op="thumbnail",id=uid("A"),message=row["id"],index=1)
        with patch.object(self.bridge,"worker",return_value=dict(jpeg="test",extra="private")) as worker:
            for bad in (dict(id=uid("B")),dict(index=-1),dict(index=2),dict(index=True),dict(message=-1)):
                self.assertEqual(self.client.request(action|bad),dict(ok=False))
            worker.assert_not_called()
            self.assertEqual(self.client.request(action),dict(ok=True,jpeg="test"))
            worker.assert_called_once_with(op="thumbnail",kind="picture",title="A",session="1",rowId="r",
                                           mediaId="second",index=1,parts=[0,1],mine=False)
            worker.side_effect=RuntimeError("Media moved")
            self.assertEqual(self.client.request(action),dict(ok=False))
        self.assertNotIn("jpeg",self.client.request(dict(op="state"))["messages"][0])

    def test_old_thumbnail_after_rebuild_and_page_change(self):
        item="1234567890123456789"
        image=dict(self.fake.row(""),raw="[图片]",rowId="r",pictures=["pic"],parts=[0],itemId=item)
        self.fake.messages=[image]
        row=self.client.request(dict(op="state"))["messages"][0]
        self.assertNotIn("itemId",row)
        action=dict(op="thumbnail",id=uid("A"),message=row["id"],index=0)
        with patch.object(self.bridge,"worker",return_value=dict(jpeg="cached")) as worker:
            self.assertEqual(self.client.request(action),dict(ok=True,jpeg="cached"))
            self.assertEqual(worker.call_args.kwargs["itemId"],item)
        image.update(rowId="new",pictures=["rebuilt"])
        self.assertEqual(self.client.request(dict(op="state"))["messages"],[row])
        self.fake.messages=[self.fake.row("newer")]
        self.client.request(dict(op="state"))
        with patch.object(self.bridge,"worker") as worker:
            self.assertEqual(self.client.request(action),dict(ok=True,jpeg="cached"))
            worker.assert_not_called()
        self.bridge.history[uid("A")].clear()
        self.assertEqual(self.client.request(action),dict(ok=False))

    def test_reopen_same_picture_after_label_change(self):
        row=dict(self.fake.row("",sender="member"),raw="member [图片]",
                 rowId="r",pictures=["pic"],parts=[0])
        self.fake.messages=[row]
        records=self.client.request(dict(op="state"))["messages"]
        action=dict(op="picture",id=uid("A"),message=records[0]["id"],index=0)
        with patch.object(self.bridge,"worker",return_value=dict(opened=True)) as worker:
            self.assertTrue(self.client.request(action)["ok"])
            before=worker.call_args
        row.update(raw="alias [图片]",sender="alias")
        updated=self.client.request(dict(op="state"))["messages"]
        self.assertEqual(updated,[dict(records[0],sender="alias")])
        with patch.object(self.bridge,"worker",return_value=dict(opened=True)) as worker:
            self.assertTrue(self.client.request(action)["ok"])
            self.assertEqual(worker.call_args,before)

    def test_video_cover_and_picture_with_same_index(self):
        parts=[0,{"video":0}]
        row=dict(self.fake.row(""),raw="[图片][视频]",rowId="mixed",itemId="1234567890123456789",
                 pictures=["p"],videos=["v"],parts=parts)
        self.fake.messages=[row]
        message=self.client.request(dict(op="state"))["messages"][0]
        action=dict(op="thumbnail",id=uid("A"),message=message["id"],index=0)
        with patch.object(self.bridge,"worker",side_effect=[dict(jpeg="image"),dict(jpeg="cover")]) as worker:
            for bad in (dict(kind="unknown"),dict(kind="video",index=1)):
                self.assertEqual(self.client.request(action|bad),dict(ok=False))
            for kind,media,jpeg in [("picture","p","image"),("video","v","cover")]:
                self.assertEqual(self.client.request(action|dict(kind=kind)),dict(ok=True,jpeg=jpeg))
                worker.assert_called_with(op="thumbnail",kind=kind,mediaId=media,index=0,rowId="mixed",
                    itemId=row["itemId"],position=None,session="1",title="A",parts=parts,mine=False)
            self.assertEqual(self.client.request(action|dict(kind="video")),dict(ok=True,jpeg="cover"))
            self.assertEqual(worker.call_count,2)

    def test_file_video_sender_updates_without_duplicate_message(self):
        parts=["[文件]",{"video":0},"clip.mp4","3 MB"]
        row=dict(self.fake.row("[文件] clip.mp4 3 MB",stamp="12:35"),rowId="r",
                 itemId="1234567890123456789",videos=["v"],preview=True,parts=parts)
        self.fake.messages=[row]
        first=self.client.request(dict(op="state"))["messages"][0]
        row["sender"]="群昵称"
        messages=self.client.request(dict(op="state"))["messages"]
        self.assertEqual(messages,[dict(first,sender="群昵称")])
        self.assertEqual(messages[0]["parts"],parts)

    def test_video_placeholder_and_open(self):
        row=dict(self.fake.row(""),raw="[视频]",rowId="row",videos=["v1"],parts=[{"video":0}])
        self.fake.messages=[row]
        first=self.client.request(dict(op="state"))["messages"][0]
        self.assertEqual(first["parts"],[{"video":0}])
        self.assertNotIn("videos",first)
        self.assertEqual(self.client.request(dict(op="state"))["messages"],[first])
        row.update(sender="Video author")
        updated=self.client.request(dict(op="state"))["messages"]
        self.assertEqual(updated,[dict(first,sender="Video author")])
        action=dict(op="video",id=uid("A"),message=first["id"],index=0)
        with patch.object(self.bridge,"worker",side_effect=RuntimeError("Media DPI unavailable")) as worker:
            self.assertEqual(self.client.request(action|dict(op="thumbnail",kind="video")),dict(ok=False))
            blocked=self.client.request(action)
            self.assertFalse(blocked["ok"])
            self.assertIn("已取消打开视频",blocked["problem"])
            self.assertEqual(worker.call_count,2)
        with patch.object(self.bridge,"worker",side_effect=RuntimeError("Media expired")) as worker:
            self.assertEqual(self.client.request(action|dict(op="thumbnail",kind="video")),dict(ok=False))
            worker.assert_called_once_with(op="thumbnail",kind="video",title="A",session="1",rowId="row",
                mediaId="v1",index=0,parts=[{"video":0}],mine=False)
        with patch.object(self.bridge,"worker",return_value={"opened":True}) as worker:
            for bad in [dict(op="picture"),dict(index=1),dict(id=uid("B"))]:
                self.assertFalse(self.client.request(action|bad)["ok"])
            worker.assert_not_called()
            self.assertTrue(self.client.request(action)["ok"])
            worker.assert_called_once_with(op="video",title="A",session="1",rowId="row",
                mediaId="v1",index=0,parts=[{"video":0}],mine=False)
            worker.return_value={"opened":False}
            self.assertIn("播放器",self.client.request(action)["problem"])
            self.assertEqual(worker.call_count,2)

    def test_minimized_before_action(self):
        self.client.request(dict(op="state"))
        with patch.object(self.bridge, "worker", side_effect=RuntimeError("QQ still minimized")) as worker:
            for op in ("open", "send"):
                result = self.client.request(dict(op=op, id=uid("A"), text="hello"))
                self.assertEqual(result, dict(ok=False, minimized=True))
            self.assertEqual(worker.call_count, 2)

    def test_missing_renderer_stops_before_send(self):
        self.client.request(dict(op="state"))
        with patch.object(self.bridge, "worker", side_effect=RuntimeError("QQ renderer unavailable")) as worker:
            result=self.client.request(dict(op="send",id=uid("A"),text="hello"))
            self.assertFalse(result["ok"])
            self.assertIn("尚未输入或发送",result["problem"])
            worker.assert_called_once()

    def test_background_yields_to_interactive_request(self):
        first = self.client.request(dict(op="state"))
        entered = threading.Event()
        def slow(op, **args):
            if op == "read":
                entered.set()
                if not args["interrupt"].wait(2):
                    raise AssertionError("Interactive request did not interrupt poll")
                raise RuntimeError("Poll interrupted")
            return self.fake(op, **args)
        self.bridge.worker = slow
        responses = []
        poll = threading.Thread(target=lambda: responses.append(
            self.client.request(dict(op="state", background=True))))
        poll.start()
        self.assertTrue(entered.wait(2))
        opened = self.client.request(dict(op="open", id=uid("B")))
        poll.join(2)
        self.assertEqual(responses, [first])
        self.assertTrue(opened["ok"])
        self.assertEqual(self.fake.calls, ["open"])
        self.assertFalse(self.client.interactive.is_set())

    def test_unread_changes_during_idle_poll(self):
        reply=self.fake("read")
        reply["unread"]=[0,5,23,42]
        with patch.object(self.bridge,"worker",return_value=reply):
            initial=self.client.request(dict(op="state"))
        def counts(state):
            return {c["name"]:c["unread"] for c in state["chats"]}
        self.assertEqual(counts(initial),{"A":0,"B":5})
        idle=dict(unchanged=True,session="1",title="A",rows=["B","A"])
        for unread,expected in [([100,0],100),([100,0],100),([-1,0],100),([1],100),([0,0],0)]:
            with patch.object(self.bridge,"worker",return_value=idle|dict(unread=unread)):
                state=self.client.request(dict(op="state",background=True))
            self.assertEqual(state["messages"],initial["messages"])
            self.assertEqual(counts(state),{"A":0,"B":expected})

    def test_idle_poll_only_reuses_matching_chat(self):
        initial = self.client.request(dict(op="state"))
        reply = dict(unchanged=True, session="1", title="A")
        with patch.object(self.bridge, "worker", return_value=reply):
            self.assertEqual(self.client.request(dict(op="state", background=True)), initial)
            reply["title"] = "B"
            blocked = self.client.request(dict(op="state", background=True))
            self.assertIsNone(blocked["current"])
            self.assertTrue(blocked["error"])

    def test_open_timeout_rechecks_once_without_reclick(self):
        self.client.request(dict(op="state"))
        for late in (False, True):
            def delayed(op, **params):
                if op == "open":
                    self.fake.calls.append(op)
                    if late:
                        self.fake.title = params["title"]
                    raise RuntimeError("Open timeout")
                return self.fake(op, **params)
            self.bridge.worker = delayed
            self.fake.calls.clear()
            result = self.client.request(dict(op="open", id=uid("B")))
            self.assertEqual(result["ok"], late)
            self.assertEqual(self.fake.calls, ["open"])
            self.assertEqual(result["state"]["current"], uid("B" if late else "A"))

    def test_last_window_disconnect_and_reload(self):
        with server(self.client) as http:
            thread = threading.Thread(target=http.serve_window, daemon=True)
            thread.start()
            def connect():
                c = HTTPConnection(http.host, timeout=3)
                headers = {"Origin":"http://"+http.host,"Authorization":"Bearer "+http.token,
                           "Content-Type":"application/json"}
                c.request("POST","/window","{}",headers)
                response = c.getresponse()
                self.assertEqual(response.status,200)
                self.assertEqual(response.read(1),b"1")
                return response
            connect().close()
            refreshed = connect()
            second = connect()
            refreshed.close()
            thread.join(1.4)
            self.assertTrue(thread.is_alive())
            second.close()
            thread.join(3)
            self.assertFalse(thread.is_alive())

    def test_attachment_upload(self):
        self.client.request(dict(op="state"))
        data = b"\x00\xffsample" * 1500
        with server(self.client) as http, patch.object(self.bridge, "worker") as worker:
            threading.Thread(target=http.serve_forever, daemon=True).start()
            def upload(name, kind="file", body=b"x", **override):
                headers = {"Origin":"http://"+http.host, "Authorization":"Bearer "+http.token,
                           "Content-Type":"application/octet-stream", "X-Kind":kind,
                           "X-Chat":str(uid("A")), "X-Name":quote(name)}
                conn = HTTPConnection(http.host, timeout=3)
                try:
                    conn.request("POST", "/attachment", body, headers | override)
                    reply = conn.getresponse()
                    return reply.status, json.load(reply) if reply.status == 200 else None
                finally:
                    conn.close()
            try:
                self.assertEqual(upload("a.txt", body=b"", Authorization="wrong")[0],403)
                self.assertEqual(upload("a.txt", body=b"", Origin="http://other.invalid")[0],403)
                for name in ("../a", "..\\a", "C:foo", "A.txt:stream", "CON.txt", "a.lnk", "a.", "a?b"):
                    self.assertFalse(upload(name)[1]["ok"])
                self.assertFalse(upload("a.txt","image")[1]["ok"])
                self.assertFalse(upload("a.txt",**{"X-Source":"unknown"})[1]["ok"])
                self.assertFalse(upload("a.txt",**{"X-Chat":str(uid("B"))})[1]["ok"])
                def mixed(caption, length=None):
                    return upload("image.png","image",caption+data,**{
                        "Content-Type":"application/x-mimicqq-mixed","X-Source":"paste",
                        "X-Text-Bytes":str(len(caption) if length is None else length)})
                for invalid in (b"",b"a\tb",b"x"*201,b"\xff",b"\x00","\ufffc".encode()):
                    self.assertFalse(mixed(invalid)[1]["ok"])
                self.assertFalse(mixed(b"x",801)[1]["ok"])
                self.assertFalse(upload("file.txt",**{"X-Text-Bytes":"1"})[1]["ok"])
                def batch(items, body=b"123", caption=""):
                    manifest=json.dumps(items,ensure_ascii=False).encode()
                    return upload("","image",caption.encode()+manifest+body,**{
                        "Content-Type":"application/x-mimicqq-images","X-Source":"paste",
                        "X-Text-Bytes":str(len(caption.encode())),"X-Manifest-Bytes":str(len(manifest))})
                for invalid in ([], [["one.png",3]], [["x.png",1],["../y.png",2]],
                                [["x.png",1],["z.pdf",2]], [["x.png",1],["y.png",3]],
                                [["x.png",True],["y.png",2]], [["x.png",0],["y.png",3]]):
                    self.assertFalse(batch(invalid)[1]["ok"])
                self.assertFalse(batch([["test.png",1]]*21,b"x"*21)[1]["ok"])
                for length in (0, MAX_ATTACHMENT+1):
                    with self.assertRaises(ValueError):
                        check_attachment("test.pdf", "file", length)
                worker.assert_not_called()
                worker.return_value={"submitted":True}
                for kind,name,source in (("image","截图 1.png","paste"), ("file","资料.pdf","paste"),
                                         ("image","photo.png","picker")):
                    self.assertTrue(upload(name,kind,data,**{"X-Source":source})[1]["ok"])
                    path=Path(worker.call_args.kwargs["path"])
                    self.assertTrue(path.is_relative_to(http.staging.name))
                    self.assertEqual(path.name,name)
                    self.assertEqual(path.read_bytes(),data)
                    worker.assert_called_with(op="attachment", session="1", title="A", path=str(path), kind=kind, source=source, text="")
                caption=" 图文 🙂\n\n + 100% "
                for note in ("",caption):
                    self.assertTrue(batch([["截图.png",1],["截图.png",2]],caption=note)[1]["ok"])
                    args=worker.call_args.kwargs
                    files=[Path(args["path"]),Path(args["additional"][0])]
                    self.assertEqual([p.name for p in files],["截图.png"]*2)
                    self.assertEqual([p.read_bytes() for p in files],[b"1",b"23"])
                    self.assertEqual(args["text"],note)
                    self.assertEqual(args["source"],"paste")
                self.assertTrue(mixed(caption.replace("\n","\r\n").encode())[1]["ok"])
                path=Path(worker.call_args.kwargs["path"])
                self.assertEqual(path.read_bytes(),data)
                worker.assert_called_with(op="attachment",session="1",title="A",kind="image",
                                          path=str(path),source="paste",text=caption)
                worker.side_effect=RuntimeError("Unexpected draft component")
                blocked = upload("photo.png","image",**{"X-Source":"paste"})[1]
                self.assertFalse(blocked["ok"])
                self.assertIn("未点击发送",blocked["problem"])
                worker.side_effect=RuntimeError("Attachment unconfirmed")
                self.assertIn("未点击发送",upload("a.txt")[1]["problem"])
                for phase,expected in (("caption","未点击发送"),("submit","结果未确认")):
                    worker.side_effect=AttachmentError("sensitive data", phase, 123)
                    result=batch([["1.png",1],["2.png",2]],caption=caption)[1]
                    self.assertFalse(result["ok"])
                    self.assertIn(expected,result["problem"])
                    self.assertIn("A123",result["problem"])
                    self.assertNotIn("sensitive",result["problem"])
                worker.side_effect=RuntimeError("Attachment not cleared")
                self.assertIn("已点击",upload("a.txt")[1]["problem"])
                self.assertEqual(worker.call_count,11)
                self.assertFalse(self.client.interactive.is_set())
                self.assertNotIn("path",str(self.client.snapshot(uid("A"))))
            finally:
                http.shutdown()
        self.assertFalse(path.exists())

    def test_http(self):
        with server(self.client) as http:
            threading.Thread(target=http.serve_forever,daemon=True).start()
            try:
                headers = {"Origin":"http://"+http.host,"Authorization":"Bearer "+http.token,
                           "Content-Type":"application/json","Host":http.host}
                for invalid in [{"Origin":"http://other.invalid"}, {"Host":"other.invalid"},
                                {"Authorization":"Bearer wrong"}, {}]:
                    conn = HTTPConnection(http.host, timeout=3)
                    conn.request("POST","/api",json.dumps({"op":"state"}),headers|invalid)
                    reply = conn.getresponse()
                    self.assertEqual(reply.status,403 if invalid else 200)
                    if not invalid:
                        self.assertEqual(json.load(reply)["messages"][0]["text"],"<test>")
                    conn.close()
            finally:
                http.shutdown()


if __name__ == "__main__":
    unittest.main()
