# linux-backup

Configs, scripts and icons from my desktop PC, which runs
[CachyOS](https://cachyos.org) with KDE Plasma 6 on Wayland, and the guide I use
to set it up again.

This is first of all a backup for my own setup, not a dotfiles framework, so
there is no installer. You are welcome to copy anything useful, but check
usernames, paths, IP addresses and disk UUIDs first, as they are set for my
machine.

**Start with [`Linux_Reference.pdf`](Linux_Reference.pdf).** It covers the whole
setup, from installing CachyOS to restoring each file here, and has the
instructions for the scripts, services and pacman hooks.

## Contents

| Path | What it holds |
|---|---|
| [`Linux_Reference.pdf`](Linux_Reference.pdf) | Installation and setup guide |
| [`Linux Reference`](Linux%20Reference) | LaTeX source and images for the guide |
| [`linux`](linux) | Config files, in the same folder layout as on the PC |
| [`fish scripts`](fish%20scripts) | Scripts for the [fish](https://fishshell.com) shell |
| [`icons`](icons) | Icons for the dock, the system tray and mpv |
| `pkg-backup-*.txt` | Installed packages, saved with `pkg backup` |
| `lsblk-a.txt`, `lsblk-f.txt` | Drives and partitions |
| `bookmarks_*.html` | Browser bookmarks |

## Configs

| Folder | Goes to |
|---|---|
| [`linux/home`](linux/home) | `~` |
| [`linux/etc`](linux/etc) | `/etc` |
| [`linux/usr`](linux/usr) | `/usr` |
| [`linux/boot`](linux/boot) | `/boot` |

Don't copy `linux/etc/fstab` or `linux/boot/limine.conf` over the files on a new
install, or it may not start. The guide shows which lines to take from them.

Some things that may be useful to others:

- [`pkg`](linux/home/.config/fish/functions/pkg.fish): one fish command for
  pacman, the AUR (through `paru`) and Flatpak. Run `pkg --help` for the commands.
- [`gpu-awake`](linux/usr/local/bin/gpu-awake): stops the stutter when switching
  desktops after a pause, by keeping an NVIDIA card from slowing down too far.
- [`devialet-volume.lua`](linux/home/.config/mpv/scripts/devialet-volume.lua):
  lets the mouse wheel in mpv control a Devialet Expert amplifier, together with
  [devialet-expert-remote-kde](https://github.com/ekmanch/devialet-expert-remote-kde).
- [Pacman hooks](linux/etc/pacman.d/hooks): remove empty download folders, clean
  up old Rust builds, and give ChatGPT a white tray icon.

## Scripts

- [`lg-pc-mode.fish`](fish%20scripts/lg-pc-mode.fish) turns on an LG webOS TV
  at boot and after resume from suspend, switches it to the PC, and marks that
  HDMI input as a PC. Used with an LG C2. Setup and pairing are in section 3.3
  of the guide.
- [`flac2aiff.fish`](fish%20scripts/flac2aiff.fish) converts a folder or `.zip`
  of FLAC files to AIFF without loss. It keeps the folder structure, bit depth
  and common tags, and skips files that are already converted. It needs `ffmpeg`,
  and `unzip` for zip files.

  ```fish
  ./flac2aiff.fish /path/to/flac-folder /path/to/output-folder
  ```

## Icons

| Folder | What it holds |
|---|---|
| [`dock`](icons/dock) | Round app icons in a shared 512×512 SVG format. [`icons.json`](icons/dock/icons.json) describes the format and tracks the icons. |
| [`system_tray`](icons/system_tray) | ChatGPT tray icon |
| [`tela-system-tray-icons`](icons/tela-system-tray-icons) | Tela tray icons merged with Breeze, and a backup of the original Tela status icons |
| [`mpv-modernz-custom-icons`](icons/mpv-modernz-custom-icons) | Thin-outline icons for ModernZ, an on-screen controller for mpv, with the scripts that build them. See section 3.7 of the guide. |

The ModernZ icons, before and after:

![Original and thin-outline ModernZ icons](icons/mpv-modernz-custom-icons/preview.png)

## Rebuild the guide

This needs XeLaTeX and the fonts Carlito and DejaVu Sans Mono. Run `xelatex`
three times, so that the table of contents and section numbers are right:

```fish
cd "Linux Reference"
```

```fish
for i in 1 2 3; xelatex main.tex; end
```

```fish
mv main.pdf ../Linux_Reference.pdf
```

## Third-party work

App logos and names belong to their owners. The Tela, Breeze and Material icons
that some files are based on, the `archsimpleblue` splash screen and
`modernz.lua` keep their original licenses.
