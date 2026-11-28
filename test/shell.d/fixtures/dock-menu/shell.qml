import QtQuick
import QtTest
import Quickshell
import Quickshell.Io

// Drives the real AppGrid context menu through QtTest pointer events to guard
// against clicks dismissing a menu also launching the app underneath, or
// leaving selection stale across menu opens and dismissals.
ShellRoot {
  id: root

  readonly property string resultPath: Quickshell.env("OMARCHY_QML_TEST_RESULT")
  readonly property string rootPath: Quickshell.env("OMARCHY_PATH")
  property var failures: []
  property var launched: []
  property var appGrid: null
  property var gridView: null
  property var menuBox: null
  property var steps: []
  property int step: 0

  function check(condition, message) {
    if (!condition) failures = failures.concat([String(message)])
  }

  function findItem(item, predicate) {
    if (!item) return null
    if (predicate(item)) return item
    var list = item.children || []
    for (var i = 0; i < list.length; i++) {
      var found = findItem(list[i], predicate)
      if (found) return found
    }
    var data = item.data || []
    for (var j = 0; j < data.length; j++) {
      if (data[j] === item) continue
      var nested = data[j] && data[j].contentItem ? findItem(data[j].contentItem, predicate) : findItem(data[j], predicate)
      if (nested) return nested
    }
    return null
  }

  QtObject {
    id: fakeLibrary

    signal appsChanged()
    signal removalNeedsTerminal()

    readonly property var entries: [
      { id: "alpha", name: "Alpha", icon: "" },
      { id: "beta", name: "Beta", icon: "" },
      { id: "gamma", name: "Gamma", icon: "" },
      { id: "delta", name: "Delta", icon: "" }
    ]

    function refreshIcons() {}
    function refreshVersions() {}
    function sortedEntries(filterText) {
      return entries.map(function(entry) { return { entry: entry } })
    }
    function iconSource(icon) { return "" }
    function entryName(entry) { return entry ? entry.name : "" }
    function version(entry) { return "" }
    function launch(id, name) { root.launched = root.launched.concat([String(id)]) }
    function remove(id, name) {}
  }

  TestCase {
    id: tc
    name: "dock-menu"
    when: false
  }

  FileView {
    id: result
    path: root.resultPath
  }

  Component.onCompleted: {
    steps = [
      [function() {
        var component = Qt.createComponent("file://" + root.rootPath + "/shell/plugins/dock/AppGrid.qml")
        if (component.status !== Component.Ready) {
          root.check(false, "AppGrid.qml loads: " + component.errorString())
          return
        }
        root.appGrid = component.createObject(root, { appLibrary: fakeLibrary })
        root.appGrid.open()
      }, 600],
      [function() {
        root.gridView = root.findItem(root.appGrid, function(item) { return typeof item.itemAtIndex === "function" })
        root.menuBox = root.findItem(root.appGrid, function(item) { return item.entry !== undefined && item.pinned !== undefined })
        root.check(!!root.gridView, "AppGrid exposes its GridView")
        root.check(!!root.menuBox, "AppGrid exposes its context menu")
        if (!root.gridView || !root.menuBox) return

        var cell0 = root.gridView.itemAtIndex(0)
        var cell3 = root.gridView.itemAtIndex(3)
        root.check(!!cell0 && !!cell3, "AppGrid lays out its app cells")
        if (!cell0 || !cell3) return

        // Right-click tile 0 to open its context menu.
        tc.mouseClick(cell0, 10, 10, Qt.RightButton)
        root.check(root.appGrid.menuEntry && root.appGrid.menuEntry.id === "alpha", "right-clicking alpha opens its menu")
        root.check(root.appGrid.selectedIndex === 0, "right-clicking alpha keeps it selected")
        root.check(root.menuBox.visible, "context menu is visible")

        // Moving over another tile while the menu is open does not steal selection.
        tc.mouseMove(cell3, cell3.width / 2, cell3.height / 2)
        root.check(root.appGrid.selectedIndex === 0, "hovering delta while menu is open keeps alpha selected")

        // Left-clicking another tile dismisses the menu without launching it,
        // and updates selection to the clicked tile.
        tc.mouseClick(cell3, cell3.width / 2, cell3.height / 2, Qt.LeftButton)
        root.check(root.appGrid.menuEntry === null, "left-clicking delta dismisses the open menu")
        root.check(root.launched.length === 0, "dismissing click does not launch delta: " + JSON.stringify(root.launched))
        root.check(root.appGrid.selectedIndex === 3, "dismissing click selects delta under the pointer")

        // Right-clicking another tile while a menu is open switches both menu and selection.
        tc.mouseClick(cell0, 10, 10, Qt.RightButton)
        root.check(root.appGrid.menuEntry && root.appGrid.menuEntry.id === "alpha" && root.appGrid.selectedIndex === 0, "reopening menu on alpha selects alpha")
        tc.mouseClick(cell3, cell3.width / 2, cell3.height / 2, Qt.RightButton)
        root.check(root.appGrid.menuEntry && root.appGrid.menuEntry.id === "delta", "right-clicking delta switches menu to delta")
        root.check(root.appGrid.selectedIndex === 3, "right-clicking delta moves selection to delta")

        // Clicking menu padding is swallowed and neither dismisses nor launches.
        tc.mouseClick(root.menuBox, 2, 2, Qt.LeftButton)
        root.check(root.appGrid.menuEntry && root.appGrid.menuEntry.id === "delta", "clicking menu padding keeps the menu open")
        root.check(root.launched.length === 0, "clicking menu padding does not launch any app")

        // Dismiss then click normally to confirm launching still works.
        tc.mouseClick(cell0, 10, 10, Qt.LeftButton)
        root.check(root.appGrid.menuEntry === null && root.launched.length === 0, "second dismiss click closes menu without launching")
        tc.mouseClick(cell3, cell3.width / 2, cell3.height / 2, Qt.LeftButton)
        root.check(JSON.stringify(root.launched) === JSON.stringify(["delta"]), "clicking delta with no menu open launches delta: " + JSON.stringify(root.launched))
      }, 100]
    ]
    stepper.start()
  }

  Timer {
    id: stepper
    interval: 10
    onTriggered: {
      if (root.step >= root.steps.length) {
        result.setText(JSON.stringify({ ok: root.failures.length === 0, failures: root.failures }))
        quitter.start()
        return
      }
      var current = root.steps[root.step++]
      try {
        current[0]()
      } catch (e) {
        root.check(false, "step " + root.step + " threw: " + e)
      }
      interval = current[1]
      restart()
    }
  }

  Timer {
    id: quitter
    interval: 50
    onTriggered: Qt.quit()
  }
}
