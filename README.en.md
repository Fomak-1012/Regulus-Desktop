# Regulus Desktop

[中文](README.md) · [Installation details](docs/install.md) · [Contributing](CONTRIBUTING.md)

Regulus is a Chinese-language Wayland desktop for Ubuntu laptops. It pairs Hyprland with a Quickshell interface, custom window decorations and touchpad gestures. Swipe up with three fingers to see your windows, press **Super + Space** to search by name or pinyin, or open the hardware panel to inspect CPU, memory and power readings.

![Regulus Desktop in dark mode with synthetic example files](docs/shots/desktop-dark.jpg)

## Developer preview

The reference system is a ThinkPad X1 Nano Gen 1 running Ubuntu Desktop 26.04 on amd64. The build checks Hyprland **0.53.3+ds-4**, its plugin ABI and Qt **6.10.2**. Keep the original Ubuntu login session available. Hardware controls may vary. The optional Linux module is built separately.

> [!WARNING]
> Automatic locking can fail if hypridle exits at startup. Authentication tests use a simulated account. Do not rely on idle or suspend locking. Try the desktop in a test account first.

Review the [package list](docs/ubuntu-packages.txt) and install missing dependencies through your system package manager. From the source directory, run the following as a regular user.

```sh
./regulus check
./regulus rebuild
./tests/deploy
```

The build downloads pinned dependencies, including a user-local LibreOffice bundle, then prints a deployment plan. The deployment test uses a temporary home directory. An existing unmanaged Hyprland configuration stops installation.

To opt in, run `./regulus apply`, then `./regulus doctor`. Select **Hyprland** at the next login. To restore the previous login configuration, select **Ubuntu**, return to the source directory and run `./regulus rollback`.

Original work is provided under the [MIT License](LICENSE). The optional kernel module is GPL-2.0-only. See [third-party notices](THIRD_PARTY.md).
