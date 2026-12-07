/*
 * SPDX-FileCopyrightText: 2020 George Florea Bănuș <georgefb899@gmail.com>
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include <QApplication>
#include <QCommandLineParser>
#include <QIcon>
#include <QMessageBox>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickStyle>
#include <QQuickWindow>

#include <KLocalizedQmlContext>
#include <KLocalizedString>

#include <KDSingleApplication>

#include "application.h"
#include "datamove.h"
#include "foldernames.h"
#include "generalsettings.h"
#include "thumbnailimageprovider.h"

#ifdef QT_DEBUG
#include <QElapsedTimer>
#endif

using namespace Qt::StringLiterals;

static const auto INITIAL_STYLE = QQuickStyle::name();

int main(int argc, char *argv[])
{
#ifdef QT_DEBUG
    QElapsedTimer timer;
    timer.start();
#endif
    qSetMessagePattern(u"%{function}() : %{message}\n"_s);

    QApplication::setOrganizationName(u"KDE"_s);
    QApplication::setApplicationName(u"The Gallery"_s);
    QApplication::setOrganizationDomain(u"kde.org"_s);
    QApplication::setApplicationDisplayName(u"The Gallery"_s);
    QApplication::setApplicationVersion(Application::version());

    // required by mpv
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);

    QIcon::setFallbackThemeName(u"breeze"_s);

    QApplication qApplication(argc, argv);
    QApplication::setWindowIcon(QIcon::fromTheme(u"io.github.zenith_labs_dev.TheGallery"_s));

    bool handledByQPT = INITIAL_STYLE != QQuickStyle::name();
    if (qEnvironmentVariableIsEmpty("QT_QUICK_CONTROLS_STYLE") && !handledByQPT) {
        QQuickStyle::setStyle(u"org.kde.desktop"_s);
        QQuickStyle::setFallbackStyle(u"Fusion"_s);
    }

    // what the app had when it was still called Haruna comes along, before anything is read
    QString moveError;
    while (!DataMove::run(&moveError)) {
        QMessageBox box(QMessageBox::Warning,
                        u"The Gallery"_s,
                        u"Your settings and library data from Haruna could not be copied over."_s,
                        QMessageBox::Retry | QMessageBox::Close);
        box.setInformativeText(moveError + u"\n\nNothing was changed or lost: the Haruna folders are as they were. "
                                           "Close every Haruna window, then try again."_s);
        if (box.exec() != QMessageBox::Retry) {
            return EXIT_FAILURE;
        }
        moveError.clear();
    }

    auto *application = Application::instance();

    KDSingleApplication kdsApp;
    if (kdsApp.isPrimaryInstance()) {
        // (not by a second window of the app: the first one is using the folders)
        FolderNames::renameOldFolders();
        QObject::connect(&kdsApp, &KDSingleApplication::messageReceived, &qApplication, [=](const QByteArray &message) {
            QString file;
            QString token;

            QByteArray byteArray{message};
            QDataStream dataStream(&byteArray, QIODevice::ReadOnly);
            dataStream >> file >> token;

            application->handleSecondayInstanceMessage(file.toUtf8(), token);
        });
    } else {
        if (GeneralSettings::useSingleInstance()) {
            QCommandLineParser clParser;
            clParser.process(qApplication);
            if (!clParser.positionalArguments().isEmpty()) {
                const QString file = clParser.positionalArguments().constFirst();
                const QString token = qEnvironmentVariable("XDG_ACTIVATION_TOKEN");

                QByteArray byteArray;
                QDataStream dataStream(&byteArray, QIODevice::WriteOnly);
                dataStream << file << token;

                kdsApp.sendMessage(byteArray);
            }
            exit(EXIT_SUCCESS);
        }
    }

    QQmlApplicationEngine engine(&qApplication);

    KLocalization::setupLocalizedContext(&engine);

    engine.addImageProvider(u"thumbnail"_s, new ThumbnailImageProvider());
    engine.loadFromModule("org.kde.haruna", "Main");

    application->setQmlEngine(&engine);

#ifdef QT_DEBUG
    qDebug() << timer.elapsed() << "ms elapsed";
#endif
    return QApplication::exec();
}
