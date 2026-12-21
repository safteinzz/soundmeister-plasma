// KDE's own setting for levels above 100, the one its volume keys obey. It has a
// file to itself because the module is private to KDE's volume applet: when that
// module changes, this file alone fails to load.

import QtQuick
import org.kde.plasma.private.volume

GlobalConfig {
    id: config

    function allow(on) {
        config.raiseMaximumVolume = on;
        config.save();
    }
}
