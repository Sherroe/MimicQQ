"""No desktop interaction. Test the local HTTP client with a simulated QQ."""
import json
import sys
import threading
import unittest
from http.client import HTTPConnection
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from bridge import Bridge, uid
from chat import Client, launch, main, server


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
    def test_chat_window_size(self):
        for available in ([True], [False, True]):
            with patch.object(Path, "is_file", side_effect=available), patch("chat.subprocess.Popen") as popen, \
                    patch("chat.threading.Thread") as task:
                launch("http://localhost/", "MimicQQ test")
                task.return_value.start.assert_called_once()
                self.assertEqual(popen.call_args.args[0][1:], ["--window-size=1200,800", "--app=http://localhost/"])

    def test_window_guard_lifecycle(self):
        for args in ([], ["--demo"]):
            with self.subTest(args=args), patch("chat.Worker") as worker, \
                    patch("chat.window_guard") as guard, patch("chat.launch"), \
                    patch("chat.server") as http:
                def running():
                    if args != ["--demo"]:
                        guard.return_value.__enter__.assert_called_once()
                        guard.return_value.__exit__.assert_not_called()
                    return
                http.return_value.__enter__.return_value.serve_window.side_effect = running
                main(args)
                if args == ["--demo"]:
                    worker.assert_not_called()
                    guard.assert_not_called()
                else:
                    self.assertRegex(http.call_args.args[0].caption, r"^MimicQQ [a-f0-9]{10}$")
                    self.assertEqual(worker.call_args.kwargs["web_caption"],
                                     http.call_args.args[0].caption)
                    guard.assert_called_once_with(worker.return_value)
                    guard.return_value.__exit__.assert_called_once()
                    worker.return_value.proc.terminate.assert_called_once()
                    worker.return_value.proc.wait.assert_called_once()

    def setUp(self):
        self.fake = Fake()
        self.bridge = Bridge(self.fake)
        self.client = Client(self.bridge)

    def test_demo(self):
        self.assertEqual(Client().request(dict(op="state")), {"demo":True})
        with self.assertRaises(ValueError):
            Client().request(dict(op="send"))

    def test_unknown_chat_blocked(self):
        state = self.client.request(dict(op="state"))
        self.assertEqual(state["current"], uid("A"))
        self.assertEqual(len(state["chats"]), 2)
        for op in ("open", "send"):
            with self.assertRaises(ValueError):
                self.client.request(dict(op=op, id=uid("C"), text="hello"))
        self.assertEqual(self.fake.calls, [])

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
        for text in ("", "a\nb", "x"*201, ["not text"]):
            with self.assertRaises(ValueError):
                self.client.request(dict(send, text=text))
        self.client.request(send)
        self.assertEqual(self.fake.calls, ["open", "send"])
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
        with server(Client()) as http:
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
