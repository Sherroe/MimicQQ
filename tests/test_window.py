"""Run with python -B tests/test_window.py. No interaction with the desktop."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import window_guard as g


class WindowTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.target = dict(hwnd=12, pid=34, started=56)
        self.show = 1
        self.rect = [-1600, 20, -700, 800]
        mocks = patch.multiple(g, STATE=Path(folder.name)/"window.json",
                               workspace_point=lambda x,y: (x,y),
                               peek=Mock(return_value=False),
                               monitor_rects=lambda: [(-1920, 0, 0, 1440), (0, -240, 2560, 1200)],
                               screen_rect=lambda h: tuple(self.rect),
                               move=Mock(side_effect=self.move),
                               set_place=Mock(side_effect=self.set_place),
                               get_place=Mock(side_effect=self.get_place),
                               monitor=self.intersects_monitor,
                               minimized=lambda h: self.show == 2,
                               visible=lambda h: True, activate=Mock(), foreground=Mock(return_value=0),
                               register=Mock(return_value=True), unregister=Mock())
        mocks.start()
        self.addCleanup(mocks.stop)
        identity = patch.object(g.QQWindow, "matches", return_value=True)
        self.matches = identity.start()
        self.addCleanup(identity.stop)
        self.window = g.QQWindow(self.target)

    def intersects_monitor(self, hwnd, flags):
        x, y, right, bottom = self.rect
        return any(x < r and right > l and y < b and bottom > t
                   for l, t, r, b in g.monitor_rects())

    def get_place(self, hwnd, ptr):
        ptr._obj.show = self.show
        ptr._obj.normal = g.W.RECT(*self.rect)
        return True

    def set_place(self, hwnd, ptr):
        p = ptr._obj
        r = p.normal
        self.rect = [r.left, r.top, r.right, r.bottom]
        self.show = {4:1, 7:2}.get(p.show, p.show)
        return True

    def move(self, hwnd, z, x, y, w, h, flags):
        self.assertEqual((x, y), (2559, 1199))
        self.assertTrue(flags & g.SWP_NOACTIVATE)
        self.assertIsNotNone(g.load_saved(self.target))
        self.assertEqual((w,h), (900, g.PARK_HEIGHT))
        self.rect = [x, y, x+w, y+h]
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

    def test_hotkey_after_display_change(self):
        original = self.rect
        self.window.hide()
        self.rect = [800, 300, 1700, 1080]
        self.window.toggle()
        self.assertEqual(self.rect, original)
        self.assertFalse(g.STATE.exists())
        g.move.assert_called_once()

    def test_real_pixel_in_staggered_layout(self):
        screens = [(-1920, 0, 0, 1440), (0, -240, 2560, 1200)]
        self.assertEqual(g.corner_position(screens), (2559, 1199))
        self.assertEqual(g.corner_position([(0,0,1920,1080), (0,-1080,1920,0)]), (1919,1079))
        self.assertEqual(g.corner_position([(-1600,-900,0,0)]), (-1,-1))
        self.window.hide()
        self.assertTrue(g.monitor(self.target["hwnd"], 0))
        self.assertFalse(self.window.onscreen())
        self.assertEqual(g.load_saved(self.target)["rect"], [-1600,20,-700,800])

    def test_preserve_recovery_on_restart(self):
        original = self.rect
        self.window.hide()
        restarted = g.QQWindow(self.target)
        restarted.hide()
        self.assertEqual(restarted.saved["rect"], original)
        self.assertEqual(self.rect[:2], [2559,1199])
        restarted.restore(exiting=True)
        self.assertEqual(self.rect, original)

    def test_move_clamped_rolls_back(self):
        original = self.rect
        g.move.side_effect = None
        g.move.return_value = True
        with self.assertRaises(OSError):
            g.guard(self.window, Mock())
        self.assertEqual(self.rect, original)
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

    def test_minimize_while_parked_and_after_hotkey(self):
        original = self.rect
        def ticks():
            for shown in (False, True):
                if shown:
                    self.window.toggle()
                    self.assertEqual(self.rect, original)
                    yield False
                    self.assertEqual(self.rect, original)
                g.activate.reset_mock()
                self.show = 2
                yield False
                self.assertEqual(self.show, 1)
                self.assertEqual(self.rect[:2], [2559, 1199])
                self.assertEqual(self.window.saved["rect"], original)
                g.activate.assert_not_called()
            yield True
        stop = Mock(wait=Mock(side_effect=ticks()))
        g.guard(self.window, stop)
        self.assertEqual(self.rect, original)
        self.assertEqual(self.show, 2)
        self.assertEqual(g.move.call_count, 3)
        self.assertFalse(g.STATE.exists())

    def test_minimize_restores_directly_at_corner(self):
        self.show = 2
        with patch.object(g, "workspace_point", return_value=(2559, 1159)):
            self.window.hide()
        placement = g.set_place.call_args.args[1]._obj
        self.assertEqual(placement.show, g.SW_SHOWNOACTIVATE)
        self.assertEqual((placement.normal.left, placement.normal.top), (2559, 1159))
        self.assertEqual(placement.normal.right - placement.normal.left, 900)
        self.window.toggle()
        self.assertEqual(self.rect, [-1600,20,-700,800])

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
