/*
   SPDX-License-Identifier: LGPL-3.0-or-later
 */

// Sorting music into Artist/Album folders with hostile tags: nothing may leave the music folder,
// nothing may be overwritten, and every folder name must be one the file system accepts.

#include "musicorganizer.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QHash>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::Literals::StringLiterals;

class MusicOrganizerTest : public QObject
{
    Q_OBJECT

private:
    static void makeFile(const QString &path, const QByteArray &content = "x")
    {
        QDir{}.mkpath(QFileInfo{path}.absolutePath());
        QFile file{path};
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(content);
    }

    static QStringList allFiles(const QString &root)
    {
        QStringList result;
        QDirIterator it{root, QDir::Files | QDir::Hidden | QDir::NoDotAndDotDot, QDirIterator::Subdirectories};
        while (it.hasNext()) {
            result.push_back(it.next());
        }
        result.sort();
        return result;
    }

private Q_SLOTS:

    void folderNameIsSafe_data()
    {
        QTest::addColumn<QString>("tag");
        QTest::newRow("slash") << u"AC/DC"_s;
        QTest::newRow("dotdot") << u".."_s;
        QTest::newRow("dotdot path") << u"../../etc"_s;
        QTest::newRow("dots only") << u"..."_s;
        QTest::newRow("hidden") << u".hidden"_s;
        QTest::newRow("trailing dots and spaces") << u"Album. . . "_s;
        QTest::newRow("spaces only") << u"   "_s;
        QTest::newRow("control chars") << u"a\nb\tc\u0001"_s;
        QTest::newRow("backslash colon") << u"C:\\Music"_s;
        QTest::newRow("long ascii") << QString{400, u'a'};
        QTest::newRow("long japanese") << QString{200, QChar{0x97f3}}; // 音: 3 bytes in UTF-8
        QTest::newRow("emoji at the cut") << (QString{119, u'a'} + u"\U0001F3B5\U0001F3B5"_s);
        QTest::newRow("long emoji") << QString{u"\U0001F3B8"_s}.repeated(150);
        QTest::newRow("combining") << u"e\u0301\u0301\u0301"_s.repeated(100);
        QTest::newRow("rtl") << u"\u0645\u0648\u0633\u064a\u0642\u0649"_s;
    }

    void folderNameIsSafe()
    {
        QFETCH(QString, tag);
        const auto name = MusicOrganizer::folderName(tag, u"Unknown"_s);

        QVERIFY(!name.isEmpty());
        QVERIFY(!name.contains(u'/'));
        QVERIFY(!name.startsWith(u'.'));
        QVERIFY(name != u".."_s);
        // a valid string: no half of an emoji left at the end
        QCOMPARE(QString::fromUtf8(name.toUtf8()), name);
        // file systems allow 255 bytes per name
        QVERIFY2(name.toUtf8().size() <= 255, qPrintable(u"%1 bytes"_s.arg(name.toUtf8().size())));

        // and the folder can really be made
        QTemporaryDir dir;
        QVERIFY(QDir{}.mkpath(dir.path() + u'/' + name));
    }

    void hostileTagsStayInsideAndNothingIsLost()
    {
        QTemporaryDir dir;
        const auto root = dir.path() + u"/Music"_s;
        const auto outside = dir.path() + u"/outside"_s;
        QDir{}.mkpath(outside);

        QHash<QString, MusicOrganizer::SongTags> tags;
        const auto add = [&](const QString &relative, const QString &artist, const QString &albumArtist, const QString &album) {
            const auto path = root + u'/' + relative;
            makeFile(path, relative.toUtf8());
            tags.insert(path, {true, artist, albumArtist, album});
        };
        add(u"in/a.mp3"_s, u"AC/DC"_s, {}, u"Back/In/Black"_s);
        add(u"in/b.mp3"_s, u"../../outside"_s, {}, u".."_s);
        add(u"in/c.mp3"_s, u".."_s, u"."_s, u"../.."_s);
        add(u"in/d.mp3"_s, QString{200, QChar{0x97f3}}, {}, QString{200, QChar{0x30a2}});
        add(u"in/e.mp3"_s, QString{u"\U0001F3B8"_s}.repeated(150), {}, u"Emoji"_s);
        // two songs with the same file name going to the same album: both must survive
        add(u"x/same.mp3"_s, u"Band"_s, {}, u"LP"_s);
        add(u"y/same.mp3"_s, u"Band"_s, {}, u"LP"_s);
        // names that only differ by case
        add(u"z/1.mp3"_s, u"The Band"_s, {}, u"Case"_s);
        add(u"z2/2.mp3"_s, u"the band"_s, {}, u"Case"_s);

        const auto before = allFiles(root).size();
        const auto result = MusicOrganizer::organize(root, {root}, [&](const QString &file) {
            return tags.value(file);
        });

        QCOMPARE(result.failed, 0);
        QCOMPARE(result.moved + result.alreadyInPlace, int(tags.size()));
        QCOMPARE(allFiles(root).size(), before);
        QVERIFY(allFiles(outside).isEmpty());
        const auto all = allFiles(root);
        for (const auto &file : all) {
            QVERIFY2(QDir::cleanPath(file).startsWith(root + u'/'), qPrintable(file));
        }
        QVERIFY(QFile::exists(root + u"/Band/LP/same.mp3"_s));
        QVERIFY(QFile::exists(root + u"/Band/LP/same (2).mp3"_s));
    }

    void sortingTwiceChangesNothing()
    {
        QTemporaryDir dir;
        const auto root = dir.path();
        makeFile(root + u"/loose.mp3"_s);
        const auto reader = [](const QString &) {
            return MusicOrganizer::SongTags{true, QString{200, QChar{0x97f3}}, {}, u"Album"_s};
        };
        const auto first = MusicOrganizer::organize(root, {root}, reader);
        QCOMPARE(first.moved, 1);
        const auto files = allFiles(root);
        const auto second = MusicOrganizer::organize(root, {root}, reader);
        QCOMPARE(second.moved, 0);
        QCOMPARE(second.alreadyInPlace, 1);
        QCOMPARE(allFiles(root), files);
    }

    void neverTheRootOrOutside()
    {
        QTemporaryDir dir;
        const auto root = dir.path() + u"/Music"_s;
        const auto outsideFile = dir.path() + u"/elsewhere.mp3"_s;
        makeFile(outsideFile);
        QDir{}.mkpath(root);
        const auto result = MusicOrganizer::organize(root, {outsideFile, dir.path(), u"/"_s}, [](const QString &) {
            return MusicOrganizer::SongTags{true, u"A"_s, {}, u"B"_s};
        });
        QCOMPARE(result.moved, 0);
        QVERIFY(QFile::exists(outsideFile));
        QCOMPARE(MusicOrganizer::organize(u"/"_s, {u"/tmp"_s}, {}).moved, 0);
    }
};

QTEST_GUILESS_MAIN(MusicOrganizerTest)

#include "musicorganizertest.moc"
