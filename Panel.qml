import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Plane Tasks: open work items assigned to you. scripts/plane-tasks talks to
// the Plane API and writes ~/.cache/omarchy/plane-tasks.json; this panel shows
// that cache and refreshes it when it is older than refreshMinutes (every bar
// shares the one cache, so a second monitor doesn't double the API calls).
Panel {
  id: root
  moduleName: "techspawn.plane-tasks"
  ipcTarget: "techspawn.plane-tasks"
  manageIpc: true

  readonly property string cachePath: Quickshell.env("HOME") + "/.cache/omarchy/plane-tasks.json"
  readonly property string helper: Qt.resolvedUrl("scripts/plane-tasks").toString().replace(/^file:\/\//, "")
  readonly property int refreshMinutes: Math.max(1, Number(setting("refreshMinutes", 5)) || 5)
  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property string font: root.bar ? root.bar.fontFamily : Style.font.family

  property var plane: ({ tasks: [], states: {} })
  property string error: ""
  property string filter: "started"
  property int limit: 50
  property string busyTask: ""
  property int nowSec: Math.floor(Date.now() / 1000)

  readonly property var tasks: plane.tasks || []
  // Plane's state groups, in the order the tabs and the "All" view use.
  readonly property var groupOrder: ["started", "unstarted", "backlog", "completed", "cancelled"]
  readonly property var groupLabels: ({ started: "In Progress", unstarted: "Todo", backlog: "Backlog", completed: "Done", cancelled: "Cancelled" })
  readonly property var counts: {
    var c = { started: 0, unstarted: 0, backlog: 0, completed: 0, cancelled: 0 }
    tasks.forEach(function(t) { if (c[t.state.group] !== undefined) c[t.state.group]++ })
    return c
  }
  readonly property int activeCount: counts.started + counts.unstarted
  readonly property var matching: filter === "all" ? tasks : tasks.filter(function(t) { return t.state.group === filter })
  readonly property var shown: matching.slice(0, limit)
  readonly property int ageMin: plane.fetchedAt ? Math.floor((nowSec - plane.fetchedAt) / 60) : -1

  function refresh(force) {
    if (listProc.running) return
    if (!force && ageMin >= 0 && ageMin < refreshMinutes) return
    listProc.running = true
  }

  function stateIn(task, group) {
    var list = (plane.states || {})[task.project] || []
    return list.filter(function(s) { return s.group === group })[0] || null
  }

  function move(task, group) {
    var st = stateIn(task, group)
    if (!st || setProc.running) return
    busyTask = task.id
    setProc.command = [helper, "set-state", task.project, task.id, st.id]
    setProc.running = true
  }

  function openTask(t) {
    if (!/^https?:\/\//i.test(t.url || "")) return
    Quickshell.execDetached(["xdg-open", t.url])
    close()
  }

  function dueLabel(d) {
    if (!d) return ""
    var due = new Date(d + "T23:59:59")
    var days = Math.floor((due - new Date()) / 86400000)
    if (days < 0) return "overdue " + (-days) + "d"
    if (days === 0) return "due today"
    if (days === 1) return "due tomorrow"
    return "due " + d.slice(5)
  }

  function priorityColor(p) {
    return p === "urgent" ? "#e5484d" : p === "high" ? "#f76b15" : p === "medium" ? "#ffc53d" : p === "low" ? "#3e9bff" : Qt.darker(root.fg, 1.8)
  }

  onOpenedChanged: if (opened) { nowSec = Math.floor(Date.now() / 1000); refresh(false) }
  onFilterChanged: { limit = 50; list.contentY = 0 }

  FileView {
    path: root.cachePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.plane = JSON.parse(text()); root.nowSec = Math.floor(Date.now() / 1000) } catch (e) {}
    }
    onLoadFailed: root.refresh(true)
  }

  Process {
    id: listProc
    command: [root.helper, "list"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          root.error = d.error || ""
        } catch (e) { root.error = "Plane helper returned no data" }
      }
    }
  }

  Process {
    id: setProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { var d = JSON.parse(text); root.error = d.error || "" } catch (e) {}
      }
    }
    onExited: { root.busyTask = ""; root.refresh(true) }
  }

  // Tightens file permissions at shell start, without calling Plane.
  Component.onCompleted: Quickshell.execDetached([root.helper, "secure"])

  Timer {
    interval: 60000
    repeat: true
    running: true
    onTriggered: { root.nowSec = Math.floor(Date.now() / 1000); root.refresh(false) }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰄲"
    tooltipText: root.activeCount + " active Plane task" + (root.activeCount === 1 ? "" : "s")
    onPressed: function(b) { root.toggle() }

    // Count of active (non-backlog) items, as a small badge on the icon.
    Rectangle {
      visible: root.activeCount > 0
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.rightMargin: -2
      anchors.topMargin: 0
      width: Math.max(height, badge.implicitWidth + 3)
      height: badge.implicitHeight
      radius: height / 2
      color: Commons.Color.accent
      Text {
        textFormat: Text.PlainText
        id: badge
        anchors.centerIn: parent
        text: root.activeCount > 9 ? "9+" : String(root.activeCount)
        color: root.bar ? root.bar.background : Commons.Color.background
        font.family: root.font
        font.pixelSize: Math.max(7, Math.round(Style.font.caption * 0.7))
        font.bold: true
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(560))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) { if (t === "r") root.refresh(true) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(12)

        Item {
          width: parent.width
          implicitHeight: hero.implicitHeight

          Row {
            id: hero
            spacing: Style.space(14)
            Text {
              textFormat: Text.PlainText
              text: "󰄬"
              color: root.fg
              font.family: root.font
              font.pixelSize: Style.font.display
              anchors.verticalCenter: parent.verticalCenter
            }
            Column {
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)
              Text {
                textFormat: Text.PlainText
                text: "Plane Tasks"
                color: root.fg
                font.family: root.font
                font.pixelSize: Style.font.title
                font.bold: true
              }
              Text {
                textFormat: Text.PlainText
                text: ((root.plane.me ? root.plane.me + " · " : "") + root.activeCount + " active · " + root.tasks.length + " total"
                  + (listProc.running ? " · refreshing…" : root.ageMin >= 0 ? " · " + (root.ageMin === 0 ? "just now" : root.ageMin + " min ago") : "")).toUpperCase()
                color: Qt.darker(root.fg, 1.4)
                font.family: root.font
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.2
              }
            }
          }

          Button {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: "󰑓"
            tooltipText: "Refresh (r)"
            foreground: root.fg
            fontFamily: root.font
            enabled: !listProc.running
            opacity: enabled ? 1 : 0.4
            onClicked: root.refresh(true)
          }
        }

        ButtonGroup {
          width: parent.width
          focusable: false
          foreground: root.fg
          fontFamily: root.font
          fontSize: Style.font.bodySmall
          value: root.filter
          options: root.groupOrder.map(function(g) {
            return { value: g, label: root.groupLabels[g] + " " + root.counts[g] }
          }).concat([{ value: "all", label: "All " + root.tasks.length }])
          onChanged: function(v) { root.filter = v }
        }

        Text {
          textFormat: Text.PlainText
          visible: root.error !== ""
          width: parent.width
          wrapMode: Text.Wrap
          text: root.error
          color: Commons.Color.accent
          font.family: root.font
          font.pixelSize: Style.font.bodySmall
        }

        Flickable {
          id: list
          width: parent.width
          height: Math.min(listCol.implicitHeight, Style.space(440))
          contentHeight: listCol.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          Column {
            id: listCol
            width: list.width
            spacing: Style.space(4)

            Repeater {
              model: root.shown

              delegate: Column {
                id: rowWrap
                required property var modelData
                required property int index
                width: listCol.width
                spacing: Style.space(4)

                PanelSectionHeader {
                  visible: root.filter === "all" && (rowWrap.index === 0 || root.shown[rowWrap.index - 1].state.group !== rowWrap.modelData.state.group)
                  topPadding: rowWrap.index === 0 ? 0 : Style.space(8)
                  text: (root.groupLabels[rowWrap.modelData.state.group] + " · " + root.counts[rowWrap.modelData.state.group]).toUpperCase()
                  foreground: root.fg
                  fontFamily: root.font
                }

              Rectangle {
                id: row
                readonly property var modelData: rowWrap.modelData
                readonly property bool busy: root.busyTask === modelData.id
                readonly property bool finished: modelData.state.group === "completed" || modelData.state.group === "cancelled"
                width: listCol.width
                implicitHeight: rowCol.implicitHeight + Style.space(14)
                radius: Style.cornerRadius
                color: rowArea.containsMouse ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.04)
                opacity: busy ? 0.5 : 1

                MouseArea {
                  id: rowArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.openTask(row.modelData)
                }

                Rectangle {
                  id: prio
                  width: 3
                  anchors.left: parent.left
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  anchors.margins: Style.space(6)
                  radius: 2
                  color: root.priorityColor(row.modelData.priority)
                }

                Column {
                  id: rowCol
                  anchors.left: prio.right
                  anchors.leftMargin: Style.space(10)
                  anchors.right: actions.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: row.modelData.name
                    color: root.fg
                    font.family: root.font
                    font.pixelSize: Style.font.bodySmall
                    font.bold: row.modelData.state.group === "started"
                    font.strikeout: row.modelData.state.group === "cancelled"
                    opacity: row.finished ? 0.7 : 1
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                  }
                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: [row.modelData.key, row.modelData.state.name, row.modelData.priority !== "none" ? row.modelData.priority : "", root.dueLabel(row.modelData.due)]
                      .filter(function(x) { return x }).join("  ·  ")
                    color: row.modelData.due && root.dueLabel(row.modelData.due).indexOf("overdue") === 0 ? "#e5484d" : Qt.darker(root.fg, 1.6)
                    font.family: root.font
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }

                Row {
                  id: actions
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(6)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(4)

                  Button {
                    visible: row.finished
                    iconText: "󰑐"
                    tooltipText: "Reopen (move to Todo)"
                    foreground: root.fg
                    fontFamily: root.font
                    bordered: true
                    enabled: !row.busy
                    onClicked: root.move(row.modelData, "unstarted")
                  }
                  Button {
                    visible: !row.finished && row.modelData.state.group !== "started"
                    iconText: "󰐊"
                    tooltipText: "Move to In Progress"
                    foreground: root.fg
                    fontFamily: root.font
                    bordered: true
                    enabled: !row.busy
                    onClicked: root.move(row.modelData, "started")
                  }
                  Button {
                    visible: !row.finished
                    iconText: "󰄬"
                    tooltipText: "Mark done"
                    foreground: root.fg
                    fontFamily: root.font
                    bordered: true
                    enabled: !row.busy
                    onClicked: root.move(row.modelData, "completed")
                  }
                }
              }
              }
            }

            Button {
              visible: root.matching.length > root.shown.length
              width: listCol.width
              text: "Show more (" + (root.matching.length - root.shown.length) + " left)"
              fontSize: Style.font.bodySmall
              foreground: root.fg
              fontFamily: root.font
              bordered: true
              onClicked: root.limit += 50
            }

            Text {
              textFormat: Text.PlainText
              visible: root.shown.length === 0 && root.error === ""
              width: parent.width
              topPadding: Style.space(10)
              horizontalAlignment: Text.AlignHCenter
              text: listProc.running && root.tasks.length === 0 ? "Loading from Plane…" : "Nothing here 🎉"
              color: Qt.darker(root.fg, 1.5)
              font.family: root.font
              font.pixelSize: Style.font.bodySmall
            }
          }
        }
      }
    }
  }
}
