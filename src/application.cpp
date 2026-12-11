/*
 * SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "application.h"

#include <algorithm>

#include <QAbstractItemModel>
#include <QApplication>
#include <QCursor>
#include <QCommandLineParser>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQuickView>
#include <QStandardPaths>
#include <QStyle>
#include <QStyleFactory>
#include <QThread>
#include <QThreadPool>
#include <QUrlQuery>
#include <commandlineoptions.h>

#include "kconfig_version.h"
#include <KAboutData>
#include <KColorSchemeManager>
#include <KCrash>
#include <KFileItem>
#include <KLocalizedString>
#include <KWindowSystem>

#include "audiosettings.h"
#include "generalsettings.h"
#include "haruna-version.h"
#include "informationsettings.h"
#include "miscutils.h"
#include "mousesettings.h"
#include "pathutils.h"
#include "playbacksettings.h"
#include "playlistsettings.h"
#include "subtitlessettings.h"
#include "videosettings.h"
#include "worker.h"
#include "youtube.h"

using namespace Qt::StringLiterals;

bool ApplicationEventFilter::eventFilter(QObject *obj, QEvent *event)
{
    switch (event->type()) {
    case QEvent::KeyPress: {
        const auto *keyEvent = static_cast<QKeyEvent *>(event);
        if (keyEvent->key() == Qt::Key_Alt) {
            Q_EMIT altKeyPressed();
        }
        break;
    }
    case QEvent::KeyRelease: {
        const auto *keyEvent = static_cast<QKeyEvent *>(event);
        if (keyEvent->key() == Qt::Key_Alt) {
            Q_EMIT altKeyReleased();
        }
        break;
    }
    case QEvent::Leave:
        Q_EMIT applicationMouseLeave();
        break;
    case QEvent::Enter:
        Q_EMIT applicationMouseEnter();
        break;
    default:
        break;
    }
    return QObject::eventFilter(obj, event);
}

Application *Application::instance()
{
    static Application app;
    return &app;
}

Application *Application::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

Application::Application()
    : QObject{nullptr}
    , m_schemes(KColorSchemeManager::instance())
    , m_systemDefaultStyle(QApplication::style()->objectName())
    , m_appEventFilter{std::make_unique<ApplicationEventFilter>()}
{
    if (GeneralSettings::guiStyle() != u"System"_s) {
        QApplication::setStyle(GeneralSettings::guiStyle());
    }

    KLocalizedString::setApplicationDomain("haruna");

    // the normal arrow everywhere, see setCursorHidden()
    QGuiApplication::setOverrideCursor(Qt::ArrowCursor);

    setupWorkerThread();
    setupAboutData();

    KCrash::initialize();

    connect(PathUtils::instance(), &PathUtils::error, MiscUtils::instance(), &MiscUtils::error);
}

Application::~Application() = default;

bool Application::actionsEnabled()
{
    return m_actionsEnabled;
}

bool Application::isPopupOpen(QQuickItem *overlay) const
{
    // popups that are a window of their own
    const auto windows = QGuiApplication::topLevelWindows();
    for (const auto *window : windows) {
        if (window->isVisible() && window->type() == Qt::Popup) {
            return true;
        }
    }
    if (overlay == nullptr) {
        return false;
    }
    // the others are in the overlay, each in an item that belongs to the popup
    const auto items = overlay->childItems();
    return std::any_of(items.cbegin(), items.cend(), [](const QQuickItem *item) {
        const auto *popup = item->parent();
        return item->isVisible() && popup != nullptr && popup->inherits("QQuickPopup") && !popup->inherits("QQuickToolTip");
    });
}

void Application::setActionsEnabled(bool enable)
{
    if (enable == actionsEnabled()) {
        return;
    }
    m_actionsEnabled = enable;
    Q_EMIT actionsEnabledChanged();
}

bool Application::isAltKeyPressed() const
{
    return m_isAltKeyPressed;
}

void Application::setIsAltKeyPressed(bool newIsAltKeyPressed)
{
    if (m_isAltKeyPressed == newIsAltKeyPressed) {
        return;
    }
    m_isAltKeyPressed = newIsAltKeyPressed;
    Q_EMIT isAltKeyPressedChanged();
}

void Application::setupEventFilter(QObject *object)
{
    // used to hide playlist when mouse leaves the application
    // while moving between monitors while in fullscreen
    // and detecting if alt key is pressed to show tooltips even when they are disabled in settings
    object->installEventFilter(m_appEventFilter.get());

    QObject::connect(m_appEventFilter.get(), &ApplicationEventFilter::applicationMouseLeave, this, &Application::qmlApplicationMouseLeave);
    QObject::connect(m_appEventFilter.get(), &ApplicationEventFilter::applicationMouseEnter, this, &Application::qmlApplicationMouseEnter);

    QObject::connect(m_appEventFilter.get(), &ApplicationEventFilter::altKeyPressed, this, [this]() {
        setIsAltKeyPressed(true);
    });
    QObject::connect(m_appEventFilter.get(), &ApplicationEventFilter::altKeyReleased, this, [this]() {
        setIsAltKeyPressed(false);
    });
}

void Application::setCursorHidden(bool hidden)
{
    QGuiApplication::changeOverrideCursor(hidden ? Qt::BlankCursor : Qt::ArrowCursor);
}

void Application::setupWorkerThread()
{
    auto *worker = Worker::instance();
    auto *thread = new QThread();
    worker->moveToThread(thread);
    QObject::connect(thread, &QThread::finished, worker, &Worker::deleteLater);
    QObject::connect(thread, &QThread::finished, thread, &QThread::deleteLater);
    thread->start();
}

void Application::aboutDataAddComponent(const KAboutComponent &component)
{
    m_aboutData.addComponent(component);
}

KAboutData Application::aboutData()
{
    return m_aboutData;
}

void Application::setupAboutData()
{
    m_aboutData.setComponentName(u"thegallery"_s);
    m_aboutData.setDisplayName(u"The Gallery"_s);
    m_aboutData.setVersion(Application::version().toUtf8());
    m_aboutData.setShortDescription(u"A TV-show and movie library player by Zenith Labs, based on Haruna"_s);
    m_aboutData.setLicense(KAboutLicense::GPL_V3, KAboutLicense::OrLaterVersions);
    // (the fork's own line first; Haruna's, as Haruna states it, stays)
    m_aboutData.setCopyrightStatement(u"Copyright (C) 2026 Zenith Labs\nHaruna: %1 George Florea Bănuș and the Haruna contributors"_s.arg(
        i18nc("copyright statement, use copyright symbol and en dash for the year range", "© 2019–2025")));
    m_aboutData.setHomepage(u"https://zenith-labs-dev.github.io"_s);
    // (not KDE's bug tracker: Haruna's developers are not the ones to ask about this fork)
    m_aboutData.setBugAddress("https://zenith-labs-dev.github.io");
    m_aboutData.setDesktopFileName(u"io.github.zenith_labs_dev.TheGallery"_s);
    m_aboutData.setOtherText(u"Based on Haruna (https://haruna.kde.org) by George Florea Bănuș and the Haruna contributors"_s);

    m_aboutData.setUrl(KAboutData::Donation, u"https://github.com/sponsors/g-fb"_s);

    m_aboutData.addAuthor(u"Zenith Labs"_s, u"The Gallery"_s, QString{}, u"https://zenith-labs-dev.github.io"_s);
    m_aboutData.addAuthor(i18nc("@info:credit", "George Florea Bănuș"),
                          u"Developer of Haruna, the player The Gallery is based on"_s,
                          u"georgefb899@gmail.com"_s,
                          u"https://georgefb.com"_s);

    // what it is made with, each with its licence (shown on the About page, see SettingsWindow.qml)
    m_aboutData.addComponent(u"Haruna"_s,
                             u"The video player The Gallery is a fork of"_s,
                             QString{},
                             u"https://haruna.kde.org"_s,
                             KAboutLicense::GPL_V3);
    m_aboutData.addComponent(u"Qt"_s, u"Application framework"_s, QString::fromLatin1(qVersion()), u"https://www.qt.io"_s, KAboutLicense::LGPL_V3);
    m_aboutData.addComponent(u"KDE Frameworks"_s,
                             u"Libraries by the KDE community"_s,
                             QStringLiteral(KCONFIG_VERSION_STRING),
                             u"https://develop.kde.org/products/frameworks"_s,
                             KAboutLicense::LGPL_V2_1);

    QPointer self(this);
    QThreadPool::globalInstance()->start([self]() {
        if (!self) {
            return;
        }

        YouTube yt;
        if (yt.youtubeDlExecutable().isEmpty()) {
            return;
        }
        QProcess ytdlpProcess;
        ytdlpProcess.setProgram(yt.youtubeDlExecutable());
        ytdlpProcess.setArguments({u"--version"_s});
        ytdlpProcess.start();
        ytdlpProcess.waitForFinished(2000);

        auto ytdlpVersion = ytdlpProcess.readAllStandardOutput().simplified();
        QMetaObject::invokeMethod(self, [self, ytdlpVersion]() {
            if (!self) {
                return;
            }

            self->m_aboutData.addComponent(u"yt-dlp"_s,
                                           i18n("Feature-rich command-line audio/video downloader"),
                                           QString::fromUtf8(ytdlpVersion),
                                           u"https://github.com/yt-dlp/yt-dlp"_s,
                                           u"https://unlicense.org"_s);
            KAboutData::setApplicationData(self->m_aboutData);
        });
    });

    const auto parser = CommandLineOptions::instance().parser();
    m_aboutData.setupCommandLine(parser.get());
    m_aboutData.processCommandLine(parser.get());

    KAboutData::setApplicationData(m_aboutData);
}

QString Application::version()
{
    return QString::fromStdString(HARUNA_VERSION_STRING);
}

QList<QUrl> Application::urls()
{
    return m_urls;
}

QUrl Application::url(uint index)
{
    if (m_urls.isEmpty() || index >= m_urls.size()) {
        return {};
    }

    return m_urls.at(index);
}

void Application::addUrl(const QString &value)
{
    m_urls.append(QUrl::fromUserInput(value, QDir::currentPath()));
}

void Application::handleSecondayInstanceMessage(const QByteArray &message, const QString &activationToken)
{
    auto msgString = QString::fromStdString(message.data());
    QFileInfo fileInfo{msgString};
    if (fileInfo.exists() && fileInfo.isFile()) {
        Q_EMIT openUrl(QUrl::fromUserInput(msgString));
        qputenv("XDG_ACTIVATION_TOKEN", activationToken.toUtf8());
        raiseWindow();
    }
}

QStringList Application::availableGuiStyles()
{
    return QStyleFactory::keys();
}

void Application::setGuiStyle(const QString &style)
{
    if (style == u"Default"_s) {
        QApplication::setStyle(m_systemDefaultStyle);
        return;
    }
    QApplication::setStyle(style);
}

QAbstractItemModel *Application::colorSchemesModel()
{
    return m_schemes->model();
}

QQmlApplicationEngine *Application::qmlEngine() const
{
    return m_qmlEngine;
}

void Application::setQmlEngine(QQmlApplicationEngine *_qmlEngine)
{
    m_qmlEngine = _qmlEngine;
}

void Application::activateColorScheme(const QString &name)
{
    m_schemes->activateScheme(m_schemes->indexForScheme(name));
}

int Application::frameworksVersionMinor()
{
    return KCONFIG_VERSION_MINOR;
}

int Application::qtMajorVersion()
{
    return QT_VERSION_MAJOR;
}

void Application::raiseWindow()
{
    QObject *rootObject = m_qmlEngine->rootObjects().constFirst();
    if (rootObject == nullptr) {
        return;
    }

    QWindow *window = qobject_cast<QWindow *>(rootObject);
    if (window != nullptr) {
        KWindowSystem::updateStartupId(window);
        KWindowSystem::activateWindow(window);
    }
}

#include "moc_application.cpp"
