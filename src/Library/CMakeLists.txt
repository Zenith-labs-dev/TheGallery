#
# SPDX-FileCopyrightText: 2026 Haruna contributors
#
# SPDX-License-Identifier: BSD-3-Clause
#

find_package(Qt6 REQUIRED COMPONENTS Network)
# icon presets are .zip files
find_package(KF6Archive REQUIRED)

set_source_files_properties(Tuning.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_library(library STATIC)
add_library(Haruna::Library ALIAS library)
qt_add_qml_module(library
    URI org.kde.haruna.library
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/src/org/kde/haruna/library
    IMPORT_PATH ${CMAKE_BINARY_DIR}
    # the font of the "Elegance" header (SIL Open Font License), with its licence file
    RESOURCES
        fonts/CormorantGaramond-Italic.ttf
        fonts/CormorantGaramond-OFL.txt
    QML_FILES
        Backdrop.qml
        CategoryCard.qml
        CategoryTile.qml
        ChangePosterDialog.qml
        EpisodeTile.qml
        LibraryView.qml
        PosterTile.qml
        SeasonTile.qml
        TabLabel.qml
        TabLabelBox.qml
        PresetBox.qml
        PresetDialogs.qml
        PresetBrowser.qml
        TipButton.qml
        ColumnsToggle.qml
        ElegancePage.qml
        EleganceButton.qml
        ShowArrow.qml
        PresetSaveDialog.qml
        PresetEquipDialog.qml
        PerRowBox.qml
        RulerSlider.qml
        Tuning.qml
        TuningPanel.qml
    SOURCES
        library.h
        library.cpp
        introstore.h
        introstore.cpp
        episodethumbnails.h
        episodethumbnails.cpp
        posterstore.h
        posterstore.cpp
        tuningstore.h
        tuningstore.cpp
        watchhistory.h
        watchhistory.cpp
        hiddenstore.h
        hiddenstore.cpp
        presetstore.h
        presetstore.cpp
        presetequip.h
        presetequip.cpp
)

# the spacing defaults locked in from the tuning panel
qt_add_resources(library tuning_defaults
    PREFIX /haruna
    FILES tuning-defaults.json
)

target_link_libraries(library PRIVATE
    Qt6::Core
    Qt6::DBus
    Qt6::Gui
    Qt6::Network
    Qt6::Qml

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
