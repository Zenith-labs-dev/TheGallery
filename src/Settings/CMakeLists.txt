#
# SPDX-FileCopyrightText: 2025 George Florea Bănuș <georgefb899@gmail.com>
# SPDX-FileCopyrightText: 2026 Zenith Labs
#
# SPDX-License-Identifier: BSD-3-Clause
#

qt_add_library(settings STATIC)
add_library(Haruna::Settings ALIAS settings)
qt_add_qml_module(settings
    URI org.kde.haruna.settings
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/src/org/kde/haruna/settings
    VERSION 1.0
    RESOURCES
        # TMDB's own logo, unchanged (see its .license), in the credits of the About page
        icons/tmdb-logo-short.svg
    QML_FILES
        SettingsBasePage.qml
        DatabasePage.qml
        GeneralPage.qml
        PlaybackPage.qml
        VideoPage.qml
        AudioPage.qml
        SubtitlesPage.qml
        PlaylistPage.qml
        MousePage.qml
        ShortcutsPage.qml
        CustomCommandsPage.qml
        EditCustomCommand.qml
        DebugPage.qml
        SettingsWindow.qml
        OsdPage.qml
)

# -----------------------------------
# AudioSettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE audiosettings.kcfg
    CLASS_NAME AudioSettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

# -----------------------------------
# GeneralSettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE generalsettings.kcfg
    CLASS_NAME GeneralSettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

# -----------------------------------
# InformationSettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE informationsettings.kcfg
    CLASS_NAME InformationSettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

# -----------------------------------
# MouseSettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE mousesettings.kcfg
    CLASS_NAME MouseSettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

# -----------------------------------
# OsdSettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE osdsettings.kcfg
    CLASS_NAME OsdSettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

# -----------------------------------
# PlaybackSettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE playbacksettings.kcfg
    CLASS_NAME PlaybackSettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

# -----------------------------------
# PlaylistSettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE playlistsettings.kcfg
    CLASS_NAME PlaylistSettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

# -----------------------------------
# SubtitlesSettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE subtitlessettings.kcfg
    CLASS_NAME SubtitlesSettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

# -----------------------------------
# LibrarySettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE librarysettings.kcfg
    CLASS_NAME LibrarySettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

# -----------------------------------
# VideoSettings
# -----------------------------------
kconfig_target_kcfg_file(settings
    FILE videosettings.kcfg
    CLASS_NAME VideoSettings

    MUTATORS
    SINGLETON
    GENERATE_MOC
    DEFAULT_VALUE_GETTERS
    GENERATE_PROPERTIES
    PARENT_IN_CONSTRUCTOR
    QML_REGISTRATION
)

target_sources(settings PRIVATE foldernames.h foldernames.cpp)
target_include_directories(settings PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})

target_link_libraries(settings
    PRIVATE
        KF6::ConfigCore
        KF6::ConfigGui
)
