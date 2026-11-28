import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons

// Fullscreen shutdown/reboot cover: fades straight from the desktop into the
// exact Omarchy logo screen Plymouth renders (default/plymouth/shutdown.png),
// matching Plymouth's device-scale and integer-scale geometry so the handoff
// from Hyprland to Plymouth has no black gap or icon jump.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property bool active: false
  property real coverOpacity: 0

  readonly property string imageUrl: omarchyPath ? Util.fileUrl(omarchyPath + "/default/plymouth/shutdown.png") : ""

  // Mirror Plymouth's ply_guess_device_scale / get_device_scale (libply) so the
  // icon renders at the exact physical pixel size Plymouth chooses on this panel.
  function plymouthDeviceScale(width, height, mmWidth, mmHeight) {
    if (!(width > 0) || !(height > 0) || !(mmWidth > 0) || !(mmHeight > 0)) return 1
    if ((mmWidth === 160 && (mmHeight === 90 || mmHeight === 100)) ||
        (mmWidth === 16 && (mmHeight === 9 || mmHeight === 10))) {
      return 1
    }

    var dpiX = Math.floor((254 * width) / (10 * mmWidth + 10))
    var dpiY = Math.floor((254 * height) / (10 * mmHeight + 10))
    if (dpiX <= 96 || dpiY <= 96) {
      var big = Math.max(width, height)
      var small = Math.min(width, height)
      if (big / small === 1.5) return (big > 1799 && small > 1199) ? 2 : 1
      return (big > 2879 && small > 1619) ? 2 : 1
    }

    var diagInches = Math.sqrt(mmWidth * mmWidth + mmHeight * mmHeight) / 25.4
    var dpi = Math.sqrt(width * width + height * height) / diagInches
    return (dpi / (diagInches < 20.0 ? 135.0 : 110.0)) > 1.625 ? 2 : 1
  }

  // Mirror default/plymouth/omarchy.script: native size unless the window is
  // larger than shutdown.png, in which case scale up by the smallest whole factor.
  function imageUnitFor(monitor, screen, imgW, imgH) {
    var info = monitor ? monitor.lastIpcObject : null
    var dpr = screen && screen.devicePixelRatio > 0 ? screen.devicePixelRatio : 1
    var physW = info && info.width > 0 ? info.width : Math.round((screen ? screen.width : 0) * dpr)
    var physH = info && info.height > 0 ? info.height : Math.round((screen ? screen.height : 0) * dpr)
    var hyprScale = monitor && monitor.scale > 0 ? monitor.scale : dpr
    var plyScale = plymouthDeviceScale(physW, physH, info ? (info.physicalWidth || 0) : 0, info ? (info.physicalHeight || 0) : 0)
    var scale = Math.max((physW / plyScale) / (imgW > 0 ? imgW : 3840), (physH / plyScale) / (imgH > 0 ? imgH : 2160))
    var imgScale = scale <= 1 ? 1 : Math.ceil(scale)
    return (imgScale * plyScale) / hyprScale
  }

  function show() {
    var duration = Style.duration(400)
    if (!active) {
      active = true
      safetyTimer.restart()
      if (duration > 0) {
        coverOpacity = 0
        fadeIn.restart()
      } else {
        fadeIn.stop()
        coverOpacity = 1
      }
    }
    return duration > 0 ? "fade" : "instant"
  }

  function hide() {
    safetyTimer.stop()
    fadeIn.stop()
    active = false
    coverOpacity = 0
  }

  NumberAnimation {
    id: fadeIn
    target: root
    property: "coverOpacity"
    from: 0
    to: 1
    duration: Style.duration(400)
    easing.type: Easing.OutCubic
  }

  // Never leave the desktop permanently covered if the exit request is aborted.
  Timer {
    id: safetyTimer
    interval: 15000
    onTriggered: root.hide()
  }

  Variants {
    model: root.active ? Quickshell.screens : []

    PanelWindow {
      id: panel
      required property var modelData
      readonly property real imageUnit: root.imageUnitFor(
        Hyprland.monitorFor(modelData),
        modelData,
        shutdownImage.implicitWidth,
        shutdownImage.implicitHeight
      )

      screen: modelData
      // Keep the window surface transparent and animate opacity on the inner
      // rectangle so mapping the window cannot flash black before the fade.
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
      WlrLayershell.namespace: "omarchy-shutdown"

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.BlankCursor
      }

      Component.onCompleted: {
        if ("cursorShape" in WlrLayershell) WlrLayershell.cursorShape = Qt.BlankCursor
      }

      Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: root.coverOpacity
        clip: true

        Image {
          id: shutdownImage
          anchors.centerIn: parent
          width: (implicitWidth > 0 ? implicitWidth : 3840) * panel.imageUnit
          height: (implicitHeight > 0 ? implicitHeight : 2160) * panel.imageUnit
          source: root.imageUrl
          smooth: false
        }
      }
    }
  }
}
