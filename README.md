<div align="center">

**English** · [Español](README.es.md)

<img src="assets/logo.svg" width="112" alt="macOS SSD Monitor logo">

# macOS SSD Monitor

**The health of every SSD connected to your Mac, in your terminal.**<br>
SMART data, temperature, speed and history, for the internal disk and the external ones.

![macOS](https://img.shields.io/badge/macOS-27-14121f?logo=apple) ![Bash](https://img.shields.io/badge/bash-3.2%2B-15803d?logo=gnubash&logoColor=white) ![License](https://img.shields.io/badge/license-MIT-b45309)

<img src="assets/dashboard.png" width="760" alt="Dashboard with three disks and the menu of options">

<sub>All screenshots use made-up disks.</sub>

</div>

## What it does

- **Finds your disks by itself**: internal, NVMe over Thunderbolt or USB4, and USB. Nothing to configure, even if macOS changes their `diskN` number.
- **Health at a glance**: SMART status, wear, errors, TRIM, free space and a score out of 100.
- **Temperature**, live or over time.
- **Speed tests** with `dd` or [`fio`](https://github.com/axboe/fio).
- **History** of every disk, with trends and warnings.
- **Time Machine**: date of the last backup and how many there are. It never writes to that disk.
- **Disconnect monitor** for external disks that drop out for no apparent reason.
- **English and Spanish**, following your Mac's language.

## Install

```sh
git clone https://github.com/4ndymcfly/macos-ssd-monitor.git
cd macos-ssd-monitor
./install.sh
```

The installer checks the requirements, shows the disks it finds and offers to add the aliases. It needs [smartmontools](https://www.smartmontools.org) and `jq` (recent macOS versions include it), and offers to install them with [Homebrew](https://brew.sh). `fio` is optional.

Built and tested on macOS 27 with Apple Silicon; other versions are untested.

## Use

```sh
./ssd-dashboard.sh                               # interactive menu
./quick-check.sh                                 # every disk, at a glance
./check-datos-ssd.sh --disk=photos               # full analysis
./check-datos-ssd.sh --disk=photos --fio --size=8   # plus a speed test with 8 GB
./track-ssd-history.sh                           # save today's figures
./view-history.sh                                # trends
```

`--disk=` takes a name, a number, `internal`, `external` or `all`. External disks are named after their volume.

<table>
<tr>
<td width="50%" valign="top"><img src="assets/quick-check.png" alt="Quick check of three disks"><br><b>Quick check</b></td>
<td width="50%" valign="top"><img src="assets/full-analysis.png" alt="Full analysis of an external NVMe disk"><br><b>Full analysis</b></td>
</tr>
<tr>
<td valign="top"><img src="assets/history.png" alt="History with a temperature chart"><br><b>History</b></td>
<td valign="top"><img src="assets/speed-test.png" alt="Speed test with fio"><br><b>Speed test</b></td>
</tr>
</table>

### Aliases

`./setup-aliases.sh` adds these to your `.zshrc` (or `.bash_profile`), after making a backup. `--remove` takes them out.

| Alias | | Alias | |
|---|---|---|---|
| `ssd` | dashboard | `ssd-fio` | speed test with `fio` |
| `ssd-quick` | quick check | `ssd-track` | save today's figures |
| `ssd-check` | full analysis | `ssd-history` | trends |
| `ssd-speed` | speed test with `dd` | | |

### Settings (optional)

Copy [`config.example.sh`](config.example.sh) to `config.local.sh` to rename disks, set the language or keep the data in another folder.

## Good to know

- **SMART over USB is not available**: macOS does not let `smartctl` read it. Those disks still show space, speed and Time Machine. Thunderbolt and USB4 NVMe enclosures do work.
- **Speed tests write to the disk**: 1 GB by default, and only after asking (unless you pass `--yes`). The temporary file is deleted even if you press Ctrl+C. Small tests mostly measure the disk's cache; use `--size=8` or more for a sustained figure.
- `dd` needs `sudo` to empty the system cache before reading. `fio` does not.
- **Serial numbers stay hidden**, also in exported reports, so you can share them. You can turn them on in the settings.
- **The score is my own rule of thumb**, not a standard: it goes down with failed SMART status, errors, wear, heat and low spare capacity.
- Everything stays on your Mac: nothing is sent anywhere.

## Changes in 2.4

- Disks are detected automatically; before, you had to edit `config.sh` by hand. That file is now `lib.sh`, and your settings go in `config.local.sh`.
- Interface in English as well as Spanish.
- New: `fio` tests, `--size`, live temperature and Time Machine status.
- SMART is read as JSON, so figures no longer go missing with some regional formats.
- Fixed: the history table was empty (it used a command macOS does not have), and aliases ended up in the wrong file for zsh users.

Your `logs/ssd-history.csv` still works, but disks may have new names. Use `DISK_NAMES` to keep the old ones.

## Tests

```sh
tests/run.sh        # every script, in both languages, against simulated disks
```

## Credits

[smartmontools](https://www.smartmontools.org) reads the SMART data and [fio](https://github.com/axboe/fio) runs the benchmarks.

## License

[MIT](LICENSE)
