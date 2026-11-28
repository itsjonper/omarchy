import QtQuick
import QtTest
import Quickshell
import Quickshell.Io

// Drives the real Emojis picker through QtTest wheel and pointer events to
// guard wheel scroll distance and PointerMoveGate filtering after keyboard and
// scroll mutations.
ShellRoot {
  id: root

  readonly property string resultPath: Quickshell.env("OMARCHY_QML_TEST_RESULT")
  readonly property string rootPath: Quickshell.env("OMARCHY_PATH")
  property var failures: []
  property var picker: null
  property var gridView: null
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

  TestCase {
    id: tc
    name: "emojis-scroll"
    when: false
  }

  FileView {
    id: result
    path: root.resultPath
  }

  Component.onCompleted: {
    steps = [
      [function() {
        var component = Qt.createComponent("file://" + root.rootPath + "/shell/plugins/emojis/Emojis.qml")
        if (component.status !== Component.Ready) {
          root.check(false, "Emojis.qml loads: " + component.errorString())
          return
        }
        root.picker = component.createObject(root, { omarchyPath: root.rootPath })
        root.picker.open("{}")
      }, 700],
      [function() {
        root.gridView = root.findItem(root.picker, function(item) { return typeof item.itemAtIndex === "function" })
        root.check(!!root.gridView, "Emojis exposes its GridView")
        root.check(root.picker.filteredEmojis.length > 50, "Emojis loaded entries: " + root.picker.filteredEmojis.length)
        if (!root.gridView || root.picker.filteredEmojis.length <= 50) return

        var grid = root.gridView
        var cell2 = grid.itemAtIndex(2)
        root.check(!!cell2, "GridView lays out emoji cells")
        if (!cell2) return

        var px = Math.round(cell2.width / 2)
        var py = Math.round(cell2.height / 2)

        // Deliberate pointer movement selects the hovered cell.
        tc.mouseMove(cell2, px, py)
        tc.mouseMove(cell2, px + 6, py)
        root.check(root.picker.selectedIndex === 2, "deliberate pointer motion selects hovered cell: " + root.picker.selectedIndex)

        // Keyboard navigation resets PointerMoveGate so the first hover sample
        // under a stationary pointer (or sub-threshold jitter) does not steal
        // selection back; moving past the threshold selects the cell again.
        root.picker.select(1)
        root.check(root.picker.selectedIndex === 3, "keyboard select moves to index 3: " + root.picker.selectedIndex)
        tc.mouseMove(cell2, px + 7, py)
        root.check(root.picker.selectedIndex === 3, "first hover sample after keyboard move keeps index 3: " + root.picker.selectedIndex)
        tc.mouseMove(cell2, px + 14, py)
        root.check(root.picker.selectedIndex === 2, "deliberate motion after keyboard move selects cell 2: " + root.picker.selectedIndex)

        // Wheel scrolling advances by 3 rows per notch and resets the pointer
        // gate so a cell sliding under the stationary pointer does not steal
        // selection.
        var startY = grid.contentY
        var expectedStep = root.picker.cellHeight * 3
        tc.mouseWheel(grid, Math.round(grid.width / 2), Math.round(grid.height / 2), 0, -120)
        root.check(Math.abs((grid.contentY - startY) - expectedStep) <= 1, "one wheel notch scrolls down by 3 rows: got " + (grid.contentY - startY) + " expected " + expectedStep)
        var scrolledCell = grid.itemAt(grid.width / 2, grid.contentY + grid.height / 2)
        root.check(!!scrolledCell, "scrolled grid has a cell under center")
        if (scrolledCell) tc.mouseMove(scrolledCell, Math.round(scrolledCell.width / 2), Math.round(scrolledCell.height / 2))
        root.check(root.picker.selectedIndex === 2, "wheel scroll does not let stationary pointer steal selection: " + root.picker.selectedIndex)

        // Scrolling back up clamps cleanly to originY.
        tc.mouseWheel(grid, Math.round(grid.width / 2), Math.round(grid.height / 2), 0, 240)
        root.check(Math.abs(grid.contentY - grid.originY) <= 1, "wheel up clamps to originY: " + grid.contentY + " vs " + grid.originY)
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
