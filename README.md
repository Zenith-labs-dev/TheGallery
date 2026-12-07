<!--
SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
SPDX-FileCopyrightText: 2026 Zenith Labs

SPDX-License-Identifier: CC-BY-4.0
-->

# The Gallery

A TV-show and movie library player by Zenith Labs.

Copyright (C) 2026 Zenith Labs. Licensed under the GNU General Public License, version 3 or
later (see [LICENSES/GPL-3.0-or-later.txt](./LICENSES/GPL-3.0-or-later.txt)).

The Gallery is a fork of [Haruna](https://haruna.kde.org), the media player by George Florea
Bănuș and the Haruna contributors, which is licensed under GPL-3.0-or-later. Haruna's copyright
notices are kept in every file, and its own README follows below unchanged. Bugs in The Gallery
are not Haruna's: please do not report them to KDE.

It plays video with [mpv](https://mpv.io) and is built with Qt and KDE Frameworks. Movie details
come from TMDB, Wikipedia and Wikidata: this product uses the TMDB API but is not endorsed or
certified by TMDB.

----

# Haruna's README

### [Read before reporting a bug or requesting a feature](./bugs_and_feature_requests.md)

----

#### Donate: [GitHub Sponsors](https://github.com/sponsors/g-fb) | [Liberapay](https://liberapay.com/gfb/) | [PayPal](https://paypal.me/georgefloreabanus)

# Haruna

Haruna is an open source media player built with Qt/QML and libmpv.

![Haruna main window](./data/screenshots/haruna-dark.png)
For more screnshots go to [Haruna's website](https://haruna.kde.org)

# Install

<a href='https://flathub.org/en/apps/org.kde.haruna'><img width='190px' alt='Download on Flathub' src='https://flathub.org/assets/badges/flathub-badge-en.png'/></a>

```
flatpak install flathub org.kde.haruna
flatpak run org.kde.haruna
```

[Flatpak setup guide](https://flatpak.org/setup/)

# Features

these are just some features that set Haruna apart from others players

- video preview on seek/progress bar

- play online videos, through youtube-dl

- toggle playlist with mouse-over, playlist overlays the video

- auto skip chapter containing certain words

- configurable shortcuts and mouse buttons

- quick jump to next chapter by middle click on progress bar

- custom mpv commands, can be run at start up or on keyboard shortcut

# Dependencies
Dependencies will be printed by `cmake` when building.

# Build

```bash
git clone https://invent.kde.org/multimedia/haruna.git
cd haruna
cmake -B build -G Ninja
cmake --build build
cmake --install build
```
