let minimizedByUs = [];
let lastActive = null;

function isRelevant(w) {
    return w.normalWindow && w.minimizable && !w.skipTaskbar &&
        (w.onAllDesktops || w.desktops.includes(workspace.currentDesktop)) &&
        (w.activities.length === 0 || w.activities.includes(workspace.currentActivity));
}

function minimizeAll() {
    const all = workspace.windowList();
    const relevant = all.filter(isRelevant);
    const anyVisible = relevant.some(w => !w.minimized);

    if (anyVisible) {
        lastActive = workspace.activeWindow;
        for (const w of relevant) {
            if (!w.minimized) {
                w.minimized = true;
            }
        }
        return;
    }

    // Restore only the previously active window, if it still exists
    if (lastActive && all.includes(lastActive) && lastActive.minimized) {
        lastActive.minimized = false;
        workspace.activeWindow = lastActive;
    }
    lastActive = null;
}

let registeredBorders = [];

function init() {
    for (const b of registeredBorders) {
        unregisterScreenEdge(b);
    }
    registeredBorders = readConfig("BorderActivate", "")
        .toString()
        .split(",")
        .filter(s => s !== "")
        .map(s => parseInt(s, 10));
    for (const b of registeredBorders) {
        registerScreenEdge(b, minimizeAll);
    }
}

// hard-coded the script to be triggered by mouse on bottom right corner
// registerScreenEdge(KWin.ElectricBottomRight, minimizeAll);

// allows the screen edge to be set from the system settings, e.g. which corner, response time
options.configChanged.connect(init);
init();
