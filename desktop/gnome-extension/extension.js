import GObject from 'gi://GObject';
import Shell from 'gi://Shell';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {QuickToggle, SystemIndicator} from 'resource:///org/gnome/shell/ui/quickSettings.js';

const ShareIndicator = GObject.registerClass(class ShareIndicator extends SystemIndicator {
    _init() {
        super._init();
        const button = new QuickToggle({
            title: 'CP Share',
            subtitle: 'Open to share',
            iconName: 'folder-download-symbolic',
            toggleMode: false,
        });
        button.connect('clicked', () => {
            Main.panel.statusArea.quickSettings.menu.close();
            const app = Shell.AppSystem.get_default().lookup_app('local.cpshare.cp_share.desktop');
            if (app) {
                app.activate();
            } else {
                Main.notify('CP Share', 'Install the CP Share desktop launcher first.');
            }
        });
        this.quickSettingsItems.push(button);
    }
});

export default class CpShareExtension extends Extension {
    enable() {
        this._indicator = new ShareIndicator();
        Main.panel.statusArea.quickSettings.addExternalIndicator(this._indicator);
    }

    disable() {
        if (!this._indicator) return;
        this._indicator.quickSettingsItems.forEach(item => item.destroy());
        this._indicator.destroy();
        this._indicator = null;
    }
}
