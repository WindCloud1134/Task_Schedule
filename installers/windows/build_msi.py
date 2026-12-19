"""Build the per-user x64 MSI with the Windows Python 3.12 msilib module."""

from argparse import ArgumentParser
from pathlib import Path
from uuid import NAMESPACE_URL, uuid5
from tempfile import TemporaryDirectory
import msilib
from msilib import schema, sequence, text
import re

parser = ArgumentParser(description=__doc__)
parser.add_argument("--crt-dir", type=Path, required=True,
                    help="x64 Microsoft.VC143.CRT directory from Visual Studio")
parser.add_argument("--output-dir", type=Path, default=Path(__file__).resolve().parent)
args = parser.parse_args()
repo = Path(__file__).resolve().parents[2]
source = repo / 'project/task_schedule'
release = source / 'build/windows/x64/runner/Release'
version = re.search(r'(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$',
                    (source / 'pubspec.yaml').read_text(encoding='utf-8'))
if version is None:
    parser.error('Expected a version in the form major.minor.patch+build in pubspec.yaml')
product_version, build = version.groups()
output = args.output_dir.resolve() / f'Task-Schedule-{product_version}+{build}-windows-x64.msi'
output.parent.mkdir(parents=True, exist_ok=True)
required = ('task_schedule.exe', 'flutter_windows.dll', 'file_selector_windows_plugin.dll',
            'screen_retriever_windows_plugin.dll', 'window_manager_plugin.dll',
            'data/app.so', 'data/icudtl.dat')
for entry in required:
    if not (release / entry).is_file():
        parser.error(f'Build the Windows Release first. Missing {release / entry}')
if not (release / 'data/flutter_assets').is_dir():
    parser.error('The Windows Release is missing Flutter assets')

payload = {
    item.relative_to(release): item
    for item in release.rglob('*') if item.is_file()
    and item.suffix.lower() not in {'.exp', '.lib', '.pdb'}
}
for name in ('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll'):
    library = args.crt_dir.resolve() / name
    if not library.is_file():
        parser.error(f'Missing {library}')
    payload[Path(name)] = library
payload[Path('LICENSE.txt')] = repo / 'LICENSE'

def code(identifier):
    prefix = 'https://github.com/WindCloud1134/Task_Schedule/windows/'
    return '{' + str(uuid5(NAMESPACE_URL, prefix + identifier)).upper() + '}'

def short_filename(name, seq, suffix=''):
    stem = f'TS{seq:05d}'
    return stem + suffix + '|' + name

def finish_dialog(db, name, description):
    dlg = msilib.Dialog(db, name, 50, 50, 315, 122, 3, 'Task Schedule Setup',
                       'Done', 'Done', 'Done')
    dlg.text('Description', 15, 25, 278, 45, 3, description)
    dlg.pushbutton('Done', 245, 92, 55, 17, 3, 'Close', 'Done').event('EndDialog', 'Return')

staging = TemporaryDirectory(prefix='task-schedule-msi-', dir=release.parents[3],
                             ignore_cleanup_errors=True)
staged_msi = Path(staging.name) / output.name


def build_package(staged_msi):
    upgrade_code = code('upgrade/x64')
    db = msilib.init_database(
        str(staged_msi), schema, 'Task Schedule', code(f'product/{product_version}/{build}/x64'),
        product_version, 'zeke.zeng',
    )
    summary = db.GetSummaryInformation(8)
    summary.SetProperty(msilib.PID_TEMPLATE, 'x64;1033')
    summary.SetProperty(msilib.PID_PAGECOUNT, 500)
    summary.SetProperty(msilib.PID_WORDCOUNT, 10)
    summary.SetProperty(msilib.PID_APPNAME, 'Task Schedule Setup')
    summary.Persist()
    del summary

    msilib.add_data(db, 'Property', [
        ('UpgradeCode', upgrade_code),
        ('ARPNOMODIFY', '1'),
        ('ARPPRODUCTICON', 'ProductIcon.ico'),
        ('DefaultUIFont', 'BodyFont'),
        ('ARPCOMMENTS', f'Task Schedule {product_version}, build {build}, Windows x64'),
        ('SecureCustomProperties',
         'INSTALLDIR;PREVIOUSVERSION;NEWERVERSION;DESKTOPSHORTCUT;STARTMENUSHORTCUT'),
    ])
    msilib.add_data(db, 'Icon', [
        ('ProductIcon.ico', msilib.Binary(str(source / 'windows/runner/resources/app_icon.ico'))),
    ])
    msilib.add_data(db, 'TextStyle', [
        ('BodyFont', 'Segoe UI', 9, None, 0),
        ('HeadingFont', 'Segoe UI', 14, None, 1),
    ])
    msilib.add_tables(db, text)
    msilib.add_tables(db, sequence)
    removal_action = db.OpenView(
        "DELETE FROM `InstallExecuteSequence` WHERE `Action` = 'RemoveExistingProducts'"
    )
    removal_action.Execute(None)
    removal_action.Close()
    del removal_action
    msilib.add_data(db, 'Upgrade', [
        (upgrade_code, None, product_version, None, 0, None, 'PREVIOUSVERSION'),
        (upgrade_code, product_version, None, None, 2, None, 'NEWERVERSION'),
    ])
    # Type 51 sets a property. FirstSequence prevents the execute sequence
    # from restoring a default after the user cleared a checkbox in the UI.
    set_default_once = 51 | 0x100
    shortcut_defaults = [
        ('DefaultDesktopShortcut', 'NOT DESKTOPSHORTCUT AND SAVEDDESKTOP', 402),
        ('DefaultStartMenuShortcut',
         'NOT STARTMENUSHORTCUT AND (NOT SAVEDINSTALLDIR OR SAVEDSTARTMENU)', 403),
    ]
    msilib.add_data(db, 'CustomAction', [
        ('BlockDowngrade', 19, None, 'A newer version of Task Schedule is already installed.'),
        ('RestoreInstallDirectory', 51, 'INSTALLDIR', '[SAVEDINSTALLDIR]'),
        ('DefaultDesktopShortcut', set_default_once, 'DESKTOPSHORTCUT', '1'),
        ('DefaultStartMenuShortcut', set_default_once, 'STARTMENUSHORTCUT', '1'),
    ])
    msilib.add_data(db, 'InstallExecuteSequence', [
        ('BlockDowngrade', 'NEWERVERSION AND NOT Installed', 201),
        ('RestoreInstallDirectory', 'SAVEDINSTALLDIR AND NOT INSTALLDIR', 401),
        *shortcut_defaults,
        ('RemoveExistingProducts', 'PREVIOUSVERSION AND NOT Installed', 1501),
    ])

    dirs = {
        Path('.'): 'INSTALLDIR',
    }
    directory_rows = [
        ('TARGETDIR', None, 'SourceDir'),
        ('LocalAppDataFolder', 'TARGETDIR', '.'),
        ('ProgramsDir', 'LocalAppDataFolder', 'Programs'),
        ('INSTALLDIR', 'ProgramsDir', 'TASKSC~1|Task Schedule'),
        ('ProgramMenuFolder', 'TARGETDIR', '.'),
        ('DesktopFolder', 'TARGETDIR', '.'),
    ]
    paths = set()
    for file in payload:
        paths.update(parent for parent in file.parents if parent != Path('.'))
    for index, path in enumerate(sorted(paths, key=lambda path: (len(path.parts), path.as_posix())), 1):
        directory_id = f'Dir{index:04d}'
        directory_rows.append((directory_id, dirs[path.parent], short_filename(path.name, index)))
        dirs[path] = directory_id
    msilib.add_data(db, 'Directory', directory_rows)
    msilib.add_data(db, 'Feature', [
        ('Application', None, 'Task Schedule', 'Task Schedule for Windows', 1, 1, 'INSTALLDIR', 0),
    ])

    cab = msilib.CAB('TaskSchedule.cab')
    files = []
    components = []
    markers = []
    registry_key = r'Software\Task Schedule\Installer'
    ids = {}
    for index, (relative, physical) in enumerate(sorted(payload.items(), key=lambda pair: pair[0].as_posix()), 1):
        filepath = relative.as_posix()
        file_id = f'File{index:05d}'
        component_id = f'Component{index:05d}'
        marker_id = f'Marker{index:05d}'
        suffix = physical.suffix.lstrip('.')
        extension = '.' + suffix[:3] if suffix and suffix[:3].isalnum() else ''
        seq, _ = cab.append(str(physical), relative.name, file_id)
        files.append((file_id, component_id, short_filename(relative.name, index, extension),
                      physical.stat().st_size, None, None, 16384, seq))
        components.append((component_id, code('file/x64/' + filepath.lower()),
                           dirs[relative.parent], 260, None, marker_id))
        markers.append((marker_id, 1, registry_key, component_id, '1', component_id))
        ids[filepath] = file_id
    components.append(('StartMenuComponent', code('shortcut/x64'),
                       'ProgramMenuFolder', 260, 'STARTMENUSHORTCUT = "1"', 'StartMenuMarker'))
    markers.append(('StartMenuMarker', 1, registry_key, 'StartMenu', '1', 'StartMenuComponent'))
    components.append(('DesktopComponent', code('desktop-shortcut/x64'),
                       'DesktopFolder', 260, 'DESKTOPSHORTCUT = "1"', 'DesktopMarker'))
    markers.append(('DesktopMarker', 1, registry_key, 'Desktop', '1', 'DesktopComponent'))

    components.append(('ShellIntegration', code('shell-integration/x64'),
                       'INSTALLDIR', 260, None, 'InstallDirectory'))
    prog_id = 'TaskSchedule.Document'
    app_key = r'Software\Task Schedule\Capabilities'
    classes = r'Software\Classes'
    document = classes + '\\' + prog_id
    context_verb = classes + r'\SystemFileAssociations\.tasks\shell\TaskSchedule.Open'
    exe = f'[#{ids["task_schedule.exe"]}]'
    open_command = f'"{exe}" "%1"'
    for name, key, value_name, value in [
        ('InstallDirectory', registry_key, 'InstallDirectory', '[INSTALLDIR]'),
        ('DocumentType', document, None, 'Task Schedule Project'),
        ('DocumentIcon', document + r'\DefaultIcon', None, f'"{exe}",0'),
        ('OpenCommand', document + r'\shell\open\command', None, open_command),
        ('OpenWith', classes + r'\.tasks\OpenWithProgids', prog_id, ''),
        ('ContextVerb', context_verb, 'MUIVerb', 'Open in Task Schedule'),
        ('ContextIcon', context_verb, 'Icon', f'"{exe}",0'),
        ('ContextCommand', context_verb + r'\command', None, open_command),
        ('RegisteredApplication', r'Software\RegisteredApplications', 'Task Schedule', app_key),
        ('ApplicationName', app_key, 'ApplicationName', 'Task Schedule'),
        ('ApplicationDescription', app_key, 'ApplicationDescription',
         'Open Task Schedule project files.'),
        ('FileAssociation', app_key + r'\FileAssociations', '.tasks', prog_id),
    ]:
        markers.append((name, 1, key, value_name, value, 'ShellIntegration'))

    msilib.add_data(db, 'RegLocator', [
        ('SavedInstallDirectory', 1, registry_key, 'InstallDirectory', 18),
        ('SavedDesktopShortcut', 1, registry_key, 'Desktop', 18),
        ('SavedStartMenuShortcut', 1, registry_key, 'StartMenu', 18),
    ])
    msilib.add_data(db, 'AppSearch', [
        ('SAVEDINSTALLDIR', 'SavedInstallDirectory'),
        ('SAVEDDESKTOP', 'SavedDesktopShortcut'),
        ('SAVEDSTARTMENU', 'SavedStartMenuShortcut'),
    ])

    msilib.add_data(db, 'Component', components)
    msilib.add_data(db, 'Registry', markers)
    msilib.add_data(db, 'FeatureComponents', [('Application', row[0]) for row in components])
    msilib.add_data(db, 'File', files)
    msilib.add_data(db, 'Shortcut', [
        ('StartMenuShortcut', 'ProgramMenuFolder', 'TASKSC~1|Task Schedule',
         'StartMenuComponent', exe, None,
         'Open Task Schedule', None, 'ProductIcon.ico', 0, 1, 'INSTALLDIR'),
        ('DesktopShortcut', 'DesktopFolder', 'TASKSC~1|Task Schedule',
         'DesktopComponent', exe, None,
         'Open Task Schedule', None, 'ProductIcon.ico', 0, 1, 'INSTALLDIR'),
    ])
    msilib.add_data(db, 'RemoveFile', [
        ('RemoveAppFolder', next(row[1] for row in files if row[0] == ids['task_schedule.exe']),
         None, 'INSTALLDIR', 2),
    ])

    def wizard_page(name, heading, first, default, after_cancel=None):
        page = msilib.Dialog(db, name, 50, 50, 350, 188, 3,
                             'Task Schedule Setup', first, default, 'Cancel')
        page.text('Heading', 17, 15, 316, 24, 3, '{\\HeadingFont}' + heading)
        page.line('Divider', 0, 149, 350, 1)
        page.pushbutton('Cancel', 276, 160, 57, 17, 3, 'Cancel',
                        after_cancel or first).event('EndDialog', 'Exit')
        return page


    welcome = wizard_page('WelcomeDlg', f'Task Schedule {product_version}', 'Next', 'Next')
    welcome.text('Description', 17, 52, 315, 60, 3,
                 'This wizard installs Task Schedule for your Windows account. '
                 'Choose an installation folder and shortcuts on the next page.')
    welcome.pushbutton('Next', 211, 160, 57, 17, 3, 'Next >', 'Cancel').event('NewDialog', 'FolderDlg')

    folder = wizard_page('FolderDlg', 'Choose installation options', 'Path', 'Next')
    folder.text('Instructions', 17, 42, 315, 14, 3, 'Installation folder')
    folder.control('Path', 'PathEdit', 17, 58, 243, 18, 3, 'INSTALLDIR', None,
                   'Browse', None)
    folder.pushbutton('Browse', 270, 58, 63, 17, 3, 'Browse...', 'Desktop').event(
        'SpawnDialog', 'BrowseDlg')
    folder.text('ShortcutLabel', 17, 86, 315, 14, 3, 'Shortcuts')
    folder.checkbox('Desktop', 17, 102, 315, 16, 3, 'DESKTOPSHORTCUT',
                    'Create a desktop shortcut', 'StartMenu')
    folder.checkbox('StartMenu', 17, 121, 315, 16, 3, 'STARTMENUSHORTCUT',
                    'Add Task Schedule to the Start menu', 'Back')
    msilib.add_data(db, 'CheckBox', [('DESKTOPSHORTCUT', '1'), ('STARTMENUSHORTCUT', '1')])
    folder.pushbutton('Back', 154, 160, 57, 17, 3, '< Back', 'Next').event('NewDialog', 'WelcomeDlg')
    next_button = folder.pushbutton('Next', 211, 160, 57, 17, 3, 'Next >', 'Cancel')
    next_button.event('SetTargetPath', 'INSTALLDIR', ordering=1)
    next_button.event('NewDialog', 'ReadyDlg', ordering=2)

    browse = msilib.Dialog(db, 'BrowseDlg', 50, 50, 318, 211, 3,
                           'Choose a folder', 'Path', 'OK', 'Cancel')
    browse.control('Drive', 'DirectoryCombo', 15, 16, 219, 16, 393219, 'INSTALLDIR',
                   None, 'Up', None)
    browse.pushbutton('Up', 241, 16, 61, 16, 3, 'Up one level', 'Folders').event(
        'DirectoryListUp', '0')
    browse.control('Folders', 'DirectoryList', 15, 40, 287, 98, 3, 'INSTALLDIR', None,
                   'Path', None)
    browse.text('PathLabel', 15, 146, 286, 12, 3, 'Folder path')
    browse.control('Path', 'PathEdit', 15, 160, 287, 16, 3, 'INSTALLDIR', None, 'OK', None)
    ok = browse.pushbutton('OK', 177, 185, 57, 17, 3, 'OK', 'Cancel')
    ok.event('SetTargetPath', 'INSTALLDIR', ordering=1)
    ok.event('EndDialog', 'Return', ordering=2)
    cancel_browse = browse.pushbutton('Cancel', 245, 185, 57, 17, 3, 'Cancel', 'Drive')
    cancel_browse.event('Reset', '0', ordering=1)
    cancel_browse.event('EndDialog', 'Return', ordering=2)

    ready = wizard_page('ReadyDlg', 'Ready to install', 'Install', 'Install', after_cancel='Back')
    ready.text('LocationLabel', 17, 48, 315, 14, 3, 'Installation folder')
    ready.text('Location', 17, 65, 315, 26, 3, '[INSTALLDIR]')
    ready.text('Integration', 17, 99, 315, 40, 3,
               'Setup will register .tasks files with Windows and create the shortcuts you selected.')
    ready.pushbutton('Back', 154, 160, 57, 17, 3, '< Back', 'Install').event('NewDialog', 'FolderDlg')
    ready.pushbutton('Install', 211, 160, 57, 17, 3, 'Install', 'Cancel').event('EndDialog', 'Return')

    progress = msilib.Dialog(db, 'ProgressDlg', 50, 50, 350, 110, 1,
                             'Task Schedule Setup', 'Cancel', 'Cancel', 'Cancel')
    progress.text('Heading', 17, 15, 316, 24, 3, '{\\HeadingFont}Installing Task Schedule')
    progress.control('Progress', 'ProgressBar', 17, 58, 316, 12, 65537, None,
                     None, None, None).mapping('SetProgress', 'Progress')
    progress.pushbutton('Cancel', 276, 82, 57, 17, 3, 'Cancel', 'Cancel').event(
        'SpawnDialog', 'CancelDlg')
    cancel = msilib.Dialog(db, 'CancelDlg', 50, 50, 272, 90, 3,
                           'Task Schedule Setup', 'No', 'No', 'No')
    cancel.text('Question', 15, 20, 242, 20, 3, 'Cancel the installation of Task Schedule?')
    cancel.pushbutton('Yes', 132, 60, 55, 17, 3, 'Yes', 'No').event('EndDialog', 'Exit')
    cancel.pushbutton('No', 202, 60, 55, 17, 3, 'No', 'Yes').event('EndDialog', 'Return')
    msilib.add_data(db, 'InstallUISequence', [
        ('BlockDowngrade', 'NEWERVERSION AND NOT Installed', 201),
        ('RestoreInstallDirectory', 'SAVEDINSTALLDIR AND NOT INSTALLDIR', 401),
        *shortcut_defaults,
        ('WelcomeDlg', 'NOT Installed', 1230),
        ('ProgressDlg', 'NOT Installed', 1280),
    ])
    finish_dialog(db, 'ExitDialog', 'Task Schedule has been installed successfully.')
    finish_dialog(db, 'FatalError', 'Setup could not finish installing Task Schedule.')
    finish_dialog(db, 'UserExit', 'Task Schedule setup was cancelled.')

    cab.commit(db)
    db.Commit()
    del db


build_package(staged_msi)
staged_msi.replace(output)
staging.cleanup()
print(f'Packed {len(payload)} files in {output}')
