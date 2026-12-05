/*
   SPDX-FileCopyrightText: 2018 (c) Matthieu Gallien <matthieu_gallien@yahoo.fr>

   SPDX-License-Identifier: LGPL-3.0-or-later
 */

#ifndef FILESCANNER_H
#define FILESCANNER_H

#include "elisaLib_export.h"

#include "datatypes.h"

#include <memory>

class QFileInfo;
class QUrl;
class FileScannerPrivate;

class ELISALIB_EXPORT FileScanner
{
public:

    FileScanner();

    ~FileScanner();

    bool shouldScanFile(const QString &scanFile);

    DataTypes::TrackDataType scanOneFile(const QUrl &scanFile);

    DataTypes::TrackDataType scanOneFile(const QUrl &scanFile, const QFileInfo &scanFileInfo);

    QUrl searchForCoverFile(const QString &localFileName);

    /// off: only real tags, nothing guessed from the file name or looked up (used when moving files)
    void setGuessFromFileName(bool guess);

private:

    void scanProperties(const QString &localFileName, DataTypes::TrackDataType &trackData);

    /// artist and title from the file name, for songs without an artist tag
    void fillInFromFileName(const QString &fileName, DataTypes::TrackDataType &trackData);

    bool checkEmbeddedCoverImage(const QString &localFileName);

    std::unique_ptr<FileScannerPrivate> d;

    bool mGuessFromFileName = true;

};

#endif // FILESCANNER_H
