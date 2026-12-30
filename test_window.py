"""Run with python -B test_window.py. No interaction with the desktop."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

import window_guard as g


class WindowTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.target = dict(hwnd=12, pid=34, started=56)
        self.show = 1
        self.rect = [-1600, 20, -700, 800]
        self.in_view = True
        mocks = patch.multiple(g, STATE=Path(folder.name)/"window.json",
                               metric={76:-1920, 77:-240, 78:4480}.get,
                               move=Mock(side_effect=self.move),
                               set_place=Mock(side_effect=self.set_place),
                               get_place=Mock(side_effect=self.get_place),
                               monitor=lambda h, flags: self.in_view,
                               minimized=lambda h: self.show == 2,
                               visible=lambda h: True, activate=Mock(), foreground=Mock(return_value=0),
                               register=Mock(return_value=True), unregister=Mock())
        mocks.start()
        self.addCleanup(mocks.stop)
        identity = patch.object(g.QQWindow, "matches", return_value=True)
        self.matches = identity.start()
        self.addCleanup(identity.stop)
        self.window = g.QQWindow(self.target)

    def get_place(self, hwnd, ptr):
        ptr._obj.show = self.show
        ptr._obj.normal = g.W.RECT(*self.rect)
        return True

    def set_place(self, hwnd, ptr):
        p = ptr._obj
        r = p.normal
        self.rect = [r.left, r.top, r.right, r.bottom]
        self.show = {4:1, 7:2}.get(p.show, p.show)
        self.in_view = True
        return True

    def move(self, hwnd, z, x, y, w, h, flags):
        self.assertEqual((x, y), (2688, -208))
        self.assertTrue(flags & g.SWP_NOACTIVATE)
        self.assertEqual(g.load_saved(self.target)["rect"], self.rect)
        self.in_view = False
        self.rect = [x, y, x+900, y+780]
        return True

    def test_hotkey_unavailable(self):
        g.register.return_value = False
        g.guard(self.window, Mock())
        g.move.assert_not_called()
        self.assertFalse(g.STATE.exists())

    def test_toggle_and_reposition(self):
        initial = self.rect
        self.window.hide()
        self.window.toggle()
        self.assertEqual(self.rect, initial)
        g.activate.assert_called_once()
        self.rect = new = [90, 80, 990, 860]
        self.window.toggle()
        self.window.restore(exiting=True)
        self.assertEqual(self.rect, new)
        self.assertFalse(g.STATE.exists())

    def test_restore_after_crash(self):
        initial = self.rect
        self.show = 2
        self.window.hide()
        self.assertEqual(self.show, 1)
        self.assertIsNone(g.load_saved(dict(self.target, started=57)))
        g.QQWindow(self.target).restore()
        self.assertEqual(self.rect, initial)
        self.assertEqual(self.show, 1)
        self.assertFalse(g.STATE.exists())

    def test_return_to_previous_app_only_if_qq_still_active(self):
        def owner(hwnd, pid):
            pid._obj.value = 80
            return 1
        with patch.object(g, "owner", owner):
            self.window.hide()
            for current in (12, 99):
                g.foreground.return_value = 42
                self.window.toggle()
                g.activate.reset_mock()
                g.foreground.return_value = current
                self.window.toggle()
                if current == 12:
                    g.activate.assert_called_once_with(42)
                else:
                    g.activate.assert_not_called()

    def test_exit(self):
        for self.show in (1, 2, 3):
            initial = self.show, self.rect
            g.guard(self.window, Mock(wait=Mock(return_value=True)))
            self.assertEqual((self.show, self.rect), initial)
        self.assertEqual(g.unregister.call_count, 3)
        g.activate.assert_not_called()

    def test_failed_move_rolls_back(self):
        self.show = 2
        g.move.side_effect = OSError()
        with self.assertRaises(OSError):
            g.guard(self.window, Mock())
        self.assertEqual(self.show, 2)
        g.unregister.assert_called_once()
        self.assertFalse(g.STATE.exists())

    def test_wrong_owner(self):
        self.window.hide()
        self.matches.return_value = False
        with self.assertRaises(OSError):
            self.window.restore()
        g.set_place.assert_not_called()
        self.assertTrue(g.STATE.exists())


if __name__ == "__main__":
    unittest.main()
