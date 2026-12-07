#
# SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
# SPDX-FileCopyrightText: 2026 Zenith Labs
#
# SPDX-License-Identifier: GPL-3.0-or-later
#

set(ICONS_FOLDER ${PROJECT_SOURCE_DIR}/data/icons)
set(ICON_FILES
    ${ICONS_FOLDER}/sc-apps-io.github.zenith_labs_dev.TheGallery.svg
    ${ICONS_FOLDER}/16-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/22-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/32-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/44-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/48-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/64-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/128-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/150-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/256-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/310-apps-io.github.zenith_labs_dev.TheGallery.png
    ${ICONS_FOLDER}/512-apps-io.github.zenith_labs_dev.TheGallery.png
)

# used in src/CMakeLists.txt
set(DATA_ICONS ${ICON_FILES} PARENT_SCOPE)

ecm_install_icons(
    ICONS ${ICON_FILES}
    DESTINATION ${KDE_INSTALL_ICONDIR}
    THEME hicolor
)

install(FILES io.github.zenith_labs_dev.TheGallery.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES color-schemes/GalleryDark.colors DESTINATION ${KDE_INSTALL_DATADIR}/color-schemes)
install(FILES io.github.zenith_labs_dev.TheGallery.metainfo.xml DESTINATION ${KDE_INSTALL_METAINFODIR})
