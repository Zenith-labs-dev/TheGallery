/*
 * SPDX-FileCopyrightText: 2026 Haruna contributors
 * SPDX-FileCopyrightText: 2026 Zenith Labs
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef DATAMOVE_H
#define DATAMOVE_H

#include <QString>

/**
 * The app used to be called Haruna and kept its settings, data and cache in folders of that
 * name. On the first start under its own name these are copied to the new folders: copied,
 * every copy compared with its original, and only then put in place. The folders of before
 * are only read and stay exactly as they are.
 */
namespace DataMove
{
// Copies what there is to copy, once. False when it could not be done (nothing is in place
// then, and error says why).
bool run(QString *error);
}

#endif // DATAMOVE_H
