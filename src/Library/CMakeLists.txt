#
# SPDX-FileCopyrightText: 2026 Haruna contributors
# SPDX-FileCopyrightText: 2026 Zenith Labs
#
# SPDX-License-Identifier: BSD-3-Clause
#

find_package(Qt6 REQUIRED COMPONENTS Network)
# icon presets are .zip files
find_package(KF6Archive REQUIRED)

set_source_files_properties(Tuning.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
set_source_files_properties(Shop.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
set_source_files_properties(Links.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_library(library STATIC)
add_library(Haruna::Library ALIAS library)
qt_add_qml_module(library
    URI org.kde.haruna.library
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/src/org/kde/haruna/library
    IMPORT_PATH ${CMAKE_BINARY_DIR}
    RESOURCES
        # the paintbrush of the "Presets" button
        icons/presets-brush.svg
        # Patreon's own logo, unchanged (see its .license), on the Patreon button
        icons/patreon-lockup-horizontal-black.svg
        icons/example-preset/show.png
        icons/example-preset/season-1.png
        icons/example-preset/season-2.png
        icons/example-preset/season-3.png
    QML_FILES
        Backdrop.qml
        BarDragArea.qml
        BarOutline.qml
        CategoryCard.qml
        DonateDialog.qml
        CategoryTile.qml
        ChangePosterDialog.qml
        EpisodeTile.qml
        LibraryView.qml
        PlayingOutline.qml
        PosterHalo.qml
        PosterTile.qml
        SeasonTile.qml
        TabLabel.qml
        TileGlow.qml
        TabLabelBox.qml
        TopBarLayout.qml
        PresetBox.qml
        PresetDialogs.qml
        ColumnsToggle.qml
        ElegancePage.qml
        EleganceButton.qml
        ShowArrow.qml
        LibrarySetup.qml
        FolderKindDialog.qml
        MovieDetailPage.qml
        PageFade.qml
        SkippedNote.qml
        HoverOutline.qml
        BarButton.qml
        MoviesInDialog.qml
        GetMoreDialog.qml
        Shop.qml
        Links.qml
        PresetPreview.qml
        PresetSaveDialog.qml
        PresetEquipDialog.qml
        PerRowBox.qml
        RulerSlider.qml
        Tuning.qml
    SOURCES
        library.h
        library.cpp
        libraries.h
        libraries.cpp
        introstore.h
        introstore.cpp
        episodethumbnails.h
        episodethumbnails.cpp
        posterstore.h
        posterstore.cpp
        tuningstore.h
        tuningstore.cpp
        itemorder.h
        titlesuggest.h
        titlesuggest.cpp
        movieinfo.h
        movieinfo.cpp
        watchhistory.h
        watchhistory.cpp
        hiddenstore.h
        hiddenstore.cpp
        seasonorder.h
        seasonorder.cpp
        presetstore.h
        presetstore.cpp
        presetequip.h
        presetequip.cpp
)

target_link_libraries(library PRIVATE
    Qt6::Core
    Qt6::DBus
    Qt6::Gui
    Qt6::Network
    Qt6::Qml
    Qt6::Quick

    KF6::ConfigCore
    KF6::ConfigGui
    KF6::Archive

    Haruna::FrameDecoder
    Haruna::Settings
)

target_include_directories(library
    PRIVATE
        ../framedecoder
        ${FFMPEG_INCLUDE_DIRS}
)
