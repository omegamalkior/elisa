/*
   SPDX-FileCopyrightText: 2016 (c) Matthieu Gallien <matthieu_gallien@yahoo.fr>
   SPDX-FileCopyrightText: 2017 (c) Alexander Stippich <a.stippich@gmx.net>

   SPDX-License-Identifier: LGPL-3.0-or-later
 */

#include "gridviewproxymodel.h"

#include "datatypes.h"
#include "elisautils.h"

#include <utility>


GridViewProxyModel::GridViewProxyModel(QObject *parent) : AbstractMediaProxyModel(parent)
{
    setSortRole(Qt::DisplayRole);
    setSortCaseSensitivity(Qt::CaseInsensitive);

    // The "All tracks" link opens the entire artist, including albums
    // hidden by a search. Observe the source rather than the filtered rows.
    connect(this, &QAbstractProxyModel::sourceModelChanged, this, [this, links = QList<QMetaObject::Connection>{}]() mutable {
        for (const auto &link : std::as_const(links)) {
            disconnect(link);
        }
        links.clear();
        if (auto *model = sourceModel()) {
            links << connect(model, &QAbstractItemModel::rowsInserted, this, &GridViewProxyModel::tracksCountChanged)
                  << connect(model, &QAbstractItemModel::rowsRemoved, this, &GridViewProxyModel::tracksCountChanged)
                  << connect(model, &QAbstractItemModel::modelReset, this, &GridViewProxyModel::tracksCountChanged)
                  << connect(model, &QAbstractItemModel::dataChanged, this,
                             [this](const QModelIndex &, const QModelIndex &, const QList<int> &roles) {
                if (roles.isEmpty() || roles.contains(DataTypes::TracksCountRole)) {
                    Q_EMIT tracksCountChanged();
                }
            });
        }
        Q_EMIT tracksCountChanged();
    });
}

GridViewProxyModel::~GridViewProxyModel() = default;

bool GridViewProxyModel::filterAcceptsRow(int source_row, const QModelIndex &source_parent) const
{
    bool result = false;

    auto currentIndex = sourceModel()->index(source_row, 0, source_parent);

    const auto &mainValue = sourceModel()->data(currentIndex, Qt::DisplayRole).toString();
    const auto &artistValue = sourceModel()->data(currentIndex, DataTypes::ArtistRole).toString();
    const auto &albumValue = sourceModel()->data(currentIndex, DataTypes::AlbumRole).toString();
    const auto &allArtistsValue = sourceModel()->data(currentIndex, DataTypes::AllArtistsRole).toStringList();
    bool collectionMaximumRatingValueIsValid = false;
    const auto collectionMaximumRatingValue = sourceModel()->data(currentIndex, DataTypes::HighestTrackRating).toInt(&collectionMaximumRatingValueIsValid);
    bool maximumRatingValueIsValid = false;
    const auto maximumRatingValue = sourceModel()->data(currentIndex, DataTypes::RatingRole).toInt(&maximumRatingValueIsValid);

    if ((collectionMaximumRatingValueIsValid && maximumRatingValueIsValid &&
            collectionMaximumRatingValue < mFilterRating && maximumRatingValue < mFilterRating) ||
        (collectionMaximumRatingValueIsValid && !maximumRatingValueIsValid && collectionMaximumRatingValue < mFilterRating) ||
        (!collectionMaximumRatingValueIsValid && maximumRatingValueIsValid && maximumRatingValue < mFilterRating) ||
        (!collectionMaximumRatingValueIsValid && !maximumRatingValueIsValid && mFilterRating)) {
        result = false;
        return result;
    }

    if (mDataType == ElisaUtils::Radio) {
        if (mFilterExpression.match(mainValue.normalized(QString::NormalizationForm_KC)).hasMatch()) {
            result = true;
        }
        return result;
    }

    if (mFilterExpression.match(mainValue.normalized(QString::NormalizationForm_KC)).hasMatch()) {
        result = true;
        return result;
    }

    if (mFilterExpression.match(artistValue.normalized(QString::NormalizationForm_KC)).hasMatch()) {
        result = true;
        return result;
    }

    if (mFilterExpression.match(albumValue.normalized(QString::NormalizationForm_KC)).hasMatch()) {
        result = true;
        return result;
    }

    for (const auto &oneArtist : allArtistsValue) {
        if (mFilterExpression.match(oneArtist.normalized(QString::NormalizationForm_KC)).hasMatch()) {
            result = true;
            return result;
        }
    }

    return result;
}

bool GridViewProxyModel::lessThan(const QModelIndex &source_left, const QModelIndex &source_right) const
{
    const auto *model = sourceModel();
    const auto role = sortRole();
    const auto left = model->data(source_left, role);
    const auto right = model->data(source_right, role);

    if (left.typeId() != right.typeId() || left != right) {
        return QSortFilterProxyModel::lessThan(source_left, source_right);
    }

    // Qt swaps the arguments for descending order. Keep secondary order
    // ascending in either direction and leave equal editions in source order.
    const auto leftAlbum = model->data(source_left, DataTypes::AlbumIdRole).toULongLong();
    const auto rightAlbum = model->data(source_right, DataTypes::AlbumIdRole).toULongLong();
    if (leftAlbum != rightAlbum) {
        return sortOrder() == Qt::AscendingOrder ? leftAlbum < rightAlbum : leftAlbum > rightAlbum;
    }

    const auto leftTrack = model->data(source_left, DataTypes::TrackNumberRole).toInt();
    const auto rightTrack = model->data(source_right, DataTypes::TrackNumberRole).toInt();
    return sortOrder() == Qt::AscendingOrder ? leftTrack < rightTrack : leftTrack > rightTrack;
}

int GridViewProxyModel::tracksCount() const
{
    if (!sourceModel()) {
        return 0;
    }
    int count = 0;

    for (int rowIndex = 0, maxRowCount = sourceModel()->rowCount(); rowIndex < maxRowCount; ++rowIndex) {
        auto currentIndex = sourceModel()->index(rowIndex, 0);
        count += sourceModel()->data(currentIndex, DataTypes::TracksCountRole).toInt();
    }

    return count;
}

#include "moc_gridviewproxymodel.cpp"
