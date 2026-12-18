import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import qs.services

// The whole lock screen visual: wallpaper, shade, big clock, date and password
// field.  It is deliberately still apart from a short fade-in when the session
// locks.  A WlSessionLockSurface can render it, and the Settings preview can
// reuse it with injected values.
Item {
    id: view
    property var ctl: null
    property bool primary: true
    // Screen name of the surface this view is rendered on (empty in previews).
    // Used to move the single password field to whichever screen is typed on.
    property string surfaceScreen: ""
    property date now: new Date()

    // Injected in previews; the real lock surface takes them from Settings/Theme.
    property string clockStyle: Settings.lockClockStyle
    property string wallpaperPath: Settings.lockWallpaper
    property string surfaceStyle: Settings.lockStyleMode === "inherit" ? Theme.styleMode : Settings.lockStyleMode
    property int wallpaperBlur: Settings.lockBlur
    property int wallpaperShade: Settings.lockShade
    property string fontFamily: Theme.font
    property bool is24h: ctl && ctl.clock24h !== undefined ? ctl.clock24h : Settings.clock24h

    readonly property string resolvedWallpaper: wallpaperPath.trim().replace(/^~(?=\/|$)/, Quickshell.env("HOME"))
    readonly property string password: ctl ? ctl.password : ""
    readonly property string message: ctl ? ctl.message : ""
    readonly property bool authenticating: ctl ? ctl.authenticating : false
    function syncDots() {
        var n = password.length
        while (dotsModel.count < n) dotsModel.append({})
        while (dotsModel.count > n) dotsModel.remove(dotsModel.count - 1)
    }

    // ---- Transitions -------------------------------------------------------------
    // Lock:   an iris opens from the centre with a glowing accent ring, the wallpaper
    //         pulls back from a zoom while its blur and shade sweep in, then the clock
    //         drops in, the date rises and the password pill grows out of a dot.
    // Unlock: the pill flashes the accent, the clock, date and pill lift away, and the
    //         wallpaper's blur and shade clear so the screen settles onto a sharp
    //         wallpaper right as the session is released (see PixelLock.exitMs).
    // Every duration goes through Theme.dur, so Motion speed and "animations off" apply.
    property real iris: 1        // 0 = closed point, 1 = fully open
    property real wpZoom: 1
    property real blurAmt: 1     // 0..1 of the configured blur
    property real shade: 1       // 0..1 of the configured shade
    property real clockIn: 1
    property real dateIn: 1
    property real passIn: 1
    property real out: 0         // 0..1 unlock departure
    property real flash: 0       // accent flash on the pill when the password is accepted
    readonly property real irisDiameter: Math.sqrt(width * width + height * height) + 8
    opacity: primary ? 1 : 0.76

    ParallelAnimation {
        id: entry
        NumberAnimation { target: view; property: "iris"; from: 0; to: 1; duration: Theme.dur(720); easing.type: Easing.OutCubic }
        NumberAnimation { target: view; property: "wpZoom"; from: 1.18; to: 1; duration: Theme.dur(1250); easing.type: Easing.OutQuint }
        NumberAnimation { target: view; property: "blurAmt"; from: 0; to: 1; duration: Theme.dur(1000); easing.type: Easing.OutCubic }
        NumberAnimation { target: view; property: "shade"; from: 0; to: 1; duration: Theme.dur(800); easing.type: Easing.OutCubic }
        SequentialAnimation {
            PauseAnimation { duration: Theme.dur(180) }
            NumberAnimation { target: view; property: "clockIn"; from: 0; to: 1; duration: Theme.dur(700); easing.type: Easing.OutBack; easing.overshoot: 1.4 }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.dur(320) }
            NumberAnimation { target: view; property: "dateIn"; from: 0; to: 1; duration: Theme.dur(560); easing.type: Easing.OutCubic }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.dur(420) }
            NumberAnimation { target: view; property: "passIn"; from: 0; to: 1; duration: Theme.dur(720); easing.type: Easing.OutBack; easing.overshoot: 1.2 }
        }
    }
    ParallelAnimation {
        id: exit
        SequentialAnimation {
            NumberAnimation { target: view; property: "flash"; from: 0; to: 1; duration: Theme.dur(110); easing.type: Easing.OutCubic }
            NumberAnimation { target: view; property: "flash"; to: 0; duration: Theme.dur(300); easing.type: Easing.InCubic }
        }
        SequentialAnimation {
            PauseAnimation { duration: Theme.dur(80) }
            NumberAnimation { target: view; property: "out"; from: 0; to: 1; duration: Theme.dur(360); easing.type: Easing.InBack; easing.overshoot: 1.1 }
        }
        NumberAnimation { target: view; property: "blurAmt"; to: 0; duration: Theme.dur(520); easing.type: Easing.InOutCubic }
        NumberAnimation { target: view; property: "shade"; to: 0; duration: Theme.dur(520); easing.type: Easing.InOutCubic }
        SequentialAnimation {
            NumberAnimation { target: view; property: "wpZoom"; to: 1.04; duration: Theme.dur(200); easing.type: Easing.OutCubic }
            NumberAnimation { target: view; property: "wpZoom"; to: 1; duration: Theme.dur(320); easing.type: Easing.InOutCubic }
        }
    }
    function resetIn() { exit.stop(); entry.stop(); entryFallback.stop(); entryPending = false; out = 0; flash = 0 }
    // The lock surface is created fresh on every lock, so the wallpaper is still decoding
    // when it first appears. The entry waits for it (or gives up after entryFallback),
    // otherwise the whole animation would play over the bare surface colour.
    readonly property bool wallReady: resolvedWallpaper === "" || wallpaper.status === Image.Ready
                                      || wallpaper.status === Image.Error
    property bool entryPending: false
    onWallReadyChanged: if (wallReady) startPendingEntry()
    function startPendingEntry() {
        if (!entryPending) return
        entryPending = false
        entryFallback.stop()
        Qt.callLater(function () { entry.restart() })   // after the wallpaper's first frame
    }
    Timer { id: entryFallback; interval: 600; onTriggered: { view.entryPending = true; view.startPendingEntry() } }
    function playEntry() {
        if (view.ctl && !view.ctl.locked) return
        resetIn()
        if (Theme.animations) {
            // start values up front: delayed tracks would otherwise show their old value
            // until their pause ends
            iris = 0; wpZoom = 1.18; blurAmt = 0; shade = 0; clockIn = 0; dateIn = 0; passIn = 0
            entryPending = true
            if (wallReady) startPendingEntry()
            else entryFallback.restart()
        } else {
            iris = 1; wpZoom = 1; blurAmt = 1; shade = 1; clockIn = 1; dateIn = 1; passIn = 1
        }
    }
    Component.onCompleted: playEntry()
    Connections {
        target: view.ctl
        ignoreUnknownSignals: true
        function onLockedChanged() {
            if (view.ctl.locked) { view.now = new Date(); view.playEntry() }
            else { entry.stop(); exit.stop() }
        }
        function onUnlockingChanged() { if (view.ctl.unlocking) { entry.stop(); exit.restart() } }
    }

    Timer {
        interval: 1000
        repeat: true
        // Only tick while the lock is actually up; unlocked surfaces stay still.
        running: !view.ctl || view.ctl.locked
        onTriggered: view.now = new Date()
    }

    // Outside the opening iris: the plain, sharp wallpaper (not the bare surface colour),
    // so the iris reads as frost spreading over the desktop.
    Image {
        anchors.fill: parent
        visible: view.iris < 1 && status === Image.Ready
        source: wallpaper.source
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
    }

    Item {
        id: scene
        anchors.fill: parent
        // drawn through the iris mask while it opens; drawn directly afterwards
        visible: view.iris >= 1

        Item {
            id: wpLayer
            anchors.fill: parent
            scale: view.wpZoom
            Image {
                id: wallpaper
                anchors.fill: parent
                source: view.resolvedWallpaper !== "" ? "file://" + view.resolvedWallpaper : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                visible: status === Image.Ready
            }
            MultiEffect {
                anchors.fill: wallpaper
                source: wallpaper
                visible: blurEnabled && wallpaper.visible
                blurEnabled: view.surfaceStyle === "glass" && view.wallpaperBlur > 0
                blur: blurEnabled ? view.blurAmt : 0
                blurMax: blurEnabled ? view.wallpaperBlur : 0
            }
        }
        Rectangle {
            anchors.fill: parent
            opacity: view.shade
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha("#080a10", 0.16 + view.wallpaperShade / 200) }
                GradientStop { position: 0.56; color: Qt.alpha("#0b0d14", 0.28 + view.wallpaperShade / 160) }
                GradientStop { position: 1; color: Qt.alpha("#080a10", 0.42 + view.wallpaperShade / 160) }
            }
        }

        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(view.width * 0.9, 1050)
            spacing: Math.max(8, view.height * 0.012)

            LockClock {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(view.height * 0.34, 310)
                now: view.now
                is24h: view.is24h
                style: view.clockStyle
                fontFamily: view.fontFamily
                // drops in from above with an overshoot; lifts away and grows on unlock
                opacity: Math.min(1, view.clockIn * 1.4) * (1 - view.out)
                scale: 0.86 + 0.14 * view.clockIn + 0.08 * view.out
                transform: Translate { y: -70 * (1 - view.clockIn) - 90 * view.out }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: Qt.formatDateTime(view.now, "dddd, MMMM d") + (view.is24h ? "" : "  ·  " + (view.now.getHours() < 12 ? "AM" : "PM"))
                color: Qt.alpha("#f0f2f5", 0.78)
                font.family: view.fontFamily
                font.pixelSize: Math.max(14, Math.min(18, view.height * 0.021))
                opacity: view.dateIn * (1 - view.out)
                transform: Translate { y: 26 * (1 - view.dateIn) - 70 * view.out }
            }

            Item { Layout.preferredHeight: Math.max(18, view.height * 0.04) }

            Rectangle {
                id: passCapsule
                visible: view.ctl !== null
                // Only the focused monitor shows the password entry. The hidden
                // copies stay alive so typing works from any screen, but the dots
                // and the prompt appear on one display only.
                property real primaryFade: view.primary ? 1 : 0
                Behavior on primaryFade { enabled: Theme.animations; NumberAnimation { duration: 120 } }
                // grows out of a dot on lock, flashes the accent and lifts away on unlock
                opacity: primaryFade * Math.min(1, view.passIn * 2) * (1 - view.out)
                transform: Translate { y: 34 * (1 - view.passIn) - 50 * view.out }
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: true
                Layout.maximumWidth: 340
                Layout.preferredHeight: 54
                // no box: only the dots show (the hidden input still takes the typing)
                color: "transparent"

                TextInput {
                    id: pw
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    verticalAlignment: TextInput.AlignVCenter
                    horizontalAlignment: TextInput.AlignHCenter
                    echoMode: TextInput.Password
                    cursorVisible: false
                    cursorDelegate: Item { visible: false; width: 0; height: 0 }
                    color: "transparent"
                    opacity: 0
                    selectedTextColor: "transparent"
                    selectionColor: "transparent"
                    font.family: view.fontFamily
                    font.pixelSize: 14
                    enabled: view.ctl !== null && !view.ctl.authenticating && !view.ctl.unlocking
                    text: view.password
                    onTextEdited: if (view.ctl) view.ctl.password = text
                    onAccepted: if (view.ctl) view.ctl.submit()
                    // If the user starts typing on another display, move the single
                    // password field there so the dots are never invisible.
                    Keys.onPressed: if (view.ctl && !view.primary && view.surfaceScreen !== "")
                        view.ctl.primaryScreen = view.surfaceScreen
                    Keys.onEscapePressed: { if (view.ctl) view.ctl.password = ""; event.accepted = true }
                    onActiveFocusChanged: if (activeFocus) cursorVisible = false
                    Component.onCompleted: { forceActiveFocus(); cursorVisible = false }
                    Connections {
                        target: view.ctl
                        ignoreUnknownSignals: true
                        function onPasswordChanged() { if (view.ctl && pw.text !== view.ctl.password) pw.text = view.ctl.password }
                        function onLockedChanged() { if (view.ctl && view.ctl.locked && view.primary) pw.forceActiveFocus() }
                    }
                }
                Row {
                    anchors.centerIn: parent
                    spacing: 11
                    // the row stays centred: existing dots glide aside as a new one arrives
                    move: Transition {
                        enabled: Theme.animations
                        NumberAnimation { properties: "x"; duration: Theme.dur(220); easing.type: Easing.OutCubic }
                    }
                    // A ListModel that only grows or shrinks at the end, so typing adds one
                    // new dot instead of rebuilding (and re-animating) all of them.
                    ListModel { id: dotsModel }
                    Connections {
                        target: view
                        function onPasswordChanged() { view.syncDots() }
                    }
                    Component.onCompleted: view.syncDots()
                    Repeater {
                        model: dotsModel
                        // Each dot pops in: it rises, scales up past full size and settles.
                        // While the password is checked the dots ripple; when it is accepted
                        // they flash the accent before the lock lifts away.
                        delegate: Rectangle {
                            id: dot
                            required property int index
                            width: 11; height: 11; radius: 5.5
                            color: Qt.tint("#f0f3f7", Qt.alpha(Theme.accent, view.flash))
                            property real pop: Theme.animations ? 0 : 1
                            property real pulse: 1
                            opacity: Math.min(1, pop * 1.6) * pulse
                            scale: pop * (1 + 0.35 * view.flash)
                            transform: Translate { y: 10 * (1 - Math.min(1, dot.pop)) }
                            NumberAnimation on pop {
                                running: Theme.animations
                                from: 0; to: 1
                                duration: Theme.dur(380)
                                easing.type: Easing.OutBack; easing.overshoot: 2.6
                            }
                            SequentialAnimation on pulse {
                                running: view.authenticating
                                loops: Animation.Infinite
                                PauseAnimation { duration: Theme.dur(70) * dot.index }
                                NumberAnimation { to: 0.35; duration: Theme.dur(260); easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1; duration: Theme.dur(260); easing.type: Easing.InOutSine }
                                onStopped: dot.pulse = 1
                            }
                        }
                    }
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                visible: view.ctl !== null && view.message !== "" && view.primary
                text: view.message
                color: "#ffc3bd"
                font.family: view.fontFamily
                font.pixelSize: 13
            }
        }
    }

    // Iris: the scene is revealed through a growing circle while the lock opens.
    Item {
        id: irisMask
        anchors.fill: parent
        layer.enabled: true
        visible: false
        Rectangle {
            anchors.centerIn: parent
            width: view.irisDiameter * view.iris
            height: width
            radius: width / 2
            color: "black"
        }
    }
    MultiEffect {
        anchors.fill: parent
        source: scene
        visible: view.iris < 1
        maskEnabled: true
        maskSource: irisMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 0.2
    }
    Rectangle {   // glowing ring that rides the iris edge and fades as it opens
        anchors.centerIn: parent
        visible: view.iris > 0 && view.iris < 1
        width: view.irisDiameter * view.iris
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 2 + 6 * (1 - view.iris)
        border.color: Qt.alpha(Theme.accent, 0.85 * (1 - view.iris))
    }
}
