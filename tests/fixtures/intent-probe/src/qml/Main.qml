import QtQuick

// Test fixture: tests/intents.mjs sets `intent` and `paramsJson`, clicks Ask, as a person would, so
// Basecamp opens the request, and reads `outcome`.
Rectangle {
    id: root
    objectName: "probe.root"
    color: "white"

    readonly property var backend: logos.module("monero_intent_probe")
    property bool ready: false
    property string intent: ""
    property string paramsJson: "{}"

    Connections {
        target: logos
        function onViewModuleReadyChanged(moduleName, isReady) {
            if (moduleName === "monero_intent_probe") root.ready = isReady && root.backend !== null
        }
    }
    Component.onCompleted: root.ready = root.backend !== null && logos.isViewModuleReady("monero_intent_probe")

    Column {
        anchors.centerIn: parent
        spacing: 8
        Text {
            objectName: "probe.outcome"
            textFormat: Text.PlainText
            text: root.ready ? "Outcome: " + root.backend.outcome : "Backend: connecting"
        }
        Rectangle {
            objectName: "probe.ask"
            width: 200; height: 36
            color: "#ddd"
            Text { anchors.centerIn: parent; text: "Ask " + root.intent }
            MouseArea { anchors.fill: parent; onClicked: if (root.ready) root.backend.ask(root.intent, root.paramsJson) }
        }
    }
}
