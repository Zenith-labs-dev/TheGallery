<!--
SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
SPDX-FileCopyrightText: 2026 Zenith Labs

SPDX-License-Identifier: CC-BY-4.0
-->

<p align="center">
  <img src="./data/icons/128-apps-io.github.zenith_labs_dev.TheGallery.png" width="128" alt="The Gallery icon">
</p>

<h1 align="center">The Gallery</h1>

<p align="center"><em>"Excellence is a necessity."</em> — Zenith Labs</p>

<p align="center">
  Your TV shows and movies as a beautiful library, with a player built in.<br>
  Free and open source, by Zenith Labs.
</p>

![The Gallery's home screen](./screenshots/home.png)

**Your videos are safe.** The Gallery only ever reads your video files. It can't change, move or delete them, and your drives are read-only to it. It only saves to its own settings, your Gallery Presets and Gallery screenshots folders, and an export folder you choose yourself, and moves presets you delete to the Trash.

## Features

- **A library, not a file list.** Point it at your folders and browse your shows and movies by poster.
- **Posters found for you.** Missing posters are looked up online, and you can pick a different one any time.
- **Seasons as folders.** Each show opens to its season folders and episode thumbnails, and remembers where you stopped.
- **Movie pages.** Description, year, runtime and cast, with a Play button that resumes where you left off.
- **Icon presets.** Dress up a show's season folders with a preset pack, or save your own to share.
- **A real player built in.** Plays with mpv, can skip intros and credits, and can send the video to a second screen such as a TV.
- **Find more to watch.** Links to look up a show or movie on Blu-ray.

## Getting started

### Install

A Flatpak is coming soon.

### Build from source

You need [Flatpak](https://flatpak.org/setup/) with the Flathub remote set up. Then:

```bash
git clone https://github.com/Zenith-labs-dev/TheGallery.git
cd TheGallery
flatpak install flathub org.flatpak.Builder
flatpak run org.flatpak.Builder --user --install --force-clean \
    --install-deps-from=flathub --state-dir=../gallery-build/state \
    ../gallery-build/app io.github.zenith_labs_dev.TheGallery.yml
flatpak run io.github.zenith_labs_dev.TheGallery
```

The first build takes a while, because it also builds mpv.

### Lay out your folders

Give each show its own folder, with a folder per season inside it:

```
TV Shows/
  Some Show/
    Season 1/
      Some Show S01E01.mkv
      Some Show S01E02.mkv
    Season 2/
      ...
Movies/
  Some Movie (1999).mkv
```

On first start, choose the drive or folder that holds these, and say which folders are shows and which are movies.

## Support

The Gallery is free. If you enjoy it, you can support its development:

- [Ko-fi](https://ko-fi.com/zenithlabsdev)
- [Patreon](https://patreon.com/zenithlabs)

## Credits and licence

The Gallery is based on [Haruna](https://haruna.kde.org), the media player by George Florea Bănuș and the Haruna contributors. Please don't report bugs in The Gallery to Haruna or KDE.

Copyright (C) 2026 Zenith Labs. Licensed under the [GNU General Public License, version 3 or later](./LICENSES/GPL-3.0-or-later.txt).

This product uses the TMDB API but is not endorsed or certified by TMDB.

Genre folder pictures: images from Pixabay by Vilkasss, betidraws, stefaniejockschat, natureworks, neymark195 and darksouls1 (some edited by Zenith Labs); Science Fiction is original artwork by Zenith Labs.

Movie descriptions come from [Wikipedia](https://www.wikipedia.org) and are available under the [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) licence.
