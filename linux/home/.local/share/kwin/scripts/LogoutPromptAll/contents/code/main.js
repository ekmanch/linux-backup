function showLeaveScreen() {
    callDBus("org.kde.LogoutPrompt", "/LogoutPrompt",
             "org.kde.LogoutPrompt", "promptAll");
}

var registeredBorders = [];

function init() {
    for (var i in registeredBorders) {
        unregisterScreenEdge(registeredBorders[i]);
    }
    registeredBorders = [];

    var borders = readConfig("BorderActivate", "").toString().split(",");
    for (var i in borders) {
        var border = parseInt(borders[i]);
        if (isFinite(border)) {
            registeredBorders.push(border);
            registerScreenEdge(border, showLeaveScreen);
        }
    }
}

options.configChanged.connect(init);
init();