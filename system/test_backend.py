"""用例仅使用合成设备和临时状态目录，不向真实设备写入。"""

import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from .backend import Backend, Simulation, choose_profile, load_state, save_state
from .hardware import Hardware, PPD, BATT, BLUE, NM, LOGIN


class TestPolicy(unittest.TestCase):
    def setUp(self):
        with patch.dict(os.environ, REGULUS_TEST='1', REGULUS_LIVE='1'):
            self.b = Backend()
        self.assertIsInstance(self.b.device, Simulation)
        self.d = self.b.device.data

    def test_unplug_wake_and_reconnect(self):
        b = self.b
        self.assertEqual('', b.tick())
        self.assertEqual('performance', b.snapshot()['profile'])
        self.d.update(ac=False, battery=65, charging='Discharging', connected=False)
        self.assertEqual('', b.tick())
        self.assertEqual('balanced', b.snapshot()['profile'])
        self.assertFalse(b.snapshot()['connected'])
        self.d.update(connected=True)
        b.tick()
        self.assertTrue(b.snapshot()['connected'])
        self.assertEqual([('profile', 'performance'), ('profile', 'balanced')], b.device.writes)

    def test_low_power_thresholds(self):
        self.d.update(ac=False)
        for level, result in ((35, 'balanced'), (20, 'power-saver'), (24, 'power-saver'),
                              (25, 'balanced'), (22, 'balanced')):
            self.d.update(battery=level)
            self.b.tick()
            self.assertEqual(result, self.d['profile'])

    def test_only_advertised_profiles(self):
        self.d.update(profiles=['balanced', 'power-saver'])
        self.assertEqual('balanced', choose_profile(self.d))
        self.d.update(profiles=[])
        self.assertIsNone(choose_profile(self.d))
        self.assertTrue(self.b.action('profile', 'performance'))
        self.assertFalse(self.b.device.writes)
        self.d.update(ac=None)
        self.assertIsNone(choose_profile(self.d))

    def test_manual_until_auto(self):
        self.assertFalse(self.b.action('profile', 'power-saver'))
        for connected in (False, True, False):
            self.d['ac'] = connected
            self.b.tick()
            self.assertEqual('power-saver', self.d['profile'])
            self.assertFalse(self.b.snapshot()['automatic'])
        self.assertFalse(self.b.action('profile', 'auto'))
        self.assertEqual('balanced', self.d['profile'])
        self.assertTrue(self.b.snapshot()['automatic'])

    def test_profile_holds_and_external_change(self):
        self.d['held'] = True
        self.assertTrue(self.b.action('profile', 'performance'))
        self.b.tick()
        self.assertFalse(self.b.device.writes)
        self.d['held'] = False
        self.b.tick()
        self.d['profile'] = 'balanced'
        self.b.tick()
        self.assertFalse(self.b.snapshot()['automatic'])
        self.assertEqual([('profile', 'performance')], self.b.device.writes)

    def test_once_full_and_restore(self):
        for mode in ('unplug', 'full', 'timeout', 'close', 'cancel'):
            self.d.update(ac=True, battery=78)
            self.assertEqual('', self.b.action('full', True))
            self.assertTrue(self.b.snapshot()['full'])
            self.assertEqual('', self.b.action('full', True))
            if mode == 'close':
                self.b.close()
            elif mode == 'cancel':
                self.b.action('full', False)
            else:
                if mode == 'unplug':
                    self.d['ac'] = False
                elif mode == 'full':
                    self.d['battery'] = 100
                else:
                    self.b._store(full_until=1)
                self.b.tick()
            self.assertFalse(self.b.snapshot()['full'])
            self.assertEqual('75–80%', self.d['thresholds'])
        self.assertEqual(10, sum(key == 'full' for key, value in self.b.device.writes))

    def test_denied_charge_retries_recovery(self):
        self.d['ac'] = False
        self.assertTrue(self.b.action('full', True))
        self.assertFalse(self.b.device.writes)
        self.d['ac'] = True
        self.b.action('full', True)
        self.d['ac'] = False
        with patch.object(self.b.device, 'write', side_effect=PermissionError):
            self.assertTrue(self.b.tick())
            self.assertTrue(self.b.snapshot()['full'])
        self.assertEqual('', self.b.tick())
        self.assertFalse(self.b.snapshot()['full'])

    def test_controls(self):
        for key, value in [('volume', 58), ('muted', True), ('brightness', 57),
                           ('wifi', False), ('bluetooth', False)]:
            self.assertEqual('', self.b.action(key, value))
            self.assertEqual(value, self.b.snapshot()[key])
        self.assertFalse(self.b.snapshot()['connected'])
        for key, value in [('volume', 200), ('brightness', -1), ('volume', True),
                           ('brightness', float('nan')), ('wifi', 'false'), ('weird', '')]:
            self.assertTrue(self.b.action(key, value))

    def test_inactive_session_protected(self):
        with patch.object(self.b.device, 'active', return_value=False):
            self.b.tick()
            self.assertTrue(self.b.action('wifi', False))
            self.assertFalse(self.b.device.writes)

    def test_preview_read_only(self):
        with tempfile.TemporaryDirectory() as folder, patch.dict(
                os.environ, REGULUS_TEST='0', REGULUS_LIVE='0', XDG_STATE_HOME=folder), \
                patch('system.backend.Hardware', Simulation):
            b = Backend()
            self.assertTrue(b.action('profile', 'performance'))
            b.tick()
            self.assertFalse(b.device.writes)
            self.assertFalse(list(Path(folder).iterdir()))

    def test_resume_after_restart_and_corruption(self):
        with tempfile.TemporaryDirectory() as folder, patch.dict(
                os.environ, REGULUS_TEST='0', REGULUS_LIVE='1', XDG_STATE_HOME=folder), \
                patch('system.backend.Hardware', Simulation):
            first = Backend()
            first.action('profile', 'power-saver')
            first.action('full', True)
            path = Path(folder) / 'regulus/power.json'
            self.assertEqual(0o600, path.stat().st_mode & 0o777)
            second = Backend()
            second.device = first.device
            second.device.data['ac'] = False
            second.tick()
            self.assertFalse(second.snapshot()['full'])
            self.assertEqual('power-saver', second.snapshot()['profile'])
            self.assertFalse(second.snapshot()['automatic'])
            first._state.clear()
            path.write_text('{')
            broken = Backend()
            self.assertTrue(broken.snapshot()['error'])
            broken.tick()
            self.assertTrue(broken.action('profile', 'auto'))
            self.assertEqual('{', path.read_text())
            self.assertFalse(broken.device.writes)

    def test_refuse_symlink_and_invalid_state(self):
        with tempfile.TemporaryDirectory() as folder:
            state = Path(folder) / 'power.json'
            other = Path(folder) / 'unrelated'
            other.write_text('{}')
            state.symlink_to(other)
            with self.assertRaises(ValueError):
                save_state(state, {'manual': 'performance'})
            self.assertEqual('{}', other.read_text())
            state.unlink()
            for data in ([], {'private': 1}, {'manual': 'bogus'}, {'full_until': -1}):
                state.write_text(json.dumps(data))
                with self.assertRaises(ValueError):
                    load_state(state)

    def test_external_pref_edit_wins(self):
        with tempfile.TemporaryDirectory() as folder, patch.dict(
                os.environ, REGULUS_TEST='0', REGULUS_LIVE='1', XDG_STATE_HOME=folder), \
                patch('system.backend.Hardware', Simulation):
            b = Backend()
            path = Path(folder) / 'regulus/power.json'
            save_state(path, {'manual': 'balanced'})
            self.assertTrue(b.tick())
            self.assertTrue(b.action('profile', 'performance'))
            self.assertFalse(b.device.writes)
            self.assertEqual({'manual': 'balanced'}, load_state(path))


class TestDevices(unittest.TestCase):
    def test_partial_outage(self):
        h = Hardware()
        with patch.object(h, '_get', side_effect=OSError), \
                patch('system.hardware.audio', side_effect=OSError), \
                patch('system.hardware.read', return_value=None):
            info = h.snapshot()
            self.assertIsNone(info['bluetooth'])
            self.assertIsNone(info['connected'])
            self.assertIsNone(info['brightness'])
            self.assertIsNone(info['volume'])
            self.assertIsNone(info['battery'])
            self.assertIn('PipeWire', info['error'])

    def test_dbus_writes_are_gated(self):
        h = Hardware()
        with patch.object(h, '_allowed', side_effect=PermissionError), \
                patch.object(h, '_call') as call:
            for key, value in [('full', True), ('profile', 'balanced'), ('wifi', False)]:
                with self.assertRaises(PermissionError):
                    h.write(key, value)
            call.assert_not_called()

    def test_dbus_methods(self):
        h = Hardware()
        replies = {(PPD, 'ActiveProfile'): 'balanced', (NM, 'WirelessHardwareEnabled'): True,
                   (BATT, 'ChargeThresholdSupported'): True, (BATT, 'ChargeStartThreshold'): 75,
                   (BATT, 'ChargeEndThreshold'): 80, (BATT, 'ChargeThresholdEnabled'): True}
        with patch.object(h, '_allowed'), patch.object(h, '_call') as call, \
                patch.object(h, '_get', side_effect=lambda target, key: replies[target, key]), \
                patch('system.hardware.thresholds', return_value='75–80%'), \
                patch('system.hardware.read', return_value=100):
            h.write('brightness', 58)
            call.assert_called_with(LOGIN, 'SetBrightness', '(ssu)', 'backlight', 'intel_backlight', 58)
            h.write('full', False)
            call.assert_called_with(BATT, 'EnableChargeThreshold', '(b)', True)
            with patch.object(h, '_set') as setter:
                h.write('profile', 'balanced')
                setter.assert_called_with(PPD, 'ActiveProfile', 's', 'balanced')
                h.write('wifi', True)
                setter.assert_called_with(NM, 'WirelessEnabled', 'b', True)
                h.write('bluetooth', True)
                setter.assert_called_with(BLUE, 'Powered', 'b', True)


if __name__ == '__main__':
    unittest.main()
