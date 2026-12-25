"""用合成 netlink 报文验证电源事件，不监听或切换真实设备。"""

import errno
import os
import selectors
import socket
import unittest
from unittest.mock import Mock, patch

from system.backend import Backend
from system.uevent import PowerEvents, power_event


def packet(name=b'AC', action=b'change'):
    path = b'/devices/platform/test/power_supply/' + name
    return b'\0'.join((action + b'@' + path, b'ACTION=' + action, b'DEVPATH=' + path,
                        b'SUBSYSTEM=power_supply', b'POWER_SUPPLY_NAME=' + name, b'SEQNUM=17', b''))


class TestPowerEvents(unittest.TestCase):
    def setUp(self):
        self.selector = Mock()
        self.create = self.enterContext(patch('system.uevent.socket.socket'))
        self.sock = self.create.return_value
        self.clock = self.enterContext(patch('system.uevent.time.monotonic', return_value=10))

    def listen(self):
        monitor = PowerEvents(self.selector, live=True)
        self.addCleanup(monitor.close)
        return monitor

    def deliver(self, monitor, *messages):
        self.sock.recvmsg.side_effect = [*((m, [], 0, (0, 1)) for m in messages), BlockingIOError()]
        monitor.receive()

    def test_origin_device_and_action(self):
        for name in (b'AC', b'BAT0'):
            for action in (b'add', b'remove', b'change'):
                self.assertTrue(power_event(packet(name, action), (0, 1)))
        for sender in ((11, 1), (0, 2), (0, 0), None):
            self.assertFalse(power_event(packet(), sender))
        for data in (packet(b'BAT1'), packet(b'AC_extra'), packet(action=b'move'),
                     packet().replace(b'SUBSYSTEM=power_supply', b'SUBSYSTEM=usb'),
                     packet().replace(b'DEVPATH=/', b'DEVPATH=/other/'), packet()[:-1], b'\0'):
            self.assertFalse(power_event(data, (0, 1)))

    def test_readonly_or_test_never_opens_socket(self):
        for live, test in (('0', '0'), ('0', '1'), ('1', '1')):
            with patch.dict(os.environ, REGULUS_LIVE=live, REGULUS_TEST=test):
                with patch('system.backend.load_state', return_value={}):
                    monitor = PowerEvents(self.selector, Backend()._live)
                self.assertFalse(monitor.ready(100))
                monitor.close()
        self.create.assert_not_called()

    def test_unsupported_or_denied(self):
        self.create.side_effect = PermissionError()
        self.assertIsNone(self.listen().sock)
        self.create.side_effect = None
        self.sock.bind.side_effect = PermissionError()
        self.selector.unregister.side_effect = KeyError()
        monitor = self.listen()
        self.assertIsNone(monitor.sock)
        self.assertEqual(float('inf'), monitor.due)
        self.selector.register.assert_not_called()
        self.sock.close.assert_called_once()

    def test_receive_errors(self):
        monitor = self.listen()
        self.create.assert_called_once_with(socket.AF_NETLINK, socket.SOCK_DGRAM, 15)
        self.sock.setblocking.assert_called_once_with(False)
        self.sock.bind.assert_called_once_with((0, 1))
        self.selector.register.assert_called_once_with(self.sock, selectors.EVENT_READ)
        self.sock.recvmsg.side_effect = [(packet(), [], socket.MSG_TRUNC, (0, 1)),
                                        OSError(errno.ENOBUFS, 'overflow'), OSError(errno.EIO, 'io')]
        monitor.receive()
        self.assertFalse(monitor.ready(20))
        self.assertIs(self.sock, monitor.sock)
        monitor.receive()
        self.selector.unregister.assert_called_once_with(self.sock)
        self.assertIsNone(monitor.sock)
        monitor.close()
        self.sock.close.assert_called_once()

    def test_burst_limited_and_last_event_kept(self):
        monitor = self.listen()
        self.sock.recvmsg.return_value = (packet(), [], 0, (0, 1))
        monitor.receive()
        self.assertEqual(32, self.sock.recvmsg.call_count)
        self.clock.return_value = 10.1
        self.deliver(monitor, packet(b'BAT0'))
        self.assertFalse(monitor.ready(10.14))
        self.assertTrue(monitor.ready(10.16))
        self.clock.return_value = 10.2
        self.deliver(monitor, packet(), packet(b'BAT0'))
        self.assertFalse(monitor.ready(11))
        self.assertTrue(monitor.ready(11.17))
        self.assertFalse(monitor.ready(30))

    def test_refresh_reads_live_state_preserving_manual_choice(self):
        monitor = self.listen()
        with patch.dict(os.environ, REGULUS_TEST='1'):
            backend = Backend()
        self.assertFalse(backend.action('full', True))
        self.deliver(monitor, packet(), packet(b'BAT0'))
        self.assertFalse(backend.action('profile', 'power-saver'))
        backend.device.data['ac'] = False
        self.assertTrue(monitor.ready(10.2))
        self.assertFalse(backend.tick())
        self.assertEqual([('full', True), ('profile', 'power-saver'), ('full', False)], backend.device.writes)
        self.assertFalse(backend.snapshot()['automatic'])
