/*
   SPDX-FileCopyrightText: 2026 Ian Monroe <imonroe@kde.org>

   SPDX-License-Identifier: LGPL-3.0-or-later
 */

#include "audiowrapper.h"

#include "dragonLogging.h"
#include "elisa_settings.h"
#include "powermanagementinterface.h"

#include <QElapsedTimer>
#include <QTimer>

#include <DragonAudioOutput>
#include <DragonIcyMetadata>
#include <DragonPlayer>

#include <algorithm>
#include <cmath>
#include <optional>

#include <chrono>

using namespace std::chrono_literals;

/*
 * Crossfade (fork addition, see the CrossfadeSeconds setting; off by default)
 *
 * Two players take turns. Elisa arms the next song through the gapless path
 * (aboutToFinish -> setNextSource). When crossfade is on, a few seconds before
 * the current song ends the other player starts that next song at volume 0 and
 * becomes the active one, while the previous one keeps playing and fades out.
 * Everything outside this class only ever sees the active player, and the
 * switch is reported as a gapless trackChanged, so the playlist moves on
 * exactly as it does for a gapless transition.
 * With crossfade off (or for radios and very short songs) only the gapless
 * path of the active player is used, as upstream.
 */

class AudioWrapperPrivate
{
public:
    PowerManagementInterface mPowerInterface;

    DragonPlayer mPlayerA;

    DragonPlayer mPlayerB;

    // the player everything else sees and controls
    DragonPlayer *mPlayer = &mPlayerA;

    // the previous song while it fades out, or nullptr
    DragonPlayer *mFadingPlayer = nullptr;

    // volume (0.0-1.0 slider position) and mute state chosen by the user, for both players
    qreal mUserVolume = 1.0;

    bool mMuted = false;

    // a volume change made here (fading), not by the user or the system
    bool mApplyingVolume = false;

    // the next song armed by Elisa for a gapless or crossfaded transition
    QUrl mNextSource;

    QTimer mFadeTimer;

    QElapsedTimer mFadeClock;

    qint64 mFadeLength = 0;

    std::optional<qint64> mSavedPosition;

    qint64 mUndoSavedPosition = 0.0;

    QMediaPlayer::PlaybackState mCurrentPlaybackState = QMediaPlayer::StoppedState;

    QMediaPlayer::MediaStatus mCurrentMediaStatus = QMediaPlayer::NoMedia;

    bool mQueuedStatusUpdate = false;

    // seek workaround: the song is loaded again (see AudioWrapper::seekNeedsReload)
    bool mReloading = false;

    qint64 mReloadPosition = 0;

    DragonPlayer *otherPlayer()
    {
        return mPlayer == &mPlayerA ? &mPlayerB : &mPlayerA;
    }
};

static constexpr QMediaPlayer::PlaybackState mapPlaybackState(DragonPlayer::PlaybackState state)
{
    switch (state) {
    case DragonPlayer::PlaybackState::StoppedState:
        return QMediaPlayer::StoppedState;
    case DragonPlayer::PlaybackState::PlayingState:
        return QMediaPlayer::PlayingState;
    case DragonPlayer::PlaybackState::PausedState:
        return QMediaPlayer::PausedState;
    }
    return QMediaPlayer::StoppedState;
}

static constexpr QMediaPlayer::MediaStatus mapMediaStatus(DragonPlayer::MediaStatus status)
{
    switch (status) {
    case DragonPlayer::MediaStatus::NoMedia:
        return QMediaPlayer::NoMedia;
    case DragonPlayer::MediaStatus::LoadingMedia:
        return QMediaPlayer::LoadingMedia;
    case DragonPlayer::MediaStatus::LoadedMedia:
        return QMediaPlayer::LoadedMedia;
    case DragonPlayer::MediaStatus::BufferingMedia:
        return QMediaPlayer::BufferingMedia;
    case DragonPlayer::MediaStatus::StalledMedia:
        return QMediaPlayer::StalledMedia;
    case DragonPlayer::MediaStatus::BufferedMedia:
        return QMediaPlayer::BufferedMedia;
    case DragonPlayer::MediaStatus::EndOfMedia:
        return QMediaPlayer::EndOfMedia;
    case DragonPlayer::MediaStatus::InvalidMedia:
        return QMediaPlayer::InvalidMedia;
    }
    return QMediaPlayer::NoMedia;
}

static constexpr QMediaPlayer::Error mapError(DragonPlayer::Error error)
{
    switch (error) {
    case DragonPlayer::Error::NoError:
        return QMediaPlayer::NoError;
    case DragonPlayer::Error::ResourceError:
        return QMediaPlayer::ResourceError;
    case DragonPlayer::Error::FormatError:
        return QMediaPlayer::FormatError;
    case DragonPlayer::Error::NetworkError:
        return QMediaPlayer::NetworkError;
    case DragonPlayer::Error::AccessDenied:
        return QMediaPlayer::AccessDeniedError;
    }
    return QMediaPlayer::NoError;
}

static constexpr auto gaplessPrefinishMark = 2000ms;

static qint64 crossfadeLengthMs()
{
    return std::max(0, Elisa::ElisaConfiguration::self()->crossfadeSeconds()) * 1000;
}

// the next song must be armed before the fade starts
static std::chrono::milliseconds prefinishMarkFor(qint64 fadeLength)
{
    return std::max<std::chrono::milliseconds>(gaplessPrefinishMark, std::chrono::milliseconds{fadeLength} + gaplessPrefinishMark);
}

AudioWrapper::AudioWrapper(QObject *parent)
    : QObject(parent)
    , d(std::make_unique<AudioWrapperPrivate>())
{
    d->mUserVolume = d->mPlayerA.audioOutput()->volume();
    d->mMuted = d->mPlayerA.audioOutput()->isMuted();

    for (DragonPlayer *player : {&d->mPlayerA, &d->mPlayerB}) {
        // only the active player is reported; the one fading out is not
        connect(player, &DragonPlayer::playbackStateChanged, this, [this, player](DragonPlayer::PlaybackState, DragonPlayer::PlaybackState) {
            if (player == d->mPlayer) {
                queueStatusChanged();
            }
        });
        connect(player, &DragonPlayer::statusChanged, this, [this, player](DragonPlayer::MediaStatus status) {
            if (player == d->mPlayer && d->mReloading) {
                if (status == DragonPlayer::MediaStatus::LoadedMedia || status == DragonPlayer::MediaStatus::BufferedMedia
                    || status == DragonPlayer::MediaStatus::InvalidMedia) {
                    finishReload();
                }
            } else if (player == d->mPlayer) {
                queueStatusChanged();
            } else if (player == d->mFadingPlayer && status == DragonPlayer::MediaStatus::EndOfMedia) {
                // the previous song has ended before the fade did
                QTimer::singleShot(0, this, &AudioWrapper::finishCrossfade);
            }
        });
        connect(player, &DragonPlayer::errorChanged, this, [this, player](DragonPlayer::Error error) {
            if (player == d->mPlayer) {
                Q_EMIT errorChanged(mapError(error));
            }
        });
        connect(player, &DragonPlayer::durationChanged, this, [this, player](std::optional<std::chrono::milliseconds> duration) {
            if (player == d->mPlayer) {
                Q_EMIT durationChanged(duration ? duration->count() : 0);
            }
        });
        connect(player, &DragonPlayer::positionChanged, this, [this, player](std::chrono::milliseconds position) {
            if (player == d->mPlayer) {
                Q_EMIT positionChanged(position.count());
                checkCrossfade(position.count());
            }
        });
        connect(player, &DragonPlayer::seekableChanged, this, [this, player](bool seekable) {
            if (player == d->mPlayer) {
                Q_EMIT seekableChanged(seekable);
            }
        });
        connect(player, &DragonPlayer::sourceChanged, this, [this, player]() {
            if (player == d->mPlayer) {
                Q_EMIT sourceChanged();
            }
        });
        connect(player, &DragonPlayer::nextSourceChanged, this, [this, player]() {
            if (player == d->mPlayer) {
                Q_EMIT nextSourceChanged();
            }
        });
        connect(player, &DragonPlayer::aboutToFinish, this, [this, player]() {
            if (player == d->mPlayer) {
                Q_EMIT aboutToFinish();
            }
        });
        connect(player, &DragonPlayer::trackChanged, this, [this, player]() {
            if (player == d->mPlayer) {
                d->mNextSource.clear();
                Q_EMIT trackChanged(player->source());
            }
        });
        connect(player->audioOutput(), &DragonAudioOutput::volumeChanged, this, [this, player]() {
            // a change from outside (for example the system mixer) of the active player
            if (player == d->mPlayer && !d->mApplyingVolume && !d->mFadingPlayer) {
                d->mUserVolume = player->audioOutput()->volume();
                playerVolumeChanged();
            }
        });
        connect(player->audioOutput(), &DragonAudioOutput::mutedChanged, this, [this, player]() {
            if (player == d->mPlayer && !d->mApplyingVolume) {
                d->mMuted = player->audioOutput()->isMuted();
                playerMutedChanged();
            }
        });
        connect(player, &DragonPlayer::currentPlayingForRadiosChanged, this, [this, player](const DragonIcyMetadata &metadata) {
            if (player == d->mPlayer) {
                Q_EMIT currentPlayingForRadiosChanged(metadata.streamTitle(), QString{});
            }
        });
        player->setPrefinishMark(gaplessPrefinishMark);
    }

    d->mFadeTimer.setInterval(40);
    connect(&d->mFadeTimer, &QTimer::timeout, this, &AudioWrapper::crossfadeTick);
}

AudioWrapper::~AudioWrapper()
{
    d->mPowerInterface.setPreventSleep(false);
}

bool AudioWrapper::muted() const
{
    return d->mMuted;
}

qreal AudioWrapper::volume() const
{
    // DragonMediaBackend returns 0.0-1.0 slider position, convert to Elisa's 0-100 range
    return d->mUserVolume * 100.0;
}

QUrl AudioWrapper::source() const
{
    return d->mPlayer->source();
}

QUrl AudioWrapper::nextSource() const
{
    return d->mPlayer->nextSource();
}

QMediaPlayer::MediaStatus AudioWrapper::status() const
{
    return d->mCurrentMediaStatus;
}

QMediaPlayer::PlaybackState AudioWrapper::playbackState() const
{
    return d->mCurrentPlaybackState;
}

QMediaPlayer::Error AudioWrapper::error() const
{
    if (d->mPlayer->error() != DragonPlayer::Error::NoError) {
        qCWarning(orgKdeElisaPlayerDragon) << "AudioWrapper::error" << static_cast<int>(d->mPlayer->error()) << d->mPlayer->errorString();
    }

    return mapError(d->mPlayer->error());
}

qint64 AudioWrapper::duration() const
{
    return d->mPlayer->duration().value_or(std::chrono::milliseconds{0}).count();
}

qint64 AudioWrapper::position() const
{
    return static_cast<qint64>(d->mPlayer->position().count());
}

bool AudioWrapper::seekable() const
{
    return d->mPlayer->isSeekable();
}

void AudioWrapper::setMuted(bool muted)
{
    if (d->mMuted == muted) {
        return;
    }

    d->mMuted = muted;
    d->mApplyingVolume = true;
    d->mPlayerA.audioOutput()->setMuted(muted);
    d->mPlayerB.audioOutput()->setMuted(muted);
    d->mApplyingVolume = false;
    playerMutedChanged();
}

void AudioWrapper::setVolume(qreal volume)
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::setVolume" << volume;

    // DragonMediaBackend expects 0.0-1.0 slider position and handles dB conversion internally
    const qreal newVolume = std::clamp(volume / 100.0, 0.0, 1.0);
    if (qFuzzyCompare(1.0 + newVolume, 1.0 + d->mUserVolume)) {
        return;
    }

    d->mUserVolume = newVolume;
    if (d->mFadingPlayer) {
        crossfadeTick();
    } else {
        d->mApplyingVolume = true;
        d->mPlayer->audioOutput()->setVolume(d->mUserVolume);
        d->mApplyingVolume = false;
    }
    playerVolumeChanged();
}

void AudioWrapper::setSource(const QUrl &source)
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::setSource" << source;

    // a crossfade already started this song: nothing to load
    if (d->mFadingPlayer && source == d->mPlayer->source()) {
        return;
    }

    finishCrossfade();

    d->mNextSource.clear();
    d->mPlayer->setPrefinishMark(prefinishMarkFor(crossfadeLengthMs()));
    d->mPlayer->setSource(source);
    d->mSavedPosition.reset();
}

void AudioWrapper::setNextSource(const QUrl &source)
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::setNextSource" << source;

    d->mNextSource = source;
    // gapless transition by the active player, unless a crossfade takes over
    d->mPlayer->setNextSource(source);
}

void AudioWrapper::setPosition(qint64 position)
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::setPosition" << position;

    if (d->mPlayer->duration().value_or(std::chrono::milliseconds{0}) <= 0ms) {
        savePosition(position);
        return;
    }

    finishCrossfade();
    if (seekNeedsReload(position)) {
        reloadAt(position);
        return;
    }
    d->mPlayer->setPosition(std::chrono::milliseconds{position});
}

/*
 * Dragon Media Backend 0.90.1 workaround: once a song has been read to its end
 * (the last seconds are already decoded and only waiting in the output), a seek
 * back leaves the player "playing" with a position stuck near the target and no
 * sound (seen with seek near the end, then Previous). Loading the song again and
 * seeking once it is loaded avoids it. Only backward seeks in the last seconds
 * (or after the end) take this path, so normal seeking is unchanged.
 */
bool AudioWrapper::seekNeedsReload(qint64 position) const
{
    if (d->mReloading || !d->mPlayer->source().isValid()) {
        return false;
    }

    if (d->mPlayer->status() == DragonPlayer::MediaStatus::EndOfMedia) {
        return true;
    }

    const qint64 duration = d->mPlayer->duration().value_or(0ms).count();
    const qint64 current = d->mPlayer->position().count();
    return duration > 0 && position < current && duration - current < 3000;
}

void AudioWrapper::reloadAt(qint64 position)
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::reloadAt" << position;

    const QUrl source = d->mPlayer->source();
    const bool wasPaused = d->mPlayer->playbackState() == DragonPlayer::PlaybackState::PausedState;

    d->mReloading = true;
    d->mReloadPosition = position;
    d->mPlayer->setSource(source);
    if (d->mNextSource.isValid()) {
        d->mPlayer->setNextSource(d->mNextSource);
    }
    if (wasPaused) {
        d->mPlayer->pause();
    } else {
        d->mPlayer->play();
    }

    // never wait forever for the reload
    QTimer::singleShot(3000, this, [this]() {
        if (d->mReloading) {
            finishReload();
        }
    });
}

void AudioWrapper::finishReload()
{
    d->mReloading = false;
    if (d->mReloadPosition > 0) {
        d->mPlayer->setPosition(std::chrono::milliseconds{d->mReloadPosition});
    }
    d->mReloadPosition = 0;
    queueStatusChanged();
}

void AudioWrapper::play()
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::play";

    d->mPlayer->play();

    if (d->mSavedPosition) {
        qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::play" << "restore old position" << *d->mSavedPosition;

        setPosition(*d->mSavedPosition);
        d->mSavedPosition.reset();
    }
}

void AudioWrapper::pause()
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::pause";

    finishCrossfade();
    d->mPlayer->pause();
}

void AudioWrapper::stop()
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::stop";

    finishCrossfade();

    if (d->mPlayer->playbackState() == DragonPlayer::PlaybackState::StoppedState && d->mPlayer->status() != DragonPlayer::MediaStatus::LoadingMedia) {
        return;
    }

    d->mPlayer->stop();
}

void AudioWrapper::seek(qint64 position)
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::seek" << position;

    finishCrossfade();
    if (seekNeedsReload(position)) {
        reloadAt(position);
        return;
    }
    d->mPlayer->setPosition(std::chrono::milliseconds{position});
}

void AudioWrapper::checkCrossfade(qint64 position)
{
    if (d->mFadingPlayer) {
        return;
    }

    const qint64 fadeLength = crossfadeLengthMs();
    if (fadeLength <= 0) {
        return;
    }

    // only between two local songs (not radios), while playing
    if (!d->mNextSource.isValid() || !d->mNextSource.isLocalFile() || !d->mPlayer->source().isLocalFile()) {
        return;
    }
    if (d->mPlayer->playbackState() != DragonPlayer::PlaybackState::PlayingState) {
        return;
    }

    const qint64 duration = d->mPlayer->duration().value_or(0ms).count();
    // very short songs are not crossfaded (the gapless path takes them)
    if (duration < fadeLength * 3) {
        return;
    }
    if (position < duration - fadeLength) {
        return;
    }

    startCrossfade(std::max<qint64>(duration - position, 500));
}

void AudioWrapper::startCrossfade(qint64 fadeLength)
{
    const QUrl nextSource = d->mNextSource;

    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::startCrossfade" << nextSource << fadeLength;

    DragonPlayer *previousPlayer = d->mPlayer;
    DragonPlayer *nextPlayer = d->otherPlayer();

    // the previous song plays to its end and stops; it must not switch on its own
    previousPlayer->setNextSource(QUrl{});

    d->mApplyingVolume = true;
    nextPlayer->audioOutput()->setMuted(d->mMuted);
    nextPlayer->audioOutput()->setVolume(0);
    d->mApplyingVolume = false;
    nextPlayer->setPrefinishMark(prefinishMarkFor(crossfadeLengthMs()));
    nextPlayer->setSource(nextSource);
    nextPlayer->play();

    d->mFadingPlayer = previousPlayer;
    d->mPlayer = nextPlayer;
    d->mNextSource.clear();

    d->mFadeLength = fadeLength;
    d->mFadeClock.start();
    d->mFadeTimer.start();

    // the same notice as a gapless switch: the playlist moves on to the song
    // that is already starting, without loading it again
    Q_EMIT sourceChanged();
    Q_EMIT trackChanged(nextSource);
    Q_EMIT durationChanged(duration());
    Q_EMIT positionChanged(position());
    queueStatusChanged();
}

void AudioWrapper::crossfadeTick()
{
    if (!d->mFadingPlayer) {
        d->mFadeTimer.stop();
        return;
    }

    const qreal progress = d->mFadeLength > 0 ? std::clamp(static_cast<qreal>(d->mFadeClock.elapsed()) / d->mFadeLength, 0.0, 1.0) : 1.0;

    // equal-power curves: the overall loudness stays even during the fade
    d->mApplyingVolume = true;
    d->mPlayer->audioOutput()->setVolume(d->mUserVolume * std::sin(progress * M_PI_2));
    d->mFadingPlayer->audioOutput()->setVolume(d->mUserVolume * std::cos(progress * M_PI_2));
    d->mApplyingVolume = false;

    if (progress >= 1.0) {
        finishCrossfade();
    }
}

void AudioWrapper::finishCrossfade()
{
    d->mFadeTimer.stop();

    if (d->mFadingPlayer) {
        qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::finishCrossfade";

        DragonPlayer *fadingPlayer = d->mFadingPlayer;
        d->mFadingPlayer = nullptr;
        fadingPlayer->stop();
        fadingPlayer->setSource(QUrl{});
    }

    d->mApplyingVolume = true;
    d->mPlayer->audioOutput()->setVolume(d->mUserVolume);
    d->mApplyingVolume = false;
}

void AudioWrapper::mediaStatusChanged()
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::mediaStatusChanged" << static_cast<int>(d->mPlayer->status());
}

void AudioWrapper::notifyStatusChanges()
{
    d->mQueuedStatusUpdate = false;

    // the song is being loaded again for a seek: the rest of Elisa keeps its state
    if (d->mReloading) {
        return;
    }

    auto currentState = mapPlaybackState(d->mPlayer->playbackState());
    const auto currentStatus = mapMediaStatus(d->mPlayer->status());

    // while a crossfade starts the next song it is still loading: the music
    // never stopped, so do not report a stop in between
    if (d->mFadingPlayer && currentState == QMediaPlayer::StoppedState
        && (currentStatus == QMediaPlayer::LoadingMedia || currentStatus == QMediaPlayer::LoadedMedia || currentStatus == QMediaPlayer::NoMedia)) {
        currentState = QMediaPlayer::PlayingState;
    }

    if (currentStatus != d->mCurrentMediaStatus) {
        d->mCurrentMediaStatus = currentStatus;
        Q_EMIT statusChanged(currentStatus);
        mediaStatusChanged();
    }
    if (currentState != d->mCurrentPlaybackState) {
        d->mCurrentPlaybackState = currentState;
        Q_EMIT playbackStateChanged(currentState);
        playerStateChanged();
    }
}

void AudioWrapper::queueStatusChanged()
{
    if (!d->mQueuedStatusUpdate) {
        QTimer::singleShot(0, this, &AudioWrapper::notifyStatusChanges);
        d->mQueuedStatusUpdate = true;
    }
}

void AudioWrapper::playerStateSignalChanges(QMediaPlayer::PlaybackState currentState)
{
    if (currentState != d->mCurrentPlaybackState) {
        d->mCurrentPlaybackState = currentState;
        Q_EMIT playbackStateChanged(currentState);
        playerStateChanged();
    }
}

void AudioWrapper::mediaStatusSignalChanges(QMediaPlayer::MediaStatus currentStatus)
{
    if (currentStatus != d->mCurrentMediaStatus) {
        d->mCurrentMediaStatus = currentStatus;
        Q_EMIT statusChanged(currentStatus);
        mediaStatusChanged();
    }
}

void AudioWrapper::playerStateChanged()
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::playerStateChanged" << static_cast<int>(d->mCurrentPlaybackState);

    switch (d->mCurrentPlaybackState) {
    case QMediaPlayer::StoppedState:
        Q_EMIT stopped();
        d->mPowerInterface.setPreventSleep(false);
        break;
    case QMediaPlayer::PlayingState:
        Q_EMIT playing();
        d->mPowerInterface.setPreventSleep(true);
        break;
    case QMediaPlayer::PausedState:
        Q_EMIT paused();
        d->mPowerInterface.setPreventSleep(false);
        break;
    }
}

void AudioWrapper::saveUndoPosition(qint64 position)
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::saveUndoPosition" << position;

    d->mUndoSavedPosition = position;
}

void AudioWrapper::restoreUndoPosition()
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::restoreUndoPosition";

    d->mSavedPosition = d->mUndoSavedPosition;
}

void AudioWrapper::savePosition(qint64 position)
{
    qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::savePosition" << position;

    if (!d->mSavedPosition) {
        d->mSavedPosition = position;
        qCDebug(orgKdeElisaPlayerDragon) << "AudioWrapper::savePosition" << "restore old position" << *d->mSavedPosition;
    }
}

void AudioWrapper::playerVolumeChanged()
{
    Q_EMIT volumeChanged();
}

void AudioWrapper::playerMutedChanged()
{
    Q_EMIT mutedChanged(muted());
}

#include "moc_audiowrapper.cpp"
