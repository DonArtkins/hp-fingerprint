# HP Fingerprint Setup for Linux

Automated installer for fingerprint authentication on HP EliteBook laptops
running Debian-based Linux distributions (Parrot OS, Linux Mint, Ubuntu).

---

## Supported Hardware

| Laptop              | Sensor USB ID  | Tested |
|---------------------|----------------|--------|
| HP EliteBook 840 G6 | `06cb:00b7`   | ✓      |
| HP EliteBook 840 G5 | `06cb:00b7`   | ✓      |
| HP EliteBook 850 G6 | `06cb:00b7`   | likely |
| HP ProBook 450 G6   | `06cb:00b7`   | likely |

Other HP models with Synaptics sensors (`138a:xxxx` or `06cb:xxxx`) may
also work but are not tested.

## Supported Distros

- Parrot OS (Security / Home)
- Linux Mint 20, 21, 22
- Ubuntu 20.04, 22.04, 24.04
- Debian 11 (Bullseye), 12 (Bookworm)

---

## Quick Start

```bash
# 1. Clone or copy this folder to your machine
# 2. Run the installer as root
sudo ./install.sh

# 3. Manage fingerprints any time (no sudo needed)
fp-manager
```

---

## Package Contents

```
hp-fingerprint/
├── install.sh        Main installer (run with sudo)
├── uninstall.sh      Complete removal (run with sudo)
├── fp-manager.sh     Interactive fingerprint manager
├── README.md         This file
└── lib/
    ├── colors.sh     Terminal colors & display helpers
    ├── detect.sh     System detection functions
    └── tls_patch.py  Python TLS fix for HP G6 sensor
```

After installation, the package lives at `/opt/hp-fingerprint/`
and the `fp-manager` command is available system-wide.

---

## Step-by-Step: What the Installer Does

The installer runs 14 steps. Here is what each one does, so you
understand exactly what is happening on your system.

### Step 0 — System detection
Identifies your distro, package manager, and USB fingerprint sensor.
Checks which parts (if any) are already installed.

### Step 1 — System packages
Installs via apt:
- `git` — to clone the driver repos
- `python3-pip python3-usb python3-cryptography python3-dbus` — driver deps
- `fprintd libpam-fprintd` — fingerprint client tools and PAM integration
- Masks `fprintd.service` (the daemon conflicts with `open-fprintd`)

### Step 2 — python-validity (patched fork)
Clones the HP G6-patched fork from GitHub into `~/.hp-fingerprint-build/`:

```
https://github.com/SimpleX-T/python-validity  branch: feat/sensor-type-0xd51
```

This fork adds support for sensor type `0xd51` (the HP G6 chip),
which the upstream driver does not handle.

### Step 3 — open-fprintd
Clones and installs the open-source fprintd daemon replacement:

```
https://github.com/uunicorn/open-fprintd
```

`open-fprintd` speaks the same D-Bus API as the standard `fprintd`
daemon, so all existing PAM and desktop fingerprint tools work with it.

### Step 4 — dbus-service binary
Copies `dbus_service/dbus-service` from the python-validity repo
to `/usr/local/bin/dbus-service`. This is the main driver process
that communicates with the sensor over USB.

### Step 5 — D-Bus policy files
Installs to `/etc/dbus-1/system.d/`:
- `io.github.uunicorn.Fprint.conf` — allows python-validity to claim its bus name
- `open-fprintd.conf` — allows open-fprintd to claim the fprintd bus name

Without these, the services start but cannot communicate over D-Bus.

### Step 6 — udev rules
Installs `/etc/udev/rules.d/60-python-validity.rules`
This tells the kernel to auto-start the driver when the sensor is
detected (useful after suspend/resume or re-plug).

### Step 7 — Firmware
Creates `/run/python-validity/` and `/var/lib/python-validity/`,
then downloads the HP G6 firmware package from HP's servers:

```
https://ftp.hp.com/pub/softpaq/sp135501-136000/sp135736.exe
```

The installer extracts `6_07f_hp_cmit_mis_qm.xpfwext` and caches
it in `/var/lib/python-validity/` for persistence across reboots.

### Step 8 — TLS patch (CRITICAL)
This is the core fix.

**Root cause:** The HP G6 sensor ships from the factory with a
Windows TLS session (version 4.0) stored in its internal flash.
When python-validity reads this, line 260 of `tls.py` raises:

```python
raise Exception('unexpected TLS version ...')
```

The fix converts that hard exception into a logged warning so the
driver continues past the mismatch and establishes a fresh Linux
TLS handshake.

The patch is applied to the installed file:
```
/usr/local/lib/python3.XX/dist-packages/validitysensor/tls.py
```

### Step 9 — Service files
Writes to `/etc/systemd/system/`:

**Startup order is important:**
1. `open-fprintd.service` starts first (listens for device registrations)
2. `python3-validity.service` starts second (registers with open-fprintd)

### Step 10 — D-Bus reload
Uses `systemctl reload dbus` (NOT restart) to pick up the new
policy files. A `restart` would kill your desktop session.

### Step 11 — Start services
Enables and starts both services with a short delay between them
to ensure the correct registration order.

### Step 12 — PAM
Runs `pam-auth-update --enable fprintd` to add fingerprint auth
to `/etc/pam.d/common-auth`. This enables fingerprint prompts in
`sudo`, `su`, the lock screen, and login.

Password fallback is always preserved.

### Step 13 — Package installation
Copies the entire `hp-fingerprint/` package to `/opt/hp-fingerprint/`
and creates a system-wide symlink:
```
/usr/local/bin/fp-manager → /opt/hp-fingerprint/fp-manager.sh
```

### Step 14 — Enrollment
Launches `fp-manager` to guide you through enrolling your first
fingerprint.

---

## Managing Fingerprints

Run `fp-manager` from any terminal (no sudo needed):

```bash
fp-manager
```

The interactive menu lets you:

| Option | Action |
|--------|--------|
| 1      | Enroll a single finger (choose from list) |
| 2      | Enroll all 10 fingers one by one |
| 3      | Delete a specific enrolled finger |
| 4      | Delete all enrolled fingerprints |
| 5      | Test/verify a fingerprint scan |
| 6      | Restart services (needs sudo) |
| 7      | Refresh / return to main menu |
| 0      | Exit |

### Enroll a finger manually

```bash
fprintd-enroll -f right-index-finger
```

Valid finger names:
```
right-thumb         left-thumb
right-index-finger  left-index-finger
right-middle-finger left-middle-finger
right-ring-finger   left-ring-finger
right-little-finger left-little-finger
```

### Verify a fingerprint

```bash
fprintd-verify
```

### List enrolled fingerprints

```bash
fprintd-list $USER
```

### Delete all fingerprints

```bash
fprintd-delete $USER
```

---

## Testing After Installation

**Test sudo fingerprint:**
```bash
sudo -k            # clear cached credentials
sudo whoami        # should prompt for fingerprint
```

**Check service status:**
```bash
systemctl status open-fprintd.service
systemctl status python3-validity.service
```

**View driver log:**
```bash
sudo journalctl -u python3-validity.service -n 40 --no-pager
```

---

## Troubleshooting

### Sensor not detected (`lsusb` shows nothing)

1. Enter BIOS/UEFI (F10 on HP during boot)
2. Navigate to: Security → Fingerprint Device → **Enabled**
3. Save and reboot
4. Re-run: `lsusb | grep -iE 'validity|synaptics'`

### Services fail to start

Check the service log:
```bash
sudo journalctl -u python3-validity.service -n 40 --no-pager
```

Common causes and fixes:

**"Unable to locate executable"**
The ExecStart path is wrong. Fix:
```bash
ls /usr/local/bin/dbus-service   # should exist and be non-zero bytes
cat /etc/systemd/system/python3-validity.service | grep ExecStart
```
If missing, re-run: `sudo /opt/hp-fingerprint/install.sh`

**"unexpected TLS version"**
The TLS patch is missing or was overwritten. Re-apply it:
```bash
sudo python3 /opt/hp-fingerprint/lib/tls_patch.py
sudo systemctl restart python3-validity.service
```

**"Failed: 0404" errors during init**
Normal — this means the Windows sensor pairing data could not be
erased directly. The driver handles this via the TLS patch by
bypassing the Windows TLS session entirely.

**"Service has no ExecStart"**
The service file has an empty ExecStart line. Re-run the installer
to rewrite the service files.

### Enrollment fails or hangs

1. Check services are both active:
   ```bash
   systemctl is-active open-fprintd python3-validity
   ```
2. Restart services:
   ```bash
   sudo systemctl restart open-fprintd python3-validity
   ```
3. Try enrolling again:
   ```bash
   fprintd-enroll -f right-index-finger
   ```

### TLS patch gets overwritten after python-validity upgrade

After any upgrade of python-validity, the patched tls.py is
replaced and the sensor stops working.

**As of this version, `fp-manager` checks for this automatically.**
Every time you launch it, it verifies the live patch state of
`tls.py`. If an upgrade reverted it, `fp-manager` re-applies the
patch and restarts `python3-validity` for you (you'll be prompted
for sudo) before showing the menu — no manual steps needed.

To trigger it manually instead:

```bash
sudo python3 /opt/hp-fingerprint/lib/tls_patch.py
sudo systemctl restart python3-validity.service
```

Check patch status at any time:
```bash
python3 /opt/hp-fingerprint/lib/tls_patch.py --check
```

### Fingerprint doesn't work in sudo after reboot

Services may not have started cleanly. Check:
```bash
systemctl is-active open-fprintd python3-validity
```

If not active, start them:
```bash
sudo systemctl start open-fprintd && sleep 3 && sudo systemctl start python3-validity
```

Also verify the services are enabled for auto-start:
```bash
systemctl is-enabled open-fprintd python3-validity
```

If not enabled:
```bash
sudo systemctl enable open-fprintd python3-validity
```

### PAM not asking for fingerprint

Run:
```bash
sudo pam-auth-update
```
Use spacebar to select **Fingerprint authentication**, then Tab → OK.

Verify it's configured:
```bash
grep pam_fprintd /etc/pam.d/common-auth
```

### D-Bus crash / desktop goes blank

If something causes `systemctl restart dbus` to be run (instead of
`reload`), the desktop will lose its D-Bus connection and go blank.

To recover:
1. Press `Ctrl + Alt + F2` to open a text terminal
2. Log in
3. Run `sudo systemctl restart lightdm` (or `sddm` / `gdm3`)
4. Press `Ctrl + Alt + F7` to return to the desktop

This installer uses `systemctl reload dbus` specifically to avoid
this issue.

---

## How It Works (Technical)

### Architecture

```
┌──────────────────────────────────────────────────────┐
│                   User Space                         │
│                                                      │
│  sudo/login/lockscreen                               │
│       │                                              │
│       ▼ PAM                                          │
│  libpam-fprintd                                      │
│       │                                              │
│       ▼ D-Bus  (net.reactivated.Fprint)              │
│  open-fprintd.service          ← starts FIRST        │
│  /usr/local/lib/open-fprintd/open-fprintd            │
│       │                                              │
│       ▼ D-Bus  (io.github.uunicorn.Fprint)           │
│  python3-validity.service      ← starts SECOND       │
│  /usr/local/bin/dbus-service                         │
│       │                                              │
│       ▼ USB (libusb)                                 │
│  HP G6 sensor (06cb:00b7)                            │
│                                                      │
└──────────────────────────────────────────────────────┘
```

### Why the TLS patch is necessary

The HP G6 uses a Synaptics "PurePrint" sensor (type 0xd51) that
stores a TLS certificate in its onboard flash. This certificate was
paired with the Windows driver during factory setup.

When python-validity reads the sensor's TLS handshake, it receives
version bytes `04 00` (Windows TLS 4.0 — non-standard). The
original code treats this as a fatal error. The patch converts it to
a warning, allowing the driver to proceed with a fresh Linux TLS
handshake that overwrites the Windows certificate.

On first successful start, the service automatically:
1. Detects the Windows calibration data
2. Erases it ("Calibration flash already written. Erasing.")
3. Writes a new Linux TLS session to the sensor
4. The sensor is then fully operational under Linux

### Key files

| File | Purpose |
|------|---------|
| `/usr/local/bin/dbus-service` | Main driver process (python-validity) |
| `/usr/local/lib/open-fprintd/open-fprintd` | fprintd-compatible daemon |
| `/usr/local/lib/pythonX.Y/dist-packages/validitysensor/tls.py` | Patched TLS handler |
| `/etc/dbus-1/system.d/io.github.uunicorn.Fprint.conf` | python-validity D-Bus policy |
| `/etc/dbus-1/system.d/open-fprintd.conf` | open-fprintd D-Bus policy |
| `/etc/systemd/system/open-fprintd.service` | open-fprintd unit file |
| `/etc/systemd/system/python3-validity.service` | python-validity unit file |
| `/etc/udev/rules.d/60-python-validity.rules` | Auto-start on sensor plug-in |
| `/run/python-validity/*.xpfwext` | HP G6 firmware (volatile) |
| `/var/lib/python-validity/*.xpfwext` | HP G6 firmware (persistent) |
| `/etc/tmpfiles.d/python-validity.conf` | Recreates /run/python-validity on boot |

---

## Uninstalling

```bash
sudo /opt/hp-fingerprint/uninstall.sh
```

This removes all installed files, services, D-Bus policies, udev rules,
pip packages, and restores fprintd. It does NOT remove system packages
like git, python3-pip, or python3-usb.

---

## Re-installing on a New Device

1. Copy the `hp-fingerprint/` folder to the new machine
2. Verify the sensor: `lsusb | grep -iE 'validity|synaptics'`
3. Run: `sudo ./install.sh`

The installer detects the existing state and handles re-installs gracefully.

---

## Credits

- **python-validity** (SimpleX-T fork) — reverse-engineered HP G6 driver
  https://github.com/SimpleX-T/python-validity
- **open-fprintd** — uunicorn's fprintd-compatible D-Bus daemon
  https://github.com/uunicorn/open-fprintd
- **fprintd** — system fingerprint daemon
  https://fprint.freedesktop.org/

---

## Changelog

| Version | Notes |
|---------|-------|
| 1.0     | Initial release. Parrot OS + Linux Mint support. All 10 fingers. Auto TLS patch. |
