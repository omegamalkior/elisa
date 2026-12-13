/*
   SPDX-FileCopyrightText: 2017 (c) Matthieu Gallien <matthieu_gallien@yahoo.fr>
   SPDX-FileCopyrightText: 2020 (c) Nate Graham <nate@kde.org>
   SPDX-FileCopyrightText: 2020 (c) Devin Lin <espidev@gmail.com>

   SPDX-License-Identifier: LGPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Controls as QQC2
import QtQuick.Dialogs as Dialogs

import org.kde.ki18n
import org.kde.kirigami as Kirigami

import org.kde.elisa

ColumnLayout {
    id: settingsForm

    readonly property alias dirtyClosingDialog: dirtyClosingDialog

    signal closeForm()

    function saveAndCloseForm() {
        ElisaConfigurationDialog.save()
        closeForm()
    }

    function discardAndCloseForm() {
        ElisaConfigurationDialog.cancel()
        closeForm()
    }

    function applyChanges() {
        ElisaConfigurationDialog.save()
    }

    Dialogs.MessageDialog {
        id: dirtyClosingDialog

        title: KI18n.i18nc("@title:window", "Warning")
        text: KI18n.i18nc("@info", 'You have unsaved changes. Do you want to apply the changes or discard them?')
        buttons: Dialogs.MessageDialog.Save | Dialogs.MessageDialog.Discard | Dialogs.MessageDialog.Cancel

        onButtonClicked: (button, role) => {
            switch(button) {
                case Dialogs.MessageDialog.Save: {
                    settingsForm.saveAndCloseForm()
                }
                case Dialogs.MessageDialog.Discard: {
                    settingsForm.discardAndCloseForm()
                }
            }
            close()
        }
    }

    // General settings
    // ================
    Kirigami.FormLayout {
        Layout.fillWidth: true

        QQC2.CheckBox {
            Kirigami.FormData.label: KI18n.i18nc("@title:group", "General:")

            Layout.fillWidth: true

            text: KI18n.i18nc("@option:check", "Show background on Now Playing page")

            checked: ElisaConfigurationDialog.showNowPlayingBackground
            onToggled: ElisaConfigurationDialog.showNowPlayingBackground = checked
            Accessible.onToggleAction: onToggled
            Accessible.onPressAction: onToggled
        }

        QQC2.CheckBox {
            id: progressCheckBox

            Layout.fillWidth: true

            text: KI18n.i18nc("@option:check", "Show progress on task manager entries")

            checked: ElisaConfigurationDialog.showProgressInTaskBar
            onToggled: ElisaConfigurationDialog.showProgressInTaskBar = checked
            Accessible.onToggleAction: onToggled
            Accessible.onPressAction: onToggled
        }

        QQC2.CheckBox {
            Layout.fillWidth: true

            text: KI18n.i18nc("@option:check", "Keep running in system tray when main window is closed")

            checked: ElisaConfigurationDialog.showSystemTrayIcon
            onToggled: ElisaConfigurationDialog.showSystemTrayIcon = checked
            Accessible.onToggleAction: onToggled
            Accessible.onPressAction: onToggled
        }

        QQC2.CheckBox {
            Layout.fillWidth: true

            text: KI18n.i18nc("@option:check", "Start playing on startup")

            checked: ElisaConfigurationDialog.playAtStartup
            onToggled: ElisaConfigurationDialog.playAtStartup = checked
            Accessible.onToggleAction: onToggled
            Accessible.onPressAction: onToggled
        }

        QQC2.CheckBox {
            Layout.fillWidth: true

            text: KI18n.i18nc("@option:check", "Check for updates on startup")

            checked: ElisaConfigurationDialog.checkForUpdatesAtStartup
            onToggled: ElisaConfigurationDialog.checkForUpdatesAtStartup = checked
            Accessible.onToggleAction: onToggled
            Accessible.onPressAction: onToggled
        }

        QQC2.CheckBox {
            Layout.fillWidth: true

            // applies right away: it adds or removes the action of the file manager
            text: KI18n.i18nc("@option:check", "Add “Elisa: Import to Music” to the file manager's right-click menu")

            checked: ElisaApplication.importMenuEnabled
            onToggled: ElisaApplication.importMenuEnabled = checked
        }

        QQC2.CheckBox {
            Layout.fillWidth: true

            text: KI18n.i18nc("@option:check", "Sort music dropped on Elisa into Artist/Album folders")

            checked: ElisaApplication.sortImportedMusic
            onToggled: ElisaApplication.sortImportedMusic = checked
        }

        QQC2.CheckBox {
            Layout.fillWidth: true

            text: KI18n.i18nc("@option:check", "Scan for new music on startup")

            checked: ElisaConfigurationDialog.scanAtStartup
            onToggled: {
                startupScanWarningMessage.visible = !checked
                ElisaConfigurationDialog.scanAtStartup = checked
            }
            Accessible.onToggleAction: onToggled
            Accessible.onPressAction: onToggled
        }

        Kirigami.InlineMessage {
            id: startupScanWarningMessage
            Layout.fillWidth: true

            // Not visible by default, the message only becomes visible when "Scan for New Music on startup" checkbox is unchecked. See onToggled implementation of the checkbox.
            visible: false

            type: Kirigami.MessageType.Warning
            text: KI18n.xi18nc("@info", "When using this setting, you will need to manually refresh the music collection whenever new files are added to configured music folders. You can do this with the <interface>Scan for new music</interface> item in Elisa's hamburger menu.")
        }


        Item {
            Kirigami.FormData.isSection: true
        }

        QQC2.ButtonGroup { id: ratingStyleGroup }

        QQC2.RadioButton {
            Kirigami.FormData.label: KI18n.i18nc("@title:group", "Song rating style:")

            Layout.fillWidth: true

            text: KI18n.i18nc("@option:radio", "0-5 stars")

            QQC2.ButtonGroup.group: ratingStyleGroup

            checked: !ElisaConfigurationDialog.useFavoriteStyleRatings
            onToggled: ElisaConfigurationDialog.useFavoriteStyleRatings = !checked
            Accessible.onToggleAction: onToggled
            Accessible.onPressAction: onToggled
        }
        QQC2.RadioButton {
            Layout.fillWidth: true

            text: KI18n.i18nc("@option:radio", "Favorite/not favorite")

            QQC2.ButtonGroup.group: ratingStyleGroup

            checked: ElisaConfigurationDialog.useFavoriteStyleRatings
            onToggled: ElisaConfigurationDialog.useFavoriteStyleRatings = checked

            Accessible.onToggleAction: onToggled
            Accessible.onPressAction: onToggled
        }

        Item {
            Kirigami.FormData.isSection: true
        }

        QQC2.CheckBox {
            id: albumArtistCheckBox

            Kirigami.FormData.label: KI18n.i18nc("@title:group", "Artists view:")

            Layout.fillWidth: true

            text: KI18n.i18nc("@option:check", "Only show album artists")

            checked: ElisaConfigurationDialog.useAlbumArtistInArtistsView
            onToggled: ElisaConfigurationDialog.useAlbumArtistInArtistsView = checked
            Accessible.onToggleAction: onToggled
            Accessible.onPressAction: onToggled
        }

        QQC2.Label {
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 20

            text: KI18n.i18nc("@info:usagetip", "Group songs under their Album Artist tag (TPE2 in MP3 files), so guest and featured artists no longer clutter the list. Songs without an Album Artist tag still use their regular artist.")
            wrapMode: Text.WordWrap
            font: Kirigami.Theme.smallFont
            opacity: 0.7
        }

        Item {
            Kirigami.FormData.isSection: true
        }

        QQC2.CheckBox {
            visible: ElisaConfigurationDialog.artistMatchingAvailable
            Kirigami.FormData.label: KI18n.i18nc("@title:group", "Artist Play All")
            text: KI18n.i18nc("@option:check", "Keep the first identical recording")
            checked: ElisaConfigurationDialog.matchArtistRecordings
            onToggled: ElisaConfigurationDialog.matchArtistRecordings = checked
        }
        QQC2.Label {
            visible: ElisaConfigurationDialog.artistMatchingAvailable
            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 20
            text: KI18n.i18nc("@info:usagetip", "Compare matching local WAV and FLAC tracks. Different versions and uncertain matches stay in the queue. Playing an album still includes every track.")
            wrapMode: Text.WordWrap
            font: Kirigami.Theme.smallFont
        }

        // the blacklist: albums and songs hidden with the right-click menu
        ColumnLayout {
            id: hiddenMusicList

            Kirigami.FormData.label: KI18n.i18nc("@title:group", "Hidden music:")
            Kirigami.FormData.labelAlignment: Qt.AlignTop

            Layout.fillWidth: true
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            spacing: Kirigami.Units.smallSpacing

            QQC2.Label {
                Layout.fillWidth: true
                visible: ElisaApplication.blacklist.count === 0
                text: KI18n.i18nc("@info", "Nothing is hidden. Right-click an album or a song and choose “Hide from Elisa”.")
                wrapMode: Text.WordWrap
                opacity: 0.7
            }

            Repeater {
                model: ElisaApplication.blacklist

                delegate: RowLayout {
                    id: hiddenEntry

                    required property int index
                    required property string title
                    required property string subtitle
                    required property bool hidden

                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    QQC2.Switch {
                        checked: hiddenEntry.hidden
                        onToggled: ElisaApplication.blacklist.setHidden(hiddenEntry.index, checked)

                        Accessible.name: KI18n.i18nc("@option:check", "Hide %1", hiddenEntry.title)
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        QQC2.ToolTip.text: hiddenEntry.hidden
                                           ? KI18n.i18nc("@info:tooltip", "Hidden. Switch off to show it in Elisa again.")
                                           : KI18n.i18nc("@info:tooltip", "Shown. Switch on to hide it again.")
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        QQC2.Label {
                            Layout.fillWidth: true
                            text: hiddenEntry.title
                            elide: Text.ElideRight
                        }

                        QQC2.Label {
                            Layout.fillWidth: true
                            text: hiddenEntry.hidden
                                  ? hiddenEntry.subtitle
                                  : KI18n.i18nc("@info kind of music, then its state", "%1 · shown", hiddenEntry.subtitle)
                            elide: Text.ElideRight
                            font: Kirigami.Theme.smallFont
                            opacity: 0.7
                        }
                    }

                    QQC2.ToolButton {
                        icon.name: "list-remove"
                        text: KI18n.i18nc("@action:button", "Remove from the hidden list")
                        display: QQC2.AbstractButton.IconOnly
                        onClicked: ElisaApplication.blacklist.remove(hiddenEntry.index)

                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        QQC2.ToolTip.text: KI18n.i18nc("@info:tooltip", "Remove from this list and show it in Elisa again")
                    }
                }
            }
        }

        // placed after the options above so they keep their place on the page
        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            QQC2.CheckBox {
                id: crossfadeCheckBox

                text: KI18n.i18nc("@option:check", "Crossfade between songs:")

                checked: ElisaConfigurationDialog.crossfadeSeconds > 0
                onToggled: ElisaConfigurationDialog.crossfadeSeconds = checked ? Math.max(crossfadeSpinBox.value, 1) : 0
                Accessible.onToggleAction: onToggled
                Accessible.onPressAction: onToggled
            }

            QQC2.SpinBox {
                id: crossfadeSpinBox

                enabled: crossfadeCheckBox.checked
                from: 1
                to: 12
                value: ElisaConfigurationDialog.crossfadeSeconds > 0 ? ElisaConfigurationDialog.crossfadeSeconds : 5
                onValueModified: ElisaConfigurationDialog.crossfadeSeconds = value
                textFromValue: (value, locale) => KI18n.i18ncp("@item:valuesuffix crossfade length", "%1 second", "%1 seconds", value)
                valueFromText: (text, locale) => parseInt(text)
            }
        }

        Item {
            Kirigami.FormData.isSection: true
            visible: Kirigami.Settings.isMobile
        }

        // select colour scheme (mobile only, since desktop has it in the application menu)
        QQC2.ComboBox {
            Kirigami.FormData.label: KI18n.i18nc("@label:listbox", "Color scheme:")

            visible: Kirigami.Settings.isMobile

            model: ElisaApplication.colorSchemesModel
            textRole: "display"

            delegate: QQC2.ItemDelegate {
                width: parent.width

                required property var model

                icon.source: "image://colorScheme/" + model.display
                icon.color: "transparent"
                text: model.display
                checked: {
                    if (model.index === 0) {
                        return ElisaApplication.activeColorSchemeName === "";
                    }

                    return model.display === ElisaApplication.activeColorSchemeName;
                }
                onClicked: {
                    ElisaApplication.activeColorSchemeName = model.display
                }
            }
        }

        Item {
            Kirigami.FormData.isSection: true
            visible: Kirigami.Settings.isMobile
        }

        // scan for new music (mobile only, since on desktop it is in the application menu)
        QQC2.Button {
            visible: Kirigami.Settings.isMobile
            text: KI18n.i18nc("@action:button", "Scan for New Music")
            icon.name: "view-refresh"
            onClicked: {
                ElisaApplication.musicManager.scanCollection(MusicListenersManager.Soft)
                showPassiveNotification(KI18n.i18nc("@info", "Started scanning for music"))
            }
        }

        QQC2.Button {
            visible: Kirigami.Settings.isMobile
            text: KI18n.i18nc("@action:button", "Reset Database and Re-Scan Everything")
            icon.name: "edit-clear-all"
            onClicked: {
                ElisaApplication.musicManager.scanCollection(MusicListenersManager.Hard)
                showPassiveNotification(KI18n.i18nc("@info", "Database has been reset"))
                showPassiveNotification(KI18n.i18nc("@info", "Started scanning for music"))
            }
        }

        Item {
            Kirigami.FormData.isSection: true
            visible: !Kirigami.Settings.isMobile
        }

        // desktop only, since the mobile sidebar does not support it
        QQC2.ComboBox {
            id: embeddedCategoryCombo
            visible: !Kirigami.Settings.isMobile

            Kirigami.FormData.label: KI18n.i18nc("@label:listbox", "Embed category in sidebar:")

            model: [KI18n.i18nc("@item:inlistbox Configure dialog, embed no category in views navigation list", "Nothing"),
                KI18n.i18nc("@item:inlistbox Configure dialog, embed all albums in views navigation list", "Albums"),
                KI18n.i18nc("@item:inlistbox Configure dialog, embed all artists in views navigation list", "Artists"),
                KI18n.i18nc("@item:inlistbox Configure dialog, embed all genres in views navigation list", "Genres")]

            editable: false
            currentIndex: (ElisaConfigurationDialog.embeddedView === ElisaUtils.Genre ? 3 : (ElisaConfigurationDialog.embeddedView === ElisaUtils.Album ? 1 : (ElisaConfigurationDialog.embeddedView === ElisaUtils.Artist ? 2 : 0)))

            onActivated: {
                ElisaConfigurationDialog.embeddedView = (currentIndex === 0 ? ElisaUtils.Unknown : (currentIndex === 1 ? ElisaUtils.Album : (currentIndex === 2 ? ElisaUtils.Artist : ElisaUtils.Genre)))
            }

            Connections {
                target: ElisaConfigurationDialog

                function onEmbeddedViewChanged() {
                    if (ElisaConfigurationDialog.embeddedView == ElisaUtils.Unknown) {
                        embeddedCategoryCombo.currentIndex = 0
                    } else if (ElisaConfigurationDialog.embeddedView == ElisaUtils.Album) {
                        embeddedCategoryCombo.currentIndex = 1
                    } else if (ElisaConfigurationDialog.embeddedView == ElisaUtils.Artist) {
                        embeddedCategoryCombo.currentIndex = 2
                    } else if (ElisaConfigurationDialog.embeddedView == ElisaUtils.Genre) {
                        embeddedCategoryCombo.currentIndex = 3
                    }
                }
            }
        }

        Item {
            Kirigami.FormData.isSection: true
        }

        QQC2.ComboBox {
            id: initialViewCombo

            Kirigami.FormData.label: KI18n.i18nc("@label:listbox", "Initial view on startup:")

            model: [KI18n.i18nc("@item:inlistbox Title of the view of the playlist", "Now Playing"),
                KI18n.i18nc("@item:inlistbox Title of the view of recently played tracks", "Recently Played"),
                KI18n.i18nc("@item:inlistbox Title of the view of frequently played tracks", "Frequently Played"),
                KI18n.i18nc("@item:inlistbox Title of the view of all artists", "Artists"),
                KI18n.i18nc("@item:inlistbox Title of the view of all albums", "Albums"),
                KI18n.i18nc("@item:inlistbox Title of the view of all tracks", "Tracks"),
                KI18n.i18nc("@item:inlistbox Title of the view of all genres", "Genres"),
                KI18n.i18nc("@item:inlistbox Title of the file browser view", "Files"),
                KI18n.i18nc("@item:inlistbox Title of the file radios browser view", "Radio Stations"),
            ]

            editable: false
            currentIndex: ElisaConfigurationDialog.initialViewIndex

            onActivated: {
                ElisaConfigurationDialog.initialViewIndex = currentIndex
            }

            Connections {
                target: ElisaConfigurationDialog

                function onInitialViewIndexChanged() {
                    initialViewCombo.currentIndex = ElisaConfigurationDialog.initialViewIndex
                }
            }
        }

        RowLayout {
            Kirigami.FormData.label: KI18n.i18nc("@label:textbox", "Initial location for Files view:")
            spacing: Kirigami.Units.smallSpacing

            QQC2.TextField {
                id: initialFilesViewPathTextField

                text: ElisaConfigurationDialog.initialFilesViewPath
                onTextChanged: {
                    ElisaConfigurationDialog.initialFilesViewPath = text
                }
            }

            QQC2.Button {
                icon.name: "document-open-folder"
                text: KI18n.i18nc("@action:button as in, choose a file path on disk", "Choose…")
                onClicked: {
                    filesViewPathChooserDialog.visible = true
                }

                Dialogs.FolderDialog {
                    id: filesViewPathChooserDialog

                    title: KI18n.i18nc("@title:window", "Choose Folder")
                    currentFolder: ElisaConfigurationDialog.initialFilesViewPath

                    onAccepted: {
                        const url = selectedFolder
                        initialFilesViewPathTextField.text = url.toString().replace("file://", "")
                    }
                }
            }
        }

        Item {
            Kirigami.FormData.isSection: true
        }

        Item {
            Kirigami.FormData.isSection: true
        }

        // Playlist save settings
        // ======================

        ColumnLayout {
            Kirigami.FormData.label: KI18n.i18n("When saving playlist files:")
            Kirigami.FormData.buddyFor: playlistFilePathTypeBox

            Layout.fillWidth: true

            spacing: Kirigami.Units.smallSpacing

            QQC2.ComboBox {
                id: playlistFilePathTypeBox
                model: [KI18n.i18nc("@item:inlistbox Configure dialog, playlist save type", "Prefer relative paths"),
                        KI18n.i18nc("@item:inlistbox Configure dialog, playlist save type", "Always use absolute paths")]

                currentIndex: ElisaConfigurationDialog.alwaysUseAbsolutePlaylistPaths ? 1 : 0
                onActivated: {
                    ElisaConfigurationDialog.alwaysUseAbsolutePlaylistPaths = currentIndex === 0 ? false : true
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                Layout.maximumWidth: Kirigami.Units.gridUnit * 16
                text: KI18n.xi18nc("@info:tooltip Playlist Relative Paths", "When <interface>Prefer relative paths</interface> is selected, files in the same folder as the playlist will be referred with only the filename. Absolute paths are used in other cases.")
                wrapMode: Text.Wrap
                font: Kirigami.Theme.smallFont
            }
        }
    }

    // Music locations list
    // ====================
    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true

        Kirigami.Heading {
            Layout.fillWidth: true
            text: KI18n.i18nc("@title The configured folders where the user's music collection can be found", "Music folders:")
            level: 4
        }

        QQC2.ScrollView {
            id: scrollview

            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.maximumHeight: Kirigami.Units.gridUnit * 12

            // HACK: workaround for https://bugreports.qt.io/browse/QTBUG-83890
            QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff

            // Show the border
            Component.onCompleted: {
                if (scrollview.background) {
                    scrollview.background.visible = true;
                }
            }

            contentItem: ListView {
                id: pathList

                clip: true

                model: ElisaConfigurationDialog.rootPath

                delegate: Kirigami.SwipeListItem {
                    id: delegate

                    required property string modelData

                    width: pathList.width - pathList.leftMargin - pathList.rightMargin
                    text: modelData

                    // No hover or click effects wanted here
                    hoverEnabled: false
                    highlighted: false
                    down: false

                    actions: Kirigami.Action {
                        icon.name: "edit-delete"
                        text: KI18n.i18nc("@action:button", "Stop looking for music here")

                        visible: pathList.count > 1
                        onTriggered: ElisaConfigurationDialog.removeMusicLocation(delegate.modelData)
                    }
                }
            }
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing * 2

            QQC2.Button {
                text: KI18n.i18nc("@action:button", "Add New Location")
                icon.name: "list-add"

                Layout.alignment: Qt.AlignTop | Qt.AlignLeft

                onClicked: fileDialog.open()
                Accessible.onPressAction: onClicked

                Dialogs.FolderDialog {
                    id: fileDialog
                    title: KI18n.i18nc("@title:window", "Choose Folder")

                    currentFolder: StandardPaths.standardLocations(StandardPaths.HomeLocation)[0]

                    visible: false

                    onAccepted: {
                        let oldPaths = ElisaConfigurationDialog.rootPath
                        oldPaths.push(fileDialog.selectedFolder)
                        ElisaConfigurationDialog.rootPath = oldPaths
                    }
                }
            }
        }
    }
}
