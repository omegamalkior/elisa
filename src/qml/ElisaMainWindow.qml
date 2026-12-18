/*
   SPDX-FileCopyrightText: 2016 (c) Matthieu Gallien <matthieu_gallien@yahoo.fr>

   SPDX-License-Identifier: LGPL-3.0-or-later
 */

pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import QtQml
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Controls as QQC2
import QtQuick.Dialogs as Dialogs
import org.kde.config as KConfig
import org.kde.ki18n
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.formcard as FormCard
import org.kde.elisa
import Qt.labs.platform

import "mobile"

Kirigami.ApplicationWindow {
    id: mainWindow

    visible: true

    Connections {
        target: ElisaApplication.mediaPlayListProxyModel
        function onPlayListLoadFailed() {
            mainWindow.showPassiveNotification(KI18n.i18nc("@label", "Loading failed"), 7000, KI18n.i18nc("@action:button", "Retry"), () => loadPlaylistButton.clicked())
        }

        function onDisplayUndoNotification() {
            mainWindow.showPassiveNotification(KI18n.i18nc("@label", "Playlist cleared"), 7000, KI18n.i18nc("@action:button", "Undo"), () => ElisaApplication.mediaPlayListProxyModel.undoClearPlayList())
        }
    }

    Connections {
        target: ElisaApplication

        function onOpenAboutKDEPage() {
            const openDialogWindow = mainWindow.pageStack.pushDialogLayer(aboutKDEPage, {
                width: ElisaApplication.width
            }, {
                width: Kirigami.Units.gridUnit * 30,
                height: Kirigami.Units.gridUnit * 30,
                modality: Qt.NonModal
            });
        }

        function onOpenAboutAppPage() {
            const openDialogWindow = mainWindow.pageStack.pushDialogLayer(aboutAppPage, {
                width: ElisaApplication.width
            }, {
                width: Kirigami.Units.gridUnit * 30,
                height: Kirigami.Units.gridUnit * 30,
                modality: Qt.NonModal
            });
        }

        function onConfigureElisa() {
            if (Kirigami.Settings.isMobile) {
                mainWindow.pageStack.layers.push("MobileSettingsPage.qml");
            } else {
                const component = Qt.createComponent(Qt.resolvedUrl("./ConfigurationDialog.qml"));
                if (component.status === Component.Error) {
                    console.error(component.errorString());
                    return;
                }
                const window = component.createObject(mainWindow);
            }
        }

        function onGoBack() {
            contentView.goBack();
        }

        function onTogglePlaylist() {
            if (mainWindow.isWideScreen) {
                contentView.showPlaylist = !contentView.showPlaylist;
            } else {
                mainWindow.contextDrawer.open();
            }
        }

        function onClearPlaylist() {
            ElisaApplication.mediaPlayListProxyModel.clearPlayList();
        }

        function onSeek() {
            console.log("onSeek");
            ElisaApplication.audioControl.seek(mainWindow.mediaPlayerControl.playerControl.position + 10000);
        }

        function onScrub() {
            ElisaApplication.audioControl.seek(mainWindow.mediaPlayerControl.playerControl.position - 10000);
        }

        function onNextTrack() {
            ElisaApplication.mediaPlayListProxyModel.skipNextTrack(ElisaUtils.Manual);
        }

        function onPreviousTrack() {
            ElisaApplication.mediaPlayListProxyModel.skipPreviousTrack(ElisaApplication.audioPlayer.position);
        }

        function onPlayPause() {
            ElisaApplication.audioControl.playPause();
        }

        function onFind() {
            persistentSettings.expandedFilterView = !persistentSettings.expandedFilterView;
        }

        function onTogglePartyMode() {
            mainWindow.mediaPlayerControl.isMaximized = !mainWindow.mediaPlayerControl.isMaximized;
        }
    }

    Loader {
        id: mobileSidebar
        active: Kirigami.Settings.isMobile

        function updateSidebarIndex() {
            if (status === Loader.Ready) {
                item.viewIndex = (item as MobileSidebar).model.mapRowFromSource(contentView.viewManager.viewIndex)
            }
        }

        sourceComponent: MobileSidebar {
            model: contentView.pageProxyModel
            viewIndex: model.mapRowFromSource(contentView.viewManager.viewIndex)
            onSwitchView: viewIndex => contentView.viewManager.openView(model.mapRowToSource(viewIndex))
        }
    }

    globalDrawer: mobileSidebar.active ? mobileSidebar.item as MobileSidebar : null

    contextDrawer: Kirigami.ContextDrawer {
        id: playlistDrawer
        handleClosedIcon.name: "view-media-playlist"
        // force same color as header text; always has dark background
        handleClosedIcon.color: Theme.headerForegroundColor
        handleOpenIcon.name: "view-right-close"
        handleClosedToolTip: KI18n.i18nc("@action:button", "Show playlist drawer")
        handleOpenToolTip: KI18n.i18nc("@action:button", "Hide playlist drawer")

        handleVisible: !Kirigami.Settings.isMobile && (drawerOpen || mainWindow.spaceForPlayListIconInHeader)

        // Don't allow dragging it on non-mobile as the UX is not so great; see
        // https://bugs.kde.org/show_bug.cgi?id=468211 and
        // https://bugs.kde.org/show_bug.cgi?id=478121
        interactive: Kirigami.Settings.isMobile

        // without this drawer button is never shown
        enabled: true
        MediaPlayListView {
            anchors.fill: parent
        }

        StateGroup {
            states: [
                State {
                    name: "inactive"
                    when: mainWindow.isWideScreen && !mainWindow.inPartyMode
                    PropertyChanges {
                        playlistDrawer.collapsed: true
                        playlistDrawer.visible: false
                        playlistDrawer.drawerOpen: false
                        playlistDrawer.handleVisible: false
                    }
                }
            ]
        }
    }

    DropArea {
        id: dropArea

        // archives (zip, 7z, rar, tar...) are unpacked into the music folder and sorted
        readonly property var archivePattern: /\.(zip|7z|rar|tar|tgz|tbz2|txz|tar\.(gz|bz2|xz|zst))$/i
        property bool archiveDrag: false
        property bool arkDrag: false
        // songs dragged out of an archive opened in Ark carry no file, only how to ask Ark for them
        readonly property string arkService: "application/x-kde-ark-dndextract-service"
        readonly property string arkPath: "application/x-kde-ark-dndextract-path"

        function isArkDrag(formats) {
            return ElisaApplication.canImportArchives() && formats.indexOf(arkService) !== -1 && formats.indexOf(arkPath) !== -1
        }

        function archivesIn(urls) {
            const archives = []
            for (let i = 0; i < urls.length; ++i) {
                const url = urls[i].toString()
                if (url.startsWith("file:") && archivePattern.test(decodeURIComponent(url))) {
                    archives.push(urls[i])
                }
            }
            return archives
        }

        anchors.fill: parent
        z: 1000

        onEntered: drag => {
            arkDrag = isArkDrag(drag.formats)
            archiveDrag = arkDrag || (drag.hasUrls && ElisaApplication.canImportArchives() && archivesIn(drag.urls).length > 0)
        }
        onExited: {
            archiveDrag = false
            arkDrag = false
        }

        onDropped: drop => {
            archiveDrag = false
            arkDrag = false
            if (isArkDrag(drop.formats)) {
                // only the dragged songs are taken out; the archive stays packed
                ElisaApplication.importFromArk(drop.getDataAsString(arkService), drop.getDataAsString(arkPath))
                drop.accept(Qt.CopyAction)
                return
            }
            if (!drop.hasUrls) {
                return
            }

            const urls = drop.urls
            const archives = ElisaApplication.canImportArchives() ? archivesIn(urls) : []
            const archiveNames = archives.map(url => url.toString())
            const others = []
            for (let i = 0; i < urls.length; ++i) {
                if (archiveNames.indexOf(urls[i].toString()) === -1) {
                    others.push(urls[i])
                }
            }

            if (archives.length > 0) {
                // progress is shown in the small bar at the bottom of the window
                ElisaApplication.importArchives(archives)
            }
            if (others.length > 0 && !ElisaApplication.openFiles(others)) {
                mainWindow.showPassiveNotification(KI18n.i18nc("@info:status", "Could not load some files. Elisa can only open audio and playlist files."), 7000, "", function() {})
            }
        }

        // shown over the whole window while an archive is dragged over it; the app stays visible behind
        Rectangle {
            anchors.fill: parent
            visible: dropArea.archiveDrag
            color: Qt.alpha(Kirigami.Theme.backgroundColor, 0.72)
            border.color: Kirigami.Theme.highlightColor
            border.width: 3
            radius: Kirigami.Units.cornerRadius

            Accessible.role: Accessible.Pane
            Accessible.name: dropLabel.text

            ColumnLayout {
                anchors.centerIn: parent
                spacing: Kirigami.Units.largeSpacing

                Kirigami.Icon {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Kirigami.Units.iconSizes.enormous
                    Layout.preferredHeight: Kirigami.Units.iconSizes.enormous
                    source: "archive-extract"
                    fallback: "folder-music"
                    color: Kirigami.Theme.highlightColor
                    isMask: false
                }

                Kirigami.Heading {
                    id: dropLabel

                    Layout.alignment: Qt.AlignHCenter
                    level: 1
                    text: KI18n.i18nc("@label shown while dragging an archive over Elisa", "Drop for Auto-Sort")
                }

                QQC2.Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: dropArea.arkDrag ? KI18n.i18nc("@label", "Only the dragged songs are taken out of the archive and sorted into Artist/Album folders")
                                           : KI18n.i18nc("@label", "Unpacked into your music folder and sorted into Artist/Album folders")
                    opacity: 0.8
                }
            }
        }
    }

    // small progress bar for archives dropped on Elisa: unpacking, then sorting;
    // it floats at the bottom and leaves the rest of the app usable
    Rectangle {
        id: importProgressBar

        visible: ElisaApplication.importBusy
        z: 999

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Kirigami.Units.gridUnit * 3
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 2, Kirigami.Units.gridUnit * 26)
        height: importRow.implicitHeight + Kirigami.Units.smallSpacing * 2

        radius: Kirigami.Units.cornerRadius
        color: Kirigami.Theme.backgroundColor
        border.color: Kirigami.Theme.disabledTextColor
        border.width: 1

        Kirigami.Theme.colorSet: Kirigami.Theme.Window
        Kirigami.Theme.inherit: false

        RowLayout {
            id: importRow

            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.largeSpacing

            Kirigami.Icon {
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                source: ElisaApplication.importDone ? "dialog-ok" : "archive-extract"
                fallback: "folder-music"
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                QQC2.Label {
                    Layout.fillWidth: true
                    text: ElisaApplication.importStatus
                    elide: Text.ElideMiddle
                    font: Kirigami.Theme.smallFont
                }

                QQC2.ProgressBar {
                    Layout.fillWidth: true
                    visible: !ElisaApplication.importDone
                    from: 0
                    to: 1
                    indeterminate: ElisaApplication.importProgress < 0
                    value: Math.max(ElisaApplication.importProgress, 0)
                }
            }

            QQC2.Label {
                visible: !ElisaApplication.importDone && ElisaApplication.importProgress >= 0
                text: Math.round(ElisaApplication.importProgress * 100) + "%"
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                font.features: { "tnum": 1 }
            }

            QQC2.ToolButton {
                visible: ElisaApplication.importDone
                icon.name: "window-close"
                display: QQC2.AbstractButton.IconOnly
                text: KI18n.i18nc("@action:button", "Close")
                onClicked: ElisaApplication.dismissImportStatus()
            }
        }
    }

    // HACK: since elisa's main view hasn't been ported to a page, but page layers are used for mobile settings
    // lower the main view and mobile footer's z to be behind the layer when there are layers added (normally it is in front)
    property bool layerOnTop: pageStack.layers.depth > 1

    // disable certain transitions at startup
    property bool transitionsEnabled: false
    Timer {
        interval: 10
        running: true
        repeat: false
        onTriggered: { mainWindow.transitionsEnabled = true }
    }

    minimumWidth: Kirigami.Units.gridUnit * (Kirigami.Settings.isMobile ? 17 : 34)
    property int minHeight: Kirigami.Units.gridUnit * 17

    property string previousStateBeforeFullScreen: "windowed"
    function restorePreviousStateBeforeFullScreen() {
        if (previousStateBeforeFullScreen === "windowed") {
            showNormal()
        } else if (previousStateBeforeFullScreen === "maximized") {
            // Need to make it windowed before showMaximized will work, apparently
            showNormal()
            showMaximized()
        } else if (previousStateBeforeFullScreen === "minimized") {
            showMinimized()
        } else if (previousStateBeforeFullScreen === "hidden") {
            show()
        } else if (previousStateBeforeFullScreen === "automatic") {
            show()
        }
    }
    function goFullScreen() {
        if (visibility === Window.Windowed) {
            previousStateBeforeFullScreen = "windowed"
        } else if (visibility === Window.Maximized) {
            previousStateBeforeFullScreen = "maximized"
        } else if (visibility === Window.Minimized) {
            previousStateBeforeFullScreen = "minimized"
        } else if (visibility === Window.Hidden) {
            previousStateBeforeFullScreen = "hidden"
        } else if (visibility === Window.AutomaticVisibility){
            previousStateBeforeFullScreen = "automatic"
        }
        showFullScreen()
    }

    LayoutMirroring.enabled: Application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    width: Kirigami.Units.gridUnit * 50
    height: Kirigami.Units.gridUnit * 36

    title: ElisaApplication.manageHeaderBar.title ? KI18n.i18nc("@title:window", "%1 — Elisa", ElisaApplication.manageHeaderBar.title) : KI18n.i18nc("@title:window", "Elisa")

    readonly property int initialViewIndex: 3

    // right-click menu shared by all albums and songs
    function openEntryMenu(info) {
        entryContextMenu.openFor(info)
    }

    function askToSortMusic() {
        sortMusicDialog.open()
    }

    Kirigami.PromptDialog {
        id: sortMusicDialog

        title: KI18n.i18nc("@title:window", "Sort the Music Folder?")
        subtitle: KI18n.i18nc("@info", "All songs in your music folders will be moved into folders named Artist/Album, using their tags. Songs without tags stay where they are. Playlists saved as files may no longer find moved songs.")
        standardButtons: Kirigami.Dialog.Cancel

        customFooterActions: [
            Kirigami.Action {
                text: KI18n.i18nc("@action:button", "Sort")
                icon.name: "folder-music"
                onTriggered: {
                    sortMusicDialog.close()
                    ElisaApplication.sortMusicFolders()
                }
            }
        ]
    }

    Connections {
        target: ElisaApplication

        function onMusicSorted(moved, failed) {
            if (failed > 0) {
                mainWindow.showPassiveNotification(KI18n.i18nc("@info:status", "%1 songs sorted into Artist/Album folders, %2 could not be moved.", moved, failed), 7000)
            } else if (moved > 0) {
                mainWindow.showPassiveNotification(KI18n.i18ncp("@info:status", "%1 song sorted into its Artist/Album folder.", "%1 songs sorted into Artist/Album folders.", moved), 7000)
            }
        }
    }

    EntryContextMenu {
        id: entryContextMenu
        onNotify: message => mainWindow.showPassiveNotification(message, 7000)
    }

    // volume keyboard shortcuts
    Shortcut {
        sequences: ["Ctrl+Up"]
        context: Qt.ApplicationShortcut
        onActivated: {
            const control = mainWindow.mediaPlayerControl ? mainWindow.mediaPlayerControl.playerControl : null
            if (control) {
                control.volume = Math.min(100, control.volume + 5)
            }
        }
    }

    Shortcut {
        sequences: ["Ctrl+Down"]
        context: Qt.ApplicationShortcut
        onActivated: {
            const control = mainWindow.mediaPlayerControl ? mainWindow.mediaPlayerControl.playerControl : null
            if (control) {
                control.volume = Math.max(0, control.volume - 5)
            }
        }
    }

    readonly property var mediaPlayerControl: Kirigami.Settings.isMobile ? mobileFooterBarLoader.item : headerBarLoader.item
    readonly property alias fileDialog: fileDialog

    readonly property bool inPartyMode: (headerBarLoader.item as HeaderBar)?.isMaximized ?? false
    readonly property bool isWideScreen: mainWindow.width >= Theme.viewSelectorSmallSizeThreshold
    readonly property bool spaceForPlayListIconInHeader: headerBarLoader.active && headerBarLoader.height > headerBarLoader.toolBarHeight * 2

    readonly property int safeAreaTop: Kirigami.Settings.isMobile ? (mainWindow.SafeArea?.margins.top ?? 0) : 0
    readonly property int safeAreaBottom: Kirigami.Settings.isMobile ? (mainWindow.SafeArea?.margins.bottom ?? 0) : 0
    readonly property int safeAreaLeft: Kirigami.Settings.isMobile ? (mainWindow.SafeArea?.margins.left ?? 0) : 0
    readonly property int safeAreaRight: Kirigami.Settings.isMobile ? (mainWindow.SafeArea?.margins.right ?? 0) : 0

    // Avoid Ambiguity with Plasma Global Quit-Shortcut
    quitAction.enabled: false

    // Setup keyboard shortcuts for actions that aren't used in the GUI
    Kirigami.Action {
        fromQAction: ElisaActions.goBackQAction
    }

    Kirigami.Action {
        fromQAction: ElisaActions.clearPlaylistQAction
    }

    Kirigami.Action {
        fromQAction: ElisaActions.seekQAction
    }

    Kirigami.Action {
        fromQAction: ElisaActions.scrubQAction
    }

    Kirigami.Action {
        fromQAction: ElisaActions.nextTrackQAction
    }

    Kirigami.Action {
        fromQAction: ElisaActions.previousTrackQAction
    }

    Kirigami.Action {
        fromQAction: ElisaActions.playPauseQAction
    }

    Kirigami.Action {
        fromQAction: ElisaActions.editFindQAction
    }

    Kirigami.Action {
        fromQAction: ElisaActions.togglePartyModeQAction
    }

    Dialogs.FileDialog {
        id: fileDialog

        // Keep these in sync with MIME types listed in org.kde.elisa.desktop.cmake
        readonly property string playlistFormats: "*.m3u* *.pls"
        readonly property string musicFormats: "*.aac *.m4a *.ra *.rax *.oga *.ogg *.opus *.spx *.flac *.mp3 *.wma *.mpc *.mpp *.mp+ *.wav *.ogm"

        function savePlaylist() {
            nameFilters = [ KI18n.i18nc("@option file type (mime type) for m3u, m3u8 playlist file formats; do not translate *.m3u*", "m3u8, m3u Playlist File (*.m3u*)"), KI18n.i18nc("@option file type (mime type) for pls playlist file formats; do not translate *.pls", "pls Playlist File (*.pls)")]
            defaultSuffix = 'm3u8'
            fileMode = FileDialog.SaveFile
            open()
        }
        function loadPlaylistOrMusicFile() {
            nameFilters = [
                KI18n.i18nc("@option Allow opening music and playlist files. %1 and %2 are lists of untranslated file extensions", "Playlist files and music files (%1 %2) (%1 %2)", playlistFormats, musicFormats),
                KI18n.i18nc("@option Allow opening playlist files. %1 is an untranslated list of file extensions", "Playlist files (%1) (%1)", playlistFormats),
                KI18n.i18nc("@option Allow opening music files. %1 is an untranslated list of file extensions", "Music files (%1) (%1)", musicFormats)
            ]
            fileMode = FileDialog.OpenFile
            open()
        }

        currentFolder: StandardPaths.writableLocation(StandardPaths.MusicLocation)

        onAccepted: {
            if (fileMode === FileDialog.SaveFile) {
                if (!ElisaApplication.mediaPlayListProxyModel.savePlayList(selectedFile)) {
                    mainWindow.showPassiveNotification(KI18n.i18nc("@label", "Saving failed"), 7000, KI18n.i18nc("@action:button", "Retry"), () => savePlaylistButton.clicked())
                }
            } else {
                let selectedFileExtension = selectedFile.toString().split('.').pop()
                if (playlistFormats.includes(selectedFileExtension)) {
                    ElisaApplication.mediaPlayListProxyModel.loadPlayList(selectedFile)
                } else {
                    ElisaApplication.openFiles(selectedFiles)
                }
            }
        }
    }

    KConfig.WindowStateSaver {
        configGroupName: "MainWindow"
    }

    Settings {
        id: persistentSettings

        property var playListState

        property var audioPlayerState

        property var contentViewState
        property real playListPreferredWidth

        property double playControlItemVolume : 100.0
        property bool playControlItemMuted : false

        property bool expandedFilterView: false

        property bool showPlaylist: true

        property bool headerBarIsMaximized: false
        property real headerBarHeight : 100000.0

        property bool nowPlayingPreferLyric: false
    }

    Connections {
        target: Application
        function onAboutToQuit() {
            persistentSettings.playListState = ElisaApplication.mediaPlayListProxyModel.persistentState;
            persistentSettings.audioPlayerState = ElisaApplication.audioControl.persistentState
            persistentSettings.contentViewState = contentView.saveState();
            persistentSettings.playListPreferredWidth = contentView.playListPreferredWidth;

            persistentSettings.playControlItemVolume = mediaPlayerControl.playerControl.volume
            persistentSettings.playControlItemMuted = mediaPlayerControl.playerControl.muted

            persistentSettings.showPlaylist = contentView.showPlaylist

            if (Kirigami.Settings.isMobile) {
                persistentSettings.headerBarIsMaximized = (mobileFooterBarLoader.item as MobileFooterBar).isMaximized
            } else {
                persistentSettings.headerBarIsMaximized = (headerBarLoader.item as HeaderBar).isMaximized
            }
        }
    }

    Loader {
        id: mprisloader
        active: false

        sourceComponent:  PlatformIntegration {
            id: platformInterface

            playListModel: ElisaApplication.mediaPlayListProxyModel
            audioPlayerManager: ElisaApplication.audioControl
            player: ElisaApplication.audioPlayer
            headerBarManager: ElisaApplication.manageHeaderBar
            manageMediaPlayerControl: ElisaApplication.playerControl
            showProgressOnTaskBar: ElisaApplication.showProgressOnTaskBar
            showSystemTrayIcon: ElisaApplication.showSystemTrayIcon
            elisaMainWindow: mainWindow

            onRaisePlayer: function() {
                mainWindow.visible = true
                mainWindow.raise()
                mainWindow.requestActivate()
            }
        }
    }

    Connections {
        target: ElisaApplication.audioPlayer
        function onVolumeChanged() {
            if (mainWindow.mediaPlayerControl !== null) {
                mainWindow.mediaPlayerControl.playerControl.volume = ElisaApplication.audioPlayer.volume
            }
        }
        function onMutedChanged() {
            if (mainWindow.mediaPlayerControl !== null) {
                mainWindow.mediaPlayerControl.playerControl.muted = ElisaApplication.audioPlayer.muted
            }
        }
    }

    // mobile footer bar
    Loader {
        id: mobileFooterBarLoader
        anchors.fill: parent

        active: Kirigami.Settings.isMobile
        visible: active

        // footer bar fills the whole page, so only be in front of the main view when it is opened
        // otherwise, it captures all mouse/touch events on the main view
        z: (!item || (item as MobileFooterBar).contentY === 0) ? (mainWindow.layerOnTop ? -1 : 0) : 999

        readonly property real toolBarHeight: active ? (item as MobileFooterBar).trackControl.height : 0

        sourceComponent: MobileFooterBar {
            id: mobileFooterBar
            contentHeight: mainWindow.height * 2

            focus: true

            safeAreaTop: mainWindow.safeAreaTop
            safeAreaBottom: mainWindow.safeAreaBottom
            safeAreaLeft: mainWindow.safeAreaLeft
            safeAreaRight: mainWindow.safeAreaRight

            album: (ElisaApplication.manageHeaderBar.album !== undefined ? ElisaApplication.manageHeaderBar.album : '')
            title: ElisaApplication.manageHeaderBar.title
            artist: (ElisaApplication.manageHeaderBar.artist !== undefined ? ElisaApplication.manageHeaderBar.artist : '')
            albumArtist: (ElisaApplication.manageHeaderBar.albumArtist !== undefined ? ElisaApplication.manageHeaderBar.albumArtist : '')
            image: ElisaApplication.manageHeaderBar.image
            albumID: ElisaApplication.manageHeaderBar.albumId

            ratingVisible: false

            // since we have multiple volume bars, and only one is linked directly to audio, sync the other one (trackControl)
            Binding on playerControl.volume {
                when: mobileFooterBar.trackControl.volumeSlider.moved
                value: mobileFooterBar.trackControl.volume
            }
            Component.onCompleted: {
                trackControl.volume = Qt.binding(() => mobileFooterBar.playerControl.volume);
            }

            onOpenArtist: { contentView.openArtist(artist) }
            onOpenNowPlaying: { contentView.openNowPlaying() }
            onOpenAlbum: { contentView.openAlbum(album, albumArtist, image, albumID) }
        }
    }

    Rectangle {
        id: mainContent

        visible: !mainWindow.layerOnTop

        color: palette.base
        anchors.fill: parent
        anchors.bottomMargin: mobileFooterBarLoader.toolBarHeight + mainWindow.safeAreaBottom

        ColumnLayout {
            anchors.fill: parent
            anchors.topMargin: mainWindow.safeAreaTop
            anchors.leftMargin: mainWindow.safeAreaLeft
            anchors.rightMargin: mainWindow.safeAreaRight
            spacing: 0

            // desktop header bar
            Loader {
                id: headerBarLoader
                active: !Kirigami.Settings.isMobile
                visible: active

                Layout.minimumHeight: persistentSettings.isMaximized ? Layout.maximumHeight : toolBarHeight
                Layout.maximumHeight: persistentSettings.isMaximized ? Layout.maximumHeight : Math.round(mainWindow.height * 0.2 + toolBarHeight)
                Layout.fillWidth: true
                Layout.preferredHeight: status === Loader.Ready ? (item as HeaderBar).handlePosition : normalHeight

                // height when HeaderBar is not maximized
                property int normalHeight : persistentSettings.headerBarHeight
                readonly property real toolBarHeight: active ? (item as HeaderBar).playerControl.height : 0

                Component.onDestruction: {
                    // saving height in onAboutToQuit() leads to invalid values, so we do it here
                    if (!Kirigami.Settings.isMobile) {
                        if ((headerBarLoader.item as HeaderBar).isMaximized) {
                            persistentSettings.headerBarHeight = normalHeight
                        } else {
                            persistentSettings.headerBarHeight = Layout.preferredHeight
                        }
                    }
                }

                sourceComponent: HeaderBar {
                    id: headerBar

                    focus: true
                    transitionsEnabled: mainWindow.transitionsEnabled

                    album: (ElisaApplication.manageHeaderBar.album !== undefined ? ElisaApplication.manageHeaderBar.album : '')
                    title: ElisaApplication.manageHeaderBar.title
                    artist: (ElisaApplication.manageHeaderBar.artist !== undefined ? ElisaApplication.manageHeaderBar.artist : '')
                    albumArtist: (ElisaApplication.manageHeaderBar.albumArtist !== undefined ? ElisaApplication.manageHeaderBar.albumArtist : '')
                    image: ElisaApplication.manageHeaderBar.image
                    albumID: ElisaApplication.manageHeaderBar.albumId
                    handlePosition: persistentSettings.headerBarHeight

                    ratingVisible: false

                    playerControl.isMaximized: persistentSettings.headerBarIsMaximized
                    onOpenArtist: contentView.openArtist(artist)
                    onOpenNowPlaying: contentView.openNowPlaying()
                    onOpenAlbum: contentView.openAlbum(album, albumArtist, image, albumID)

                    // animations
                    StateGroup {
                        id: mainWindowState
                        states: [
                            State {
                                name: "headerBarIsNormal"
                                when: !headerBar.isMaximized

                                PropertyChanges {
                                    mainWindow.minimumHeight: mainWindow.minHeight * 1.5
                                    explicit: true
                                }
                                PropertyChanges {
                                    headerBarLoader.Layout.preferredHeight: headerBar.handlePosition
                                }
                            },
                            State {
                                name: "headerBarIsMaximized"
                                // Workaround: only do this when transitions are enabled, or the playlist layout will be messed up
                                when: headerBar.isMaximized && mainWindow.transitionsEnabled

                                PropertyChanges {
                                    mainWindow.minimumHeight: mainWindow.minHeight
                                    explicit: true
                                }
                                PropertyChanges {
                                    // TODO: this should be ported away fom custom parsing to make qmllint happy
                                    // but doing so breaks the animation on entering/exiting party mode.
                                    // needs to be looked at with fresh eyes at some point.
                                    target: headerBarLoader
                                    Layout.minimumHeight: mainWindow.height
                                    Layout.maximumHeight: mainWindow.height
                                    Layout.preferredHeight: Layout.maximumHeight
                                }
                                StateChangeScript {
                                    script: headerBarLoader.normalHeight = headerBarLoader.height
                                }
                            }
                        ]
                        transitions: Transition {
                            enabled: mainWindow.transitionsEnabled
                            NumberAnimation {
                                properties: "Layout.minimumHeight, Layout.maximumHeight, minimumHeight"
                                easing.type: Easing.InOutQuad
                                duration: Kirigami.Units.longDuration
                            }
                        }
                    }
                }
            }

            UpdateBanner {
                Layout.fillWidth: true
                Layout.margins: visible ? Kirigami.Units.smallSpacing : 0
            }

            ContentView {
                id: contentView
                Layout.fillHeight: true
                Layout.fillWidth: true
                showPlaylist: persistentSettings.showPlaylist
                showExpandedFilterView: persistentSettings.expandedFilterView
                playlistDrawer: mainWindow.contextDrawer
                initialIndex: ElisaApplication.initialViewIndex
                enabled: headerBarLoader.height !== mainWindow.height // Avoid taking keyboard focus when not visible

                onViewIndexChanged: mobileSidebar.updateSidebarIndex()
            }

            FooterBar {
                Layout.fillWidth: true
            }
        }
    }

    // capture mouse events behind flickable when it is open
    MouseArea {
        visible: Kirigami.Settings.isMobile && mobileFooterBarLoader.item.contentY !== 0 // only capture when the mobile footer panel is open
        anchors.fill: mobileFooterBarLoader
        preventStealing: true
        onClicked: mouse => mouse.accepted = true
    }

    Component.onCompleted:
    {
        ElisaApplication.initialize()

        if (persistentSettings.maximized) {
            showMaximized();
        }

        if (persistentSettings.playListState) {
            ElisaApplication.mediaPlayListProxyModel.persistentState = persistentSettings.playListState
        }

        if (persistentSettings.audioPlayerState) {
            ElisaApplication.audioControl.persistentState = persistentSettings.audioPlayerState
        }

        contentView.playListHiddenCachedWidth = persistentSettings.playListPreferredWidth;
        if (persistentSettings.contentViewState) {
            contentView.restoreState(persistentSettings.contentViewState);
        }
        if (!(persistentSettings.playListPreferredWidth >= 16 * Kirigami.Units.gridUnit)) {
            // never resized by the user, or left at the narrow width older builds saved
            // (song titles get cut off): start with a readable playlist width
            contentView.applyDefaultPlayListWidth();
        }

        // it seems the header/footer bars load before settings are loaded, so we need to set their settings here
        mediaPlayerControl.playerControl.volume = persistentSettings.playControlItemVolume;
        mediaPlayerControl.playerControl.muted = persistentSettings.playControlItemMuted;

        ElisaApplication.audioPlayer.muted = Qt.binding(() => mediaPlayerControl.playerControl.muted);
        ElisaApplication.audioPlayer.volume = Qt.binding(() => mediaPlayerControl.playerControl.volume);

        mprisloader.active = true

        if (!ElisaApplication.openFiles(elisaStartupArguments)) {
            showPassiveNotification(KI18n.i18nc("@info:status", "Could not load some files. Elisa can only open audio and playlist files."), 7000, "", function() {})
        }
    }

    Component {
        id: aboutKDEPage
        FormCard.AboutKDEPage {}
    }

    Component {
        id: aboutAppPage
        FormCard.AboutPage {}
    }
}
