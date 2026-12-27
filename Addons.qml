import QtQuick
import Qt.labs.folderlistmodel

// Loads the add-ons installed in addons/, one folder each. They stay loaded
// with the panel closed. One that fails to load is left out.
Item {
  id: root

  // Cards to show in the panel, in the order of their folders.
  property var cards: []

  visible: false

  function collect() {
    var found = []
    for (var i = 0; i < loaders.count; i++) {
      var loader = loaders.itemAt(i)
      if (loader && loader.item && loader.item.card)
        found.push(loader.item.card)
    }
    root.cards = found
  }

  FolderListModel {
    id: folders
    folder: Qt.resolvedUrl("addons")
    showFiles: false
    sortField: FolderListModel.Name
  }

  Repeater {
    id: loaders
    model: folders
    onItemRemoved: Qt.callLater(root.collect)
    delegate: Loader {
      required property url fileUrl
      source: fileUrl + "/Addon.qml"
      onStatusChanged: if (status === Loader.Ready || status === Loader.Error) Qt.callLater(root.collect)
    }
  }
}
