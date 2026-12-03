#!/usr/bin/env python3
"""Install the built Linux bundle, launcher and GNOME Quick Settings extension."""
import os
from pathlib import Path
import shutil
import subprocess

root = Path(__file__).resolve().parents[1]
bundle = root / 'build/linux/x64/release/bundle'
if not (bundle / 'cp_share').is_file():
    raise SystemExit('Build the app first: flutter build linux')
data = Path(os.environ.get('XDG_DATA_HOME', Path.home() / '.local/share'))
install = data / 'cp-share/app'
install.parent.mkdir(parents=True, exist_ok=True)
shutil.copytree(bundle, install, dirs_exist_ok=True)
applications = data / 'applications'
applications.mkdir(parents=True, exist_ok=True)
# Desktop Exec has its own quoting rules, independent of shell quoting.
exe = str(install / 'cp_share').replace('\\', '\\\\').replace('"', '\\"').replace('`', '\\`').replace('$', '\\$').replace('%', '%%')
(applications / 'local.cpshare.cp_share.desktop').write_text(
    '[Desktop Entry]\nType=Application\nName=CP Share\n'
    'Comment=Share text and files with your phone\n'
    f'Exec="{exe}"\nIcon=folder-download\n'
    'Terminal=false\nCategories=Network;Utility;\n'
    'StartupWMClass=local.cpshare.cp_share\nX-GNOME-UsesNotifications=true\n'
)
extension = data / 'gnome-shell/extensions/cp-share@local.cpshare'
shutil.copytree(root / 'desktop/gnome-extension', extension, dirs_exist_ok=True)
if shutil.which('update-desktop-database'):
    subprocess.run(['update-desktop-database', str(applications)], check=True)
result = subprocess.run(['gnome-extensions', 'enable', 'cp-share@local.cpshare'], capture_output=True, text=True)
print(f'Installed CP Share: {install / "cp_share"}')
if result.returncode == 0:
    print('GNOME Quick Settings button enabled.')
else:
    # GNOME discovers new extensions at session start. Preserve other extensions.
    try:
        import gi
        from gi.repository import Gio
        settings = Gio.Settings.new('org.gnome.shell')
        enabled = list(settings.get_strv('enabled-extensions'))
        uuid = 'cp-share@local.cpshare'
        if uuid not in enabled:
            settings.set_strv('enabled-extensions', enabled + [uuid])
            Gio.Settings.sync()
        print('Quick Settings button installed. Log out and back in to load it.')
    except ImportError:
        print('Log out and back in, then enable CP Share in the Extensions app.')
