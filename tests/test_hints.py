"""只向替身写入，验证桥接不会给不合适的会话或电源档位发送请求。"""

import unittest
from unittest.mock import Mock, call, patch

from system.frame import FrameHints


class TestFrameHints(unittest.TestCase):
    def setUp(self):
        self.clock = self.enterContext(patch('system.frame.now', return_value=1.))
        self.access = self.enterContext(patch('system.frame.os.access', return_value=True))
        self.write = self.enterContext(patch('system.frame.write_pulse'))
        self.info = dict(ac=True, profile='performance', degraded='', held=False)
        self.backend = Mock(_live=True)
        self.backend._ready.return_value = True
        self.backend.device.power.return_value = self.info
        self.locked = Mock(return_value=False)
        self.worker = Mock()
        self.worker.submit.side_effect = lambda fn, *args, key: fn(*args)
        self.hints = FrameHints(self.backend, self.worker, self.locked)

    def test_no_live_session_or_module(self):
        self.backend._live = False
        self.hints.update(self.info)
        self.hints.request(window=True)
        self.access.assert_not_called()
        self.backend._live = True
        self.access.return_value = False
        self.hints.update(self.info)
        self.hints.request()
        self.worker.submit.assert_not_called()
        self.write.assert_not_called()

    def test_event_storm_and_independent_window(self):
        self.hints.update(self.info)
        for _ in range(100):
            self.hints.request()
            self.hints.request(window=True)
        self.clock.return_value = 1.1
        self.hints.request()
        self.clock.return_value = 1.4
        self.hints.release()
        self.hints.release()
        self.assertEqual(self.write.call_args_list, [call(180), call(540), call(180), call(0)])
        self.assertEqual(self.worker.submit.call_count, 3)

    def test_power_options_and_missing_data(self):
        for change in (dict(ac=False), dict(ac=None), dict(profile='balanced'), dict(held=True),
                       dict(profile='power-saver'), dict(degraded='lap-detected'),
                       dict(degraded=None), dict(held=None)):
            self.hints.update({**self.info, **change})
            self.hints.request()
        self.hints.update({})
        self.hints.request()
        self.worker.submit.assert_not_called()
        self.write.assert_not_called()

    def test_recheck_before_write_and_release(self):
        self.hints.update(self.info)
        self.hints.request(window=True)
        self.locked.return_value = True
        self.hints.request()
        self.locked.return_value = False
        self.clock.return_value = 1.2
        self.backend._ready.return_value = False
        self.hints.request()
        self.backend._ready.return_value = True
        self.backend.device.power.return_value = dict(self.info, ac=False)
        self.hints.request(window=True)
        self.assertEqual(self.write.call_args_list, [call(540), call(0)])

    def test_profile_change_and_removal(self):
        self.hints.update(self.info)
        self.hints.request()
        self.hints.update(dict(self.info, profile='balanced'))
        self.hints.request(window=True)
        self.assertEqual(self.write.call_args_list, [call(180), call(0)])
        self.hints.update(self.info)
        self.write.side_effect = FileNotFoundError()
        self.hints.request(window=True)
        self.hints.release()
        self.write.assert_called_with(540)

    def test_discard_stale_events(self):
        self.hints.update(self.info)
        self.clock.side_effect = [1., 1.2, 2., 2.01, 2.2]
        self.hints.request()
        self.hints.request(window=True)
        self.backend._ready.assert_called_once()
        self.write.assert_not_called()
