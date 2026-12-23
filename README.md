# steam-os

Ansible configuration for my SteamOS-based consoles (Steam Deck and AMD BC-250), set up for PlayStation emulation.

## Purpose

Get any SteamOS console ready with a single command, and get it back to the same state after every system update. SteamOS uses a read-only root partition with A/B updates, so anything changed outside `/home` is lost on update. This repository automates those changes, so re-running the playbook is enough, and it marks as persistent the ones SteamOS allows to keep.

The underlying idea is that **games and save data live on the NAS, not on the consoles**. That way every console sees the same games and has the same saves.

## What's in the repository

```
ansible.cfg              Ansible configuration (inventory, roles, vault, fact cache)
requirements.yml         Required Ansible Galaxy collections
macos_install.sh         Prepares the control Mac: Homebrew, Python, venv with Ansible and collections
inventory/
  hosts.yml              Managed consoles (group `steamos`)
  group_vars/            Group variables; secrets are encrypted with ansible-vault
playbooks/
  init_config.yml        Full console configuration
  ping.yml               Connectivity test
roles/
  ssh_config/            Deploys the SSH public key for the deck user
  readonly_mode/         Queries, enables and disables SteamOS read-only mode
  mounts_config/         Mounts the NAS CIFS shares (fstab)
  bluetooth_config/      Installs the Realtek bluetooth adapter firmware (reboots only when it changes)
  flatpak_permissions/   Lets the emulator flatpaks access the PS2/PS3 game paths
  savegames_config/      Syncs saves and emulator files with the NAS
```

### Roles

- **ssh_config**: creates `~/.ssh` and adds the public key to `authorized_keys`.
- **readonly_mode**: utility role used by the others. Call it with `tasks_from`: `get` (stores the state in the `steamos_readonly` fact), `disable` and `enable`. It only acts if the current state differs from the requested one.
- **mounts_config**: adds the NAS shares to `fstab` and mounts them under `/home/deck/roms/`:

  | Share | Mount point |
  |---|---|
  | `Media3/PSX` | `/home/deck/roms/psx` |
  | `Media3/PS2` | `/home/deck/roms/ps2` |
  | `Media3/PS3` | `/home/deck/roms/ps3` |

  It uses CIFS with vault-encrypted credentials, stored in `/home/deck/.nas-credentials`. The `nofail` and `x-systemd.automount` options keep the console from hanging at boot when the NAS is off.
- **bluetooth_config**: installs the firmware for the Realtek RTL8761CU USB bluetooth adapter (`0b05:1bef`) and enables `bluetooth.service`. It does nothing if the adapter isn't plugged in, only downloads the firmware if it's missing, and reboots the console only when it has just installed it. The firmware lives under `/usr`, which SteamOS replaces on updates, so after an update re-run the playbook (it will reboot once again).
- **flatpak_permissions**: grants each emulator flatpak access to its game folder (PCSX2 → `/home/deck/roms/ps2`, RPCS3 → `/home/deck/roms/ps3`) using per-user `flatpak override`s. They are stored in `~/.local/share/flatpak/overrides`, so they survive SteamOS updates and the role doesn't need to touch the read-only root.
- **savegames_config**: keeps the following folders in sync with the NAS. In each one the newest file always wins.

  | Emulator | What | NAS |
  |---|---|---|
  | PCSX2 | memory cards | `Media3/PS2/memorycards` |
  | PCSX2 | bios | `Media3/PS2/bios` |
  | RPCS3 | save data | `Media3/PS3/savedata` |
  | RPCS3 | updates, DLC and PSN content | `Media3/PS3/rpcs3/game` |
  | RPCS3 | DLC licenses | `Media3/PS3/rpcs3/exdata` |

  How it works:
  - A systemd timer runs the sync every 10 minutes (`savegames_interval`).
  - An extra service syncs only the memory cards and PS3 saves on shutdown or reboot.
  - When `rsync` replaces a file, the previous copy is kept for 30 days in `.backups/` on the NAS or in `~/.local/state/sync-ps2/`.
  - On a console's first run the NAS wins: its files overwrite the local ones, so a freshly installed emulator can't clobber existing saves.
  - The sync is skipped if the share isn't mounted or if the console's clock isn't NTP-synchronized.
  - The timer is registered in `/etc/atomic-update.conf.d/savegames.conf` so SteamOS keeps it across updates.

## Usage

Prepare the control Mac (once):

```bash
./macos_install.sh
```

Configure a console:

```bash
ANSIBLE_CONFIG="$PWD/ansible.cfg" .venv/bin/ansible-playbook \
  -i inventory/hosts.yml -u deck \
  playbooks/init_config.yml --limit bc250
```

To add another console, add it to the `steamos` group in `inventory/hosts.yml`. After a SteamOS update, run the same command again.

The playbook always leaves the console in read-only mode when it finishes, even if a task fails.

## Secrets

Passwords and sensitive data (deck user, NAS credentials, SSH key) are encrypted with `ansible-vault` variable by variable, not as whole files. The vault password lives in `.vaultkey`, which is in `.gitignore` and never committed. To encrypt a new value:

```bash
.venv/bin/ansible-vault encrypt_string --name variable_name 'value'
```

## Notes

- `group_vars` must live next to the inventory (`inventory/group_vars/`) for `ansible-playbook` to load them.
- The emulators (PCSX2 and RPCS3) are expected to be installed as system flatpaks; this repository doesn't install them.
