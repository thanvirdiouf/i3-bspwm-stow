//@ pragma UseQApplication
//@ pragma IconTheme Adwaita
//@ pragma ShellId spectre-dotfiles
//@ pragma Env XCURSOR_THEME = Bibata-Modern-Ice
//@ pragma Env XCURSOR_PATH = /usr/share/icons:/usr/local/share/icons
// SPDX-License-Identifier: GPL-3.0-or-later
// i3/bspwm X11 desktop bar. Run with: sh ~/.config/quickshell/control.sh bar
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Effects
import Quickshell.Widgets
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.X11
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
ShellRoot { id: root
    QtObject { id: desktopTheme; readonly property color background: "#f2282a36"; readonly property color surface: "#44475a"; readonly property color base: "#282a36"
        readonly property color inset: "#21222c"; readonly property int panelRadius: 20; readonly property color foreground: "#f8f8f2"
        readonly property color muted: "#8990ad"; readonly property color purple: "#bd93f9"; readonly property color border: "#694b8a"
        readonly property color cyan: "#8be9fd"; readonly property color green: "#50fa7b"; readonly property color yellow: "#f1fa8c"
        readonly property color red: "#ff5555"; readonly property string font: "JetBrainsMono Nerd Font"; readonly property int fontSize: 14
        readonly property int iconSize: 18; readonly property bool lightTrayIcons: true
        readonly property var lightTrayItemIds: ["blueman", "kde connect indicator", "nvidia-prime",
            "mintupdate.py", "networkmanager applet", "tray.py"]
        readonly property int barHeight: 28; readonly property int borderWidth: 2 }

    component Label: Text {
        color: desktopTheme.foreground; font.family: desktopTheme.font; font.pixelSize: desktopTheme.fontSize; textFormat: Text.PlainText; verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight }

    component Divider: Rectangle { Layout.alignment: Qt.AlignVCenter; implicitWidth: 1; implicitHeight: 12; color: desktopTheme.border; opacity: 0.7 }

    component BarButton: Rectangle { id: root; property string text: ""; property string hint: ""; property int hintTimeout: 6000; property color foreground: desktopTheme.foreground
        property bool active: false; property bool interactive: true; property int horizontalPadding: 8; readonly property bool hovered: mouse.containsMouse
        signal clicked(var mouse); signal scrolled(int direction); implicitWidth: label.implicitWidth + horizontalPadding * 2; implicitHeight: 28; radius: 7
        color: active ? desktopTheme.purple : hovered && interactive ? desktopTheme.surface : "transparent"
        Behavior on color { ColorAnimation { duration: 120 } }
        Label {
            id: label; anchors.centerIn: parent; width: Math.min(implicitWidth, Math.max(0, root.width - root.horizontalPadding * 2)); text: root.text
            color: root.active ? "#282a36" : root.foreground }
        MouseArea { id: mouse; anchors.fill: parent; hoverEnabled: true
            acceptedButtons: root.interactive ? Qt.LeftButton | Qt.RightButton | Qt.MiddleButton : Qt.NoButton
            cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: event => root.clicked(event)
            onWheel: event => {
                const delta = event.angleDelta.y || event.angleDelta.x; if (root.interactive && delta !== 0) root.scrolled(delta > 0 ? 1 : -1);
                event.accepted = root.interactive; }
        }
        Controls.ToolTip { id: tip; readonly property int shadowMargin: 10
            // A native popup keeps wheel events over the shallow dock.
            popupType: Controls.Popup.Window; y: root.height; padding: shadowMargin + 6; visible: mouse.containsMouse && root.hint.length > 0; delay: 600
            timeout: root.hintTimeout; text: root.hint; contentItem: Label { text: root.hint; elide: Text.ElideNone }
            background: Item { RectangularShadow { anchors.fill: bubble; radius: bubble.radius; blur: 8; offset: Qt.vector2d(0, 2); color: "#66000000" }
                Rectangle { id: bubble; anchors.fill: parent; anchors.margins: tip.shadowMargin; color: desktopTheme.base; radius: 7; border.color: desktopTheme.border }
    } } }

    component TrayIcon: Item { implicitWidth: desktopTheme.iconSize; implicitHeight: desktopTheme.iconSize; property alias source: icon.source; property string itemId: ""
        readonly property bool lighten: desktopTheme.lightTrayIcons &&
            ((desktopTheme.lightTrayItemIds || []).indexOf(itemId.toLowerCase()) !== -1 || String(source).includes("-symbolic"))
        IconImage { id: icon; anchors.fill: parent; implicitSize: desktopTheme.iconSize; visible: !parent.lighten }
        MultiEffect { anchors.fill: parent; source: icon; visible: parent.lighten; brightness: 0.60; saturation: -1.0; autoPaddingEnabled: false }
    }

    component Brightness: Scope { id: root; required property bool external; property int percentage: -1
        readonly property string helper: Quickshell.shellPath("control.sh"); property int pendingSteps: 0
        function refresh() { if (!readProcess.running && !writeProcess.running) readProcess.running = true; }
        function adjust(direction) { pendingSteps += direction; applyPending(); }
        function applyPending() {
            if (writeProcess.running || readProcess.running || pendingSteps === 0) return; const direction = pendingSteps > 0 ? 1 : -1;
            pendingSteps -= direction;
            writeProcess.command = external ? ["bash", helper, "brightness", direction > 0 ? "up" : "down"] : ["brightnessctl", "--class=backlight", "--min-value=1", "set", direction > 0 ? "+5%" : "5%-"];
            writeProcess.running = true; }
        Process {
            id: readProcess; command: root.external ? ["bash", root.helper, "brightness"] : ["brightnessctl", "--class=backlight", "--machine-readable"]; running: true
            stdout: StdioCollector {
                onStreamFinished: { const value = root.external ? text.trim() : (text.trim().split(",")[3] || "").replace("%", "");
                    root.percentage = /^\d+$/.test(value) ? Math.min(100, Number(value)) : -1; }
            } stderr: StdioCollector {} onExited: exitCode => { if (exitCode !== 0) root.percentage = -1; root.applyPending(); }
        }
        Process { id: writeProcess; stdout: StdioCollector {} stderr: StdioCollector {}
            onExited: { if (root.pendingSteps !== 0) root.applyPending(); else root.refresh(); }
        } Timer { interval: 15000; running: true; repeat: true; onTriggered: root.refresh() }
    }

    component DesktopWindow: FloatingWindow { id: root; visible: false; color: "transparent"; default property alias body: content.data
        Rectangle { anchors.fill: parent; color: desktopTheme.base; radius: desktopTheme.panelRadius; border.width: desktopTheme.borderWidth; border.color: desktopTheme.purple
            Item { id: content; anchors.fill: parent; anchors.margins: 24; focus: true; Keys.onEscapePressed: root.visible = false }
        } onClosed: visible = false; onVisibleChanged: if (visible) content.forceActiveFocus() }

    component ResourceCard: Rectangle { id: root; property string heading; property string detail; property color accent: desktopTheme.purple; property var reading: null
        property string value: reading == null ? "—" : reading.toFixed(0) + "%"; property bool relative: false; property var history: []
        Layout.fillWidth: true; implicitHeight: 148; radius: 12; color: desktopTheme.inset
        // Record every sample, including consecutive identical readings.
        function record(reset = false) { history = reading == null ? [] : (reset ? [] : history).concat(reading).slice(-45); graph.requestPaint(); }
        ColumnLayout { anchors { fill: parent; margins: 16 } spacing: 8
            RowLayout { Label { text: root.heading; color: desktopTheme.muted; Layout.fillWidth: true; font.pixelSize: 12 }
                Label { text: root.value; color: root.accent; font.pixelSize: 21 }
            }
            Canvas { id: graph; Layout.fillWidth: true; Layout.fillHeight: true; onWidthChanged: requestPaint()
                onPaint: { const ctx = getContext("2d"), points = root.history; ctx.reset(); ctx.strokeStyle = desktopTheme.border; ctx.beginPath();
                    ctx.moveTo(0, height - 1); ctx.lineTo(width, height - 1); ctx.stroke(); if (points.length < 2) return;
                    const maximum = root.relative ? Math.max(1024, ...points) : 100; ctx.beginPath();
                    for (let i = 0; i < points.length; ++i) {
                        const x = width * i / (points.length - 1); const y = height - 2 - Math.max(0, Math.min(1, points[i] / maximum)) * (height - 4);
                        if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
                    }
                    ctx.strokeStyle = root.accent; ctx.lineWidth = 2; ctx.stroke(); ctx.lineTo(width, height); ctx.lineTo(0, height); ctx.closePath();
                    ctx.globalAlpha = 0.12; ctx.fillStyle = root.accent; ctx.fill(); }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 3; radius: 2; color: desktopTheme.surface
                Rectangle { height: parent.height; radius: 2; color: root.accent
                    width: root.relative ? 0 : parent.width * Math.max(0, Math.min(100, root.reading ?? 0)) / 100 }
            } Label { text: root.detail; color: desktopTheme.muted; font.pixelSize: 11; Layout.fillWidth: true }
    } }

    component Caption: Label { color: desktopTheme.muted; font.pixelSize: 11 }

    component Figure: Label { horizontalAlignment: Text.AlignRight; font.pixelSize: 12 }

    component ResourceMonitor: DesktopWindow { id: root; title: "Spectre · System Monitor"; implicitWidth: 760; implicitHeight: 850; property var stats: null
        property string status: "Connecting to system…"; readonly property var gpu: stats?.gpus?.find(g => g.utilization !== null) ?? stats?.gpus?.[0]
        readonly property var thermal: stats?.temperatures ?? ({})
        function bytes(value) {
            const units = ["B", "KiB", "MiB", "GiB", "TiB"]; let i = 0; while (value >= 1024 && i < units.length - 1) { value /= 1024; ++i; }
            return value.toFixed(i > 1 ? 1 : 0) + " " + units[i];
        }
        function usage(used, total) { return bytes(used) + " / " + bytes(total); }
        function degrees(value) { return value == null ? "—" : value.toFixed(0) + "°C"; }
        function gpuDetail() { if (!gpu) return "GPU telemetry unavailable"; const name = gpu.name.replace(/^NVIDIA /, "").replace(/^GeForce /, "");
            const missing = gpu.memoryUsed == null || gpu.memoryTotal == null;
            return name + " · " + (missing ? "VRAM unavailable" : usage(gpu.memoryUsed, gpu.memoryTotal) + " VRAM"); }
        function sample(line) {
            try { const previous = gpu?.id; stats = JSON.parse(line); status = "Live · 2 s refresh";
                for (const card of [cpu, memory, disk, network, temperature]) card.record();
                graphics.record(previous !== gpu?.id);
            } catch (error) { status = "Could not read system statistics"; }
        }
        Process { command: ["sh", Quickshell.shellPath("control.sh"), "resources"]; running: root.visible; stdout: SplitParser { onRead: line => root.sample(line) }
            stderr: StdioCollector {}
            onExited: exitCode => { if (root.visible && exitCode !== 0) root.status = "Sampler stopped · close and reopen to retry"; }
        }
        ColumnLayout { anchors.fill: parent; spacing: 14
            RowLayout { Layout.fillWidth: true
                ColumnLayout { Layout.fillWidth: true; Label { text: "󰍛  System Monitor"; Layout.fillWidth: true; color: desktopTheme.purple; font.pixelSize: 20 }
                    Caption { text: root.status }
                }
                Caption { font.pixelSize: 12
                    text: root.stats ? "up " + Math.floor(root.stats.uptime / 3600) + "h " + Math.floor(root.stats.uptime % 3600 / 60) + "m" : ""
                } BarButton { text: "×"; hint: "Close · Escape"; onClicked: root.visible = false }
            }
            GridLayout { columns: 2; rowSpacing: 12; columnSpacing: 12; Layout.fillWidth: true
                ResourceCard { id: cpu; heading: "CPU"; reading: root.stats?.cpu
                    detail: root.stats ? root.stats.cores + " threads · load " + root.stats.load.toFixed(2) : "Waiting for sample" }
                ResourceCard { id: memory; heading: "MEMORY"; accent: desktopTheme.cyan; reading: root.stats?.memory.percent
                    detail: root.stats ? root.usage(root.stats.memory.used, root.stats.memory.total) : ""
                }
                ResourceCard { id: graphics; heading: "GPU"; reading: root.gpu?.utilization; detail: root.gpuDetail() }
                ResourceCard { id: temperature; heading: "CPU TEMPERATURE"; reading: root.thermal.cpu; accent: reading >= 90 ? desktopTheme.red : desktopTheme.yellow
                    value: root.degrees(reading)
                    detail: [["GPU", root.thermal.gpu], ["SSD", root.thermal.storage], ["Chipset", root.thermal.chipset]]
                        .filter(pair => pair[1] != null).map(pair => pair[0] + " " + root.degrees(pair[1])).join(" · ") || "No additional temperature sensors"
                }
                ResourceCard { id: disk; heading: "ROOT DISK"; accent: desktopTheme.yellow; reading: root.stats?.disk.percent
                    detail: root.stats ? root.bytes(root.stats.disk.total - root.stats.disk.used) + " free · " + root.bytes(root.stats.disk.total) + " total" : ""
                }
                ResourceCard {
                    id: network; heading: "NETWORK"; accent: desktopTheme.green; relative: true; reading: root.stats ? root.stats.rx + root.stats.tx : null
                    value: root.stats ? "↓ " + root.bytes(root.stats.rx) + "/s" : "—"
                    detail: root.stats ? "↑ " + root.bytes(root.stats.tx) + "/s · " + (root.stats.interfaces.join(", ") || "offline") : "" }
            }
            RowLayout { Caption { text: "ACTIVE PROCESSES"; Layout.fillWidth: true } Caption { text: "CPU  /  MEMORY" }
            }
            ColumnLayout { spacing: 3; Layout.fillWidth: true
                Repeater { model: root.stats?.processes ?? []
                    Rectangle { required property var modelData; required property int index; Layout.fillWidth: true; implicitHeight: 26; radius: 5
                        color: index % 2 === 0 ? desktopTheme.inset : "transparent"
                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 } Caption { text: String(modelData.pid); Layout.preferredWidth: 64 }
                            Label { text: modelData.name; Layout.fillWidth: true; font.pixelSize: 12 }
                            Figure { text: modelData.cpu.toFixed(1) + "%"; Layout.preferredWidth: 70; color: desktopTheme.purple }
                            Figure { text: root.bytes(modelData.memory); Layout.preferredWidth: 96; color: desktopTheme.cyan }
                } } }
            } Item { Layout.fillHeight: true }
            Caption { Layout.fillWidth: true; font.pixelSize: 10
                text: root.stats ? "Swap " + root.usage(root.stats.memory.swapUsed, root.stats.memory.swapTotal) + "   ·   Process CPU: 100% = one core   ·   esc close" : "esc close"
    } } }

    component WorkspaceCaption: Text { color: desktopTheme.muted; font.family: desktopTheme.font; font.pixelSize: 11 }

    component WorkspaceSwitcher: FloatingWindow { id: root; title: "Spectre · Workspaces"; visible: false; color: "transparent"; required property var backend; property var choices: []
        property int selected: 0; readonly property int columns: Math.max(1, Math.min(3, choices.length))
        implicitWidth: Math.min(screen ? screen.width - 48 : 940, Math.max(420, columns * 286 + 48))
        implicitHeight: Math.min(screen ? screen.height - 48 : 680, 158 + Math.ceil(choices.length / columns) * 214)
        function cycle(direction): void {
            if (visible) {
                selected = (selected + direction + choices.length) % choices.length; grid.positionViewAtIndex(selected, GridView.Contain); return;
            }
            const available = backend?.workspaces.filter(w => w.focused || w.occupied !== false);
            if (!available?.length) return;
            // Freeze choices before the popup itself takes focus.
            const current = available.find(w => w.focused) || available.find(w => w.active) || available[0];
            choices = available.map(w => ({
                name: w.name, number: w.number, monitor: w.monitor?.name ?? "", current: w.name === current.name, windows: w.windows || [],
                recency: w.recency ?? -1, urgent: w.urgent
            })).sort((a, b) => Number(b.current) - Number(a.current) || b.recency - a.recency
                || (a.number >= 0 && b.number >= 0 ? a.number - b.number : a.name.localeCompare(b.name)));
            screen = Quickshell.screens.find(s => s.name === (current.monitor?.name ?? "")) || Quickshell.screens[0];
            selected = (direction + choices.length) % choices.length; visible = true; content.forceActiveFocus();
            grid.positionViewAtIndex(selected, GridView.Contain);
        }
        function accept(): void { if (!visible) return; const name = choices[selected].name; visible = false; backend.focusWorkspace(name); }
        function cancel(): void { visible = false; } onClosed: cancel()
        Process { command: [Quickshell.shellPath("../bspwm/native.sh"), "super-release"]; running: root.visible
            stdout: SplitParser { onRead: data => { if (data === "released") root.accept(); } }
            onExited: exitCode => { if (exitCode !== 0 && root.visible) root.cancel(); }
        }
        Rectangle {
            id: content; anchors.fill: parent; color: desktopTheme.background; radius: desktopTheme.panelRadius; border { width: desktopTheme.borderWidth; color: desktopTheme.purple }
            focus: true
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) root.cancel(); else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.accept();
                else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Left) root.cycle(-1);
                else if (event.key === Qt.Key_Tab) root.cycle(event.modifiers & Qt.ShiftModifier ? -1 : 1);
                else if (event.key === Qt.Key_Right) root.cycle(1); event.accepted = true;
            } opacity: root.visible ? 1 : 0; scale: root.visible ? 1 : .97
            Behavior on opacity { NumberAnimation { duration: 100 } } Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            RowLayout { anchors { left: parent.left; right: parent.right; top: parent.top; margins: 26 }
                ColumnLayout { spacing: 5; WorkspaceCaption { text: "WORKSPACES"; color: desktopTheme.cyan; font { pixelSize: 12; letterSpacing: 2 } }
                    WorkspaceCaption { text: "Choose where to continue"; color: desktopTheme.foreground; font { pixelSize: 19; bold: true } }
                } Item { Layout.fillWidth: true } WorkspaceCaption { text: (root.selected + 1) + " / " + root.choices.length; font.pixelSize: 14 }
            }
            GridView { id: grid
                anchors { left: parent.left; right: parent.right; top: parent.top; bottom: footer.top; leftMargin: 22; rightMargin: 22; topMargin: 94; bottomMargin: 14 }
                clip: true; cellWidth: width / root.columns; cellHeight: 214; model: root.choices; currentIndex: root.selected
                boundsBehavior: Flickable.StopAtBounds
                delegate: Item { required property var modelData; required property int index; width: grid.cellWidth; height: grid.cellHeight
                    Rectangle { id: card; anchors { fill: parent; margins: 6 }
                        readonly property bool chosen: index === root.selected; color: chosen ? desktopTheme.surface : desktopTheme.inset; radius: 13
                        border { width: chosen ? 2 : 1; color: chosen ? desktopTheme.purple : desktopTheme.border } Behavior on color { ColorAnimation { duration: 90 } }
                        RowLayout { anchors { left: parent.left; right: parent.right; top: parent.top; margins: 13 } spacing: 9
                            Rectangle { width: 34; height: 30; radius: 7; color: card.chosen ? desktopTheme.purple : desktopTheme.base
                                WorkspaceCaption { anchors.centerIn: parent; text: modelData.name; color: card.chosen ? desktopTheme.base : desktopTheme.foreground
                                    font { pixelSize: 16; bold: true }
                                }
                            } WorkspaceCaption { Layout.fillWidth: true; text: modelData.monitor; elide: Text.ElideRight }
                            WorkspaceCaption { text: modelData.current ? "CURRENT" : modelData.urgent ? "•" : ""; color: modelData.urgent ? desktopTheme.red : desktopTheme.cyan
                                font.pixelSize: 9 }
                        }
                        Rectangle {
                            id: preview; anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 14; rightMargin: 14; topMargin: 56 }
                            height: 94; radius: 6; color: desktopTheme.base; clip: true
                            Repeater { model: modelData.windows
                                Rectangle { required property var modelData; x: Math.max(0, modelData.x) * preview.width + 2
                                    y: Math.max(0, modelData.y) * preview.height + 2
                                    width: Math.max(12, Math.min(1 - Math.max(0, modelData.x), modelData.width) * preview.width - 4)
                                    height: Math.max(10, Math.min(1 - Math.max(0, modelData.y), modelData.height) * preview.height - 4); radius: 4
                                    color: card.chosen ? "#474052" : desktopTheme.inset; border { width: 1; color: card.chosen ? desktopTheme.purple : desktopTheme.border }
                                    WorkspaceCaption { anchors { fill: parent; margins: 5 }
                                        text: modelData.app; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter
                                        horizontalAlignment: Text.AlignHCenter; font.pixelSize: 9 }
                                }
                            } WorkspaceCaption { anchors.centerIn: parent; visible: modelData.windows.length === 0; text: "No windows" }
                        }
                        WorkspaceCaption { anchors { left: parent.left; right: parent.right; top: preview.bottom; margins: 13 }
                            text: modelData.windows.length ? [...new Set(modelData.windows.map(w => w.app))].join(" · ") : "Empty workspace"
                            elide: Text.ElideRight; color: card.chosen ? desktopTheme.foreground : desktopTheme.muted; font.pixelSize: 12 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.selected = index; root.accept(); }
                    } }
            } }
            RowLayout { id: footer; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 26 }
                WorkspaceCaption { visible: root.width >= 600; text: "Super + Tab  next     Shift  reverse" } Item { Layout.fillWidth: true }
                WorkspaceCaption { text: "Release Super to switch · Esc to cancel" }
    } } }

    component BspwmBackend: Item { id: root; property string windowTitle: "Desktop"; property var workspaces: []
        function focusWorkspace(name): void { Quickshell.execDetached(["bspc", "desktop", "-f", String(name)]); }
        function scrollWorkspace(direction): void {
            Quickshell.execDetached([Quickshell.shellPath("../bspwm/native.sh"), "scroll", direction > 0 ? "prev" : "next"]); }
        Process { id: events; command: ["python3", Quickshell.shellPath("desktop.py"), "state", String(desktopTheme.barHeight)]; running: true
            stdout: SplitParser {
                onRead: data => {
                    try { const state = JSON.parse(data); root.workspaces = state.workspaces; root.windowTitle = state.title;
                    } catch (error) { console.warn("Invalid bspwm state:", error); }
                }
            } onExited: retry.restart()
        } Timer { id: retry; interval: 1000; onTriggered: events.running = true }
    }

    readonly property bool bspwm: Quickshell.env("SPECTRE_WM") === "bspwm" || Quickshell.env("XDG_CURRENT_DESKTOP").toLowerCase().includes("bspwm")
    readonly property string windowTitle: desktopBackend.item?.windowTitle ?? "Desktop"; readonly property var sink: Pipewire.defaultAudioSink
    readonly property var audio: sink && sink.ready ? sink.audio : null; readonly property var battery: UPower.displayDevice
    readonly property bool batteryPresent: battery.isPresent && battery.ready; readonly property int charge: Math.round(battery.percentage * 100)
    ResourceMonitor { id: systemMonitor }
    Process { id: usageSampler; property var sample: null; function percent(value) { return value == null ? "—" : Math.round(value) + "%"; }
        function coreHint(screenHeight) { if (!sample) return "Reading CPU counters…";
            const lines = sample.cores.map(core => { const temp = core.temperature == null ? "—" : Math.round(core.temperature) + "°C";
                const threads = (core.threads ?? []).map(t => "CPU " + t.id + " " + percent(t.usage).padStart(4));
                return core.label + "  " + percent(core.usage).padStart(4) + "  " + temp.padStart(4) + "    " + threads.join("  ");
            });
            // Lay out long core lists in columns so the tooltip fits below the bar.
            const perColumn = Math.max(1, Math.floor((screenHeight - desktopTheme.barHeight - 96) / (desktopTheme.fontSize * 1.6))); const rows = [];
            const width = Math.max(0, ...lines.map(line => line.length)) + 3;
            for (let i = 0; i < Math.min(lines.length, perColumn); ++i) {
                let row = lines[i];
                for (let j = i + perColumn; j < lines.length; j += perColumn)
                    row = row.padEnd(width * Math.floor(j / perColumn)) + lines[j];
                rows.push(row); }
            if (sample.cores.some(core => core.temperature == null))
                rows.push(sample.cpuSensor == null ? "—  Core sensor unavailable" : "CPU sensor: " + Math.round(sample.cpuSensor) + "°C");
            return ["Core usage and temperature    Thread usage", ...rows].join("\n");
        }
        command: ["sh", Quickshell.shellPath("control.sh"), "resources", "--summary"]; running: true
        stdout: SplitParser { onRead: line => { usageSampler.sample = JSON.parse(line); } } onExited: { sample = null; retryUsage.restart(); }
    } Timer { id: retryUsage; interval: 2000; onTriggered: usageSampler.running = true }
    WorkspaceSwitcher { id: workspaceSwitcher; backend: desktopBackend.item }
    IpcHandler {
        id: desktop; target: "desktop"; function launcher(): void { systemMonitor.visible = false; Quickshell.execDetached(["rofi", "-show", "drun"]); }
        function monitor(): void { workspaceSwitcher.cancel(); systemMonitor.visible = !systemMonitor.visible; }
        function workspaceNext(): void { systemMonitor.visible = false; workspaceSwitcher.cycle(1); }
        function workspacePrevious(): void { systemMonitor.visible = false; workspaceSwitcher.cycle(-1); }
        function close(): void { systemMonitor.visible = false; workspaceSwitcher.cancel(); }
    }
    // Own the XEmbed bridge with the shell, so it also stops when the shell exits.
    Process { command: ["bash", Quickshell.shellPath("control.sh"), "tray-bridge"]; running: true
        onExited: exitCode => {
            if (exitCode !== 0) console.warn("Legacy tray bridge stopped. Stop Polybar before starting Quickshell; see docs/setup.md."); }
    } PwObjectTracker { objects: root.sink ? [root.sink] : [] } SystemClock { id: clock; precision: SystemClock.Minutes }
    // Load the I3 plugin only in an i3 session.
    Component { id: bspwmBackend; BspwmBackend {} }
    Loader { id: desktopBackend; Component.onCompleted: {
        if (root.bspwm) sourceComponent = bspwmBackend; else source = "I3Backend.qml";
    } }
    Variants { model: Quickshell.screens
        XPanelWindow { id: panel; required property var modelData; screen: modelData; anchors { top: true; left: true; right: true }
            implicitHeight: desktopTheme.barHeight; exclusionMode: root.bspwm ? ExclusionMode.Ignore : ExclusionMode.Auto; focusable: false
            color: desktopTheme.background; readonly property bool compact: surface.width < 1100
            readonly property var workspaces: desktopBackend.item?.workspaces ?? []; property bool showDate: false
            component WorkspaceButton: BarButton {
                required property var workspace; active: !!workspace?.active && workspace.monitor?.name === panel.screen.name; hint: "Workspace " + text
                onClicked: desktopBackend.item.focusWorkspace(text)
            } Brightness { id: brightness; external: !/^(eDP|LVDS|DSI)/i.test(panel.screen.name) }
            Item { id: surface; anchors.fill: parent
                RowLayout { id: left; anchors { left: parent.left; leftMargin: 7; verticalCenter: parent.verticalCenter } spacing: 4
                    BarButton { text: "󰀻"; foreground: desktopTheme.purple; hint: "Applications · Super+A"; onClicked: desktop.launcher() } Divider { }
                    RowLayout { spacing: 2
                        Repeater { model: 10
                            WorkspaceButton { required property int index; readonly property int number: index + 1
                                workspace: panel.workspaces.find(w => w.number === number) || null; text: String(number)
                                implicitWidth: 26; horizontalPadding: 3; visible: surface.width >= 900 || workspace !== null
                                foreground: workspace?.urgent ? desktopTheme.red : workspace && workspace.occupied !== false ? desktopTheme.foreground : desktopTheme.muted
                                hint: "Workspace " + number + (workspace && workspace.monitor ? " · " + workspace.monitor.name : "")
                                onScrolled: direction => desktopBackend.item.scrollWorkspace(direction) }
                        }
                        Repeater { model: panel.workspaces.filter(w => w.number < 1 || w.number > 10)
                            WorkspaceButton { required property var modelData; workspace: modelData; text: modelData.name
                                implicitWidth: Math.min(90, text.length * desktopTheme.fontSize + 16)
                                foreground: modelData.urgent ? desktopTheme.red : desktopTheme.foreground }
                        }
                    } Divider { visible: title.visible }
                    Label { id: title; visible: !panel.compact; Layout.preferredWidth: Math.max(0, Math.min(170, surface.width / 2 - 400))
                        text: root.windowTitle; color: desktopTheme.muted }
                }
                BarButton { id: clockButton; anchors.verticalCenter: parent.verticalCenter
                    x: Math.min(Math.max((parent.width - width) / 2, left.x + left.width + 3), right.x - width - 3); visible: x >= left.x + left.width
                    text: Qt.formatDateTime(clock.date, panel.showDate ? "ddd, dd MMM" : "hh:mm AP"); foreground: desktopTheme.purple
                    hint: Qt.formatDateTime(clock.date, "dddd, d MMMM yyyy") + "\nClick to switch date / time"
                    onClicked: panel.showDate = !panel.showDate }
                RowLayout { id: right; anchors { right: parent.right; rightMargin: 7; verticalCenter: parent.verticalCenter } spacing: 3
                    BarButton {
                        text: "CPU " + usageSampler.percent(usageSampler.sample?.cpu) + "  RAM " + usageSampler.percent(usageSampler.sample?.ram)
                        foreground: desktopTheme.purple; hint: hovered ? usageSampler.coreHint(panel.screen.height) : ""; hintTimeout: -1
                        onClicked: systemMonitor.visible = !systemMonitor.visible }
                    BarButton { text: !root.audio ? "󰖁 —" : root.audio.muted ? "󰖁 muted" : "󰕾 " + Math.round(root.audio.volume * 100) + "%"
                        foreground: !root.audio || root.audio.muted ? desktopTheme.muted : desktopTheme.cyan
                        hint: (root.sink ? root.sink.description + "\n" : "Audio unavailable\n") + "Click: mute · Scroll: volume · Right click: mixer"
                        onClicked: mouse => { if (mouse.button === Qt.RightButton) Quickshell.execDetached(["pavucontrol"]); else if (root.audio)
                                root.audio.muted = !root.audio.muted; }
                        onScrolled: direction => { if (root.audio) root.audio.volume = Math.max(0, Math.min(1, root.audio.volume + direction * 0.05)); }
                    }
                    BarButton { visible: root.batteryPresent; interactive: false
                        text: (root.battery.state === UPowerDeviceState.Charging ? "󰂄 " : "󰁹 ") + root.charge + "%"
                        foreground: !UPower.onBattery ? desktopTheme.green : root.charge <= 15 ? desktopTheme.red : root.charge <= 30 ? desktopTheme.yellow : desktopTheme.foreground
                        hint: UPowerDeviceState.toString(root.battery.state) + " · " + root.charge + "%" }
                    BarButton { text: "󰃠 " + (brightness.percentage < 0 ? "—" : brightness.percentage + "%")
                        foreground: brightness.percentage < 0 ? desktopTheme.muted : desktopTheme.foreground
                        hint: (brightness.external ? "Monitor brightness (DDC/CI)" : "Backlight brightness") + "\nScroll to adjust · Click to refresh"
                        onClicked: brightness.refresh(); onScrolled: direction => brightness.adjust(direction)
                    } Divider { visible: tray.width > 0 }
                    RowLayout { id: tray; spacing: 2
                        Repeater { model: SystemTray.items
                            BarButton { id: trayButton; required property var modelData; implicitWidth: 28
                                hint: modelData.tooltipTitle || modelData.title || modelData.id
                                TrayIcon { anchors.centerIn: parent; itemId: trayButton.modelData.id; source: trayButton.modelData.icon }
                                onClicked: mouse => {
                                    if (!modelData.hasMenu) {
                                        // Native XEmbed menus need the real pointer coordinates.
                                        const point = mapToItem(panel.contentItem, mouse.x, mouse.y);
                                        const action = mouse.button === Qt.RightButton ? "ContextMenu" : mouse.button === Qt.MiddleButton ? "SecondaryActivate" : "Activate";
                                        Quickshell.execDetached(["python3", Quickshell.shellPath("desktop.py"), "tray",
                                            modelData.id, action, String(Math.round(panel.screen.x + point.x)),
                                            String(Math.round(panel.screen.y + point.y))]);
                                    } else if (mouse.button === Qt.MiddleButton)
                                        modelData.secondaryActivate();
                                    else if (mouse.button === Qt.RightButton || modelData.onlyMenu) {
                                        const point = mapToItem(panel.contentItem, 0, height); modelData.display(panel, point.x, point.y);
                                    } else
                                        modelData.activate();
                                } onScrolled: direction => modelData.scroll(direction * 120, false) }
                        }
                    } Divider { }
                    BarButton { text: "⏻"; foreground: desktopTheme.purple; hint: "Power menu · Super+Backspace"
                        onClicked: Quickshell.execDetached(["bash", Quickshell.shellPath("control.sh"), "power"]) }
            } }
} } }
