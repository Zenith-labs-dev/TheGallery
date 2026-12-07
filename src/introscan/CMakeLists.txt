#
# SPDX-FileCopyrightText: 2026 Haruna contributors
# SPDX-FileCopyrightText: 2026 Zenith Labs
#
# SPDX-License-Identifier: BSD-3-Clause
#

# haruna-introscan: finds the intro and the credits of the episodes of one season by
# comparing audio fingerprints (Chromaprint). Run by the app in the background.
find_package(PkgConfig REQUIRED)
pkg_check_modules(CHROMAPRINT REQUIRED IMPORTED_TARGET libchromaprint)

qt_add_executable(haruna-introscan main.cpp)

target_link_libraries(haruna-introscan PRIVATE
    Qt6::Core
    PkgConfig::CHROMAPRINT
)

set_target_properties(haruna-introscan PROPERTIES OUTPUT_NAME thegallery-introscan)
install(TARGETS haruna-introscan DESTINATION ${KDE_INSTALL_BINDIR})
