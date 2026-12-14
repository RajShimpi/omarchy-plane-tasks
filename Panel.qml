import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Plane Tasks: open work items assigned to you. scripts/plane-tasks talks to
// the Plane API and writes ~/.cache/omarchy/plane-tasks.json; this panel shows
// that cache and refreshes it when it is older than refreshMinutes. Every bar
// shares the one cache and the helper runs one refresh at a time, so a second
// monitor doesn't double the API calls. The cache is never read here directly:
// "plane-tasks cached" prints it checked and bounded in size, and only when it
// was fetched with the current settings (API address, workspace, key, account).
// The panel shows what that command last gave and nothing else: when it gives
// no list, the items, the counts and the badge are cleared.
Panel {
  id: root
  moduleName: "rajshimpi.plane-tasks"
  ipcTarget: "rajshimpi.plane-tasks"
  manageIpc: true

  readonly property string cachePath: Quickshell.env("HOME") + "/.cache/omarchy/plane-tasks.json"
  readonly property string settingsPath: Quickshell.env("HOME") + "/.config/omarchy/plane-tasks.json"
  readonly property string helper: decodeURIComponent(Qt.resolvedUrl("scripts/plane-tasks").toString().replace(/^file:\/\//, ""))
  // Minutes between refreshes while the panel is closed. 0 turns those off:
  // Plane is then only asked when the panel is opened or refresh is pressed.
  readonly property int refreshMinutes: {
    var v = setting("refreshMinutes", 5)
    var n = typeof v === "number" ? v : parseFloat(v)
    return n > 0 ? Math.min(1440, Math.max(1, Math.round(n))) : n === 0 ? 0 : 5
  }
  readonly property int staleSec: Math.max(1, refreshMinutes) * 60
  // The helper prints a list of at most 2 MiB and 2000 items; more is not parsed.
  readonly property int maxListBytes: 2 * 1024 * 1024
  readonly property int maxTasks: 2000
  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property string font: root.bar ? root.bar.fontFamily : Style.font.family

  property var plane: ({ me: "", webUrl: "", fetchedAt: 0, warning: "", tasks: [], states: {} })
  property string error: ""
  property string moveError: ""
  property string filter: "started"
  property int limit: 50
  property string busyTask: ""
  property int nowSec: Math.floor(Date.now() / 1000)
  property int lastTrySec: 0
  property bool refreshQueued: false
  property bool showQueued: false

  readonly property var tasks: plane.tasks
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

  // force: the refresh button, r, or after a move. Otherwise Plane is only
  // asked when the list is stale, and no sooner after the last try (which may
  // have failed) than a refresh is due anyway.
  function refresh(force) {
    if (listProc.running) {
      // The answer on its way may predate what was just changed: ask again after it.
      if (force) refreshQueued = true
      return
    }
    var now = Math.floor(Date.now() / 1000)
    if (!force && ((plane.fetchedAt > 0 && now >= plane.fetchedAt && now - plane.fetchedAt < staleSec)
                   || (now >= lastTrySec && now - lastTrySec < staleSec))) return
    lastTrySec = now
    refreshQueued = false
    // An automatic refresh takes the list another bar fetched a moment ago.
    listProc.command = [helper, "list", "--quiet"].concat(force ? [] : ["--max-age", String(staleSec)])
    listProc.running = true
  }

  // Asks the helper for the cached list. A change that comes while it runs is read after it.
  function loadCache() {
    if (showProc.running) { showQueued = true; return }
    showQueued = false
    showProc.running = true
  }

  // Nothing of an earlier list stays: not the items, the counts, the badge or the name.
  function clearList() {
    plane = { me: "", webUrl: "", fetchedAt: 0, warning: "", tasks: [], states: {} }
  }

  function str(v, max) { return typeof v === "string" ? v.slice(0, max) : "" }

  // Takes the helper's list. It is bounded there; the size, the number of
  // items and the length of every string are checked again before anything
  // is kept, so nothing oversized is parsed, held or drawn. True when taken.
  function adopt(text) {
    if (typeof text !== "string" || text.length > maxListBytes) return false
    var d = null
    try { d = JSON.parse(text) } catch (e) { return false }
    if (!d || typeof d !== "object" || !Array.isArray(d.tasks)) return false
    var tasks = [], states = ({})
    var all = d.states && typeof d.states === "object" ? d.states : ({})
    for (var i = 0; i < d.tasks.length && i < 2 * maxTasks && tasks.length < maxTasks; i++) {
      var t = d.tasks[i]
      var st = t && typeof t === "object" ? t.state : null
      if (!st || typeof st !== "object" || groupOrder.indexOf(st.group) < 0) continue
      var project = str(t.project, 64)
      tasks.push({ id: str(t.id, 64), key: str(t.key, 64), name: str(t.name, 300), priority: str(t.priority, 16),
                   project: project, due: /^\d{4}-\d\d-\d\d$/.test(t.due) ? t.due : "", url: str(t.url, 2048),
                   state: { name: str(st.name, 60), group: st.group } })
      // Only the states of projects that have an item are kept, 100 each.
      if (Array.isArray(states[project]) || !Array.isArray(all[project])) continue
      states[project] = all[project].slice(0, 100).filter(function(s) {
        return s && typeof s === "object" && typeof s.id === "string" && typeof s.group === "string"
      }).map(function(s) { return { id: s.id.slice(0, 64), group: s.group.slice(0, 24) } })
    }
    plane = { me: str(d.me, 40), webUrl: str(d.webUrl, 2048), fetchedAt: Number(d.fetchedAt) || 0, warning: str(d.warning, 450),
              tasks: tasks, states: states }
    nowSec = Math.floor(Date.now() / 1000)
    return true
  }

  function stateIn(task, group) {
    var list = plane.states[task.project]
    if (!Array.isArray(list)) return null
    return list.filter(function(s) { return s.group === group })[0] || null
  }

  function move(task, group) {
    var st = stateIn(task, group)
    if (!st || setProc.running) return
    busyTask = task.id
    moveError = ""
    setProc.command = [helper, "set-state", task.project, task.id, st.id]
    setProc.running = true
  }

  // Only an http(s) address under the Plane web address from the settings is opened.
  function openTask(t) {
    var base = plane.webUrl.replace(/\/+$/, "") + "/"
    if (!/^https?:\/\/\S+$/i.test(t.url) || t.url.indexOf(base) !== 0) return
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

  onOpenedChanged: {
    if (opened) { nowSec = Math.floor(Date.now() / 1000); loadCache(); refresh(false) }
    else moveError = ""
  }
  onFilterChanged: { limit = 50; list.contentY = 0 }

  // Only says when the cache changed (this bar, another bar or the command
  // line refreshed it). The file's content is never loaded here.
  FileView {
    path: root.cachePath
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: root.loadCache()
  }

  // Only says when the settings file changed. Its content is never loaded
  // here: the helper is asked again, and gives no list when the cached one was
  // fetched with other settings (another key, account, address or workspace).
  FileView {
    path: root.settingsPath
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: { root.lastTrySec = 0; root.loadCache() }
  }

  Process {
    id: showProc
    command: [root.helper, "cached"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var before = root.plane.fetchedAt
        if (root.adopt(text)) {
          // A newer list means a refresh worked since, here or on another bar.
          if (root.plane.fetchedAt > before) root.error = ""
          return
        }
        // No list for the current settings: none yet, or the cached one belongs
        // to other settings or another account. What was on show is dropped,
        // also when the refresh that follows fails. Then one is fetched, unless
        // the panel is closed and refreshing while closed is turned off.
        root.clearList()
        if (root.opened || root.refreshMinutes > 0) root.refresh(false)
      }
    }
    onRunningChanged: if (!running && root.showQueued) Qt.callLater(root.loadCache)
  }

  Process {
    id: listProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        // --quiet: only {"ok": true} or {"error": "..."} comes back. The list
        // itself is always read from the cache, which the helper writes in
        // the order it asked Plane, so an older answer can't replace a newer one.
        var failure = "Plane helper returned no data"
        try {
          var d = text.length <= 4096 ? JSON.parse(text) : null
          if (d && typeof d === "object") failure = d.ok === true ? "" : typeof d.error === "string" ? d.error : failure
        } catch (e) {}
        root.error = failure.slice(0, 300)
        // Also after a failure: the list on show is kept only if the helper
        // still gives it for the current settings.
        root.loadCache()
      }
    }
    onRunningChanged: if (!running && root.refreshQueued) Qt.callLater(root.refresh, true)
  }

  Process {
    id: setProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        // Anything but {"ok": true} is a failed move, and stays on show while
        // the list is fetched again to tell what state the item is in now.
        var failure = "Plane helper returned no data; the item may not have moved"
        try {
          var d = text.length <= 4096 ? JSON.parse(text) : null
          if (d && typeof d === "object") failure = d.ok === true ? "" : typeof d.error === "string" ? d.error : failure
        } catch (e) {}
        root.moveError = failure.slice(0, 300)
      }
    }
    onRunningChanged: if (!running) { root.busyTask = ""; root.refresh(true) }
  }

  // Shows the cached list at shell start, without calling Plane. Like every
  // run of the helper, this also tightens the file permissions.
  Component.onCompleted: loadCache()

  // Keeps the "n min ago" label current, and refreshes a stale list while the
  // panel is closed unless that is turned off (refreshMinutes: 0).
  Timer {
    interval: 60000
    repeat: true
    running: root.opened || root.refreshMinutes > 0
    onTriggered: {
      root.nowSec = Math.floor(Date.now() / 1000)
      if (root.refreshMinutes > 0) root.refresh(false)
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰄲"
    tooltipText: root.activeCount + " active Plane task" + (root.activeCount === 1 ? "" : "s")
      + (root.error !== "" ? " (last refresh failed)" : "")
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

        // A failed move, a failed refresh (the list below is then the last
        // one that worked, with its age in the header), or a note that the
        // list is incomplete.
        Text {
          textFormat: Text.PlainText
          visible: text !== ""
          width: parent.width
          wrapMode: Text.Wrap
          maximumLineCount: 4
          elide: Text.ElideRight
          text: [root.moveError, root.error, root.error === "" ? root.plane.warning : ""]
            .filter(function(x) { return x }).join("\n").slice(0, 800)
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
