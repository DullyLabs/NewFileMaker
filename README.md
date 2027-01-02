# New File Maker

Makes new files in Finder. Right-click and choose New File Maker, or press ⌃Space and ⌘1, then type a name and press Return. To type straight away, switch on Name new files right away in Settings; without it, press Return first.

![Menu](screenshot.png)

Every menu says where the file will go, under New in “Folder”: the folder open in the front Finder window, or inside the selected folder, or beside the selected file. It lands there, selected, without a second window: the Desktop's files stay on the Desktop (a window showing something else goes there to name one), and a right-clicked folder opens in the window you're in. If `Untitled.txt` already exists you get `Untitled 2.txt`, and so on. Shell scripts start with a `#!/bin/zsh` line and are already executable. Pages files are blank documents.

The right-click menu works on a file, a folder, several files, and the empty space of a window or the Desktop. On a folder, new files go inside it; on a file, beside it. The Finder toolbar button shows the same list for what is selected, plus Settings. Recents and searches have no folder: there, right-click a file, or use ⌃Space, which offers the Desktop. In iCloud Drive the button can't tell the folder until you pick something, so it says New in Selected or Open Folder. In Recents, with nothing selected, picking a file type opens the ⌃Space menu.

External drives work like any folder; Finder shows the app's icon beside them in its sidebar. Finder hides the right-click menu in iCloud Drive and other cloud folders. There, right-click a file or folder and choose New File Maker… near the bottom, use the toolbar button, or press ⌃Space. Other folders show that item too, under the usual menu.

Copy Full Path is its own right-click item on files and folders everywhere, iCloud Drive included, and so is Convert to iPad PDF on Markdown files (in ordinary folders it is also right above New File Maker). Both, and New File Maker…, are macOS Services: hide them in System Settings > Keyboard > Keyboard Shortcuts > Services.

## Shortcuts

| Where | Press | What it does |
|---|---|---|
| Finder | ⌃Space | Opens the menu, or closes it |
| Mail | ⌃Space | Saves each selected email as a PDF in the folder open in Finder |
| Menu | ⌘1 to ⌘9, ⌘0 | Makes the first ten file types, in the order set in Settings. Arrow keys and Return reach the rest |
| Menu | ⌥⌘1 to ⌥⌘9, ⌥⌘0 | Makes a copy of one of your first ten templates, listed above the types by name |
| Menu | ⌘C, ⌘N, ⌘T | Copies the selected files' full paths or names, or adds them to your templates |
| Menu | ⌘P | Converts each selected Markdown file to an iPad PDF, next to it |
| Menu | ⌘S | Saves the emails selected in Mail as PDFs, while Mail is open |
| Menu | ⌘O, ⌘, | Opens the templates folder, or Settings |
| Settings | ⌘1 to ⌘4 | Switches tabs |
| Settings | ↑ ↓, Space, Esc | Moves between rows, changes one, closes the window |
| Settings | ⌘Q | Quits |

## iPad PDFs

Right-click a Markdown file and choose Convert to iPad PDF (or select it, press ⌃Space, then ⌘P) to get a PDF with a wide right margin and loose lines, for writing on with Apple Pencil. Pages are the size of an 11-inch iPad screen. `Notes.md` becomes `Notes.pdf`, next to it. Doing it again makes `Notes 2.pdf`, so handwriting is never overwritten. The code is in `CustomFileTypes/AnnotatablePDF.swift`.

## Settings

- General: switch on what the app needs, add or remove the Finder toolbar button (this restarts Finder, unless it is busy copying), change ⌃Space, stop naming files right away, stop opening at login, uninstall, or quit.
- File Types: switch types on or off, and put them in the order you want ⌘1, ⌘2 and so on. CSS, JavaScript, TypeScript, SQL, XML and YAML start switched off.
- Right-Click Menu: choose whether Copy Name and Add to Templates appear.
- Templates: add your own files, and the menu makes copies of them. A removed one goes to the Trash; ⌘Z brings it back, numbered if the name has been taken since. `Invoice.numbers` gives `Invoice.numbers`, then `Invoice 2.numbers`. They are kept in `~/Library/Application Support/NewFileMaker/Templates`.

## Install

You need Xcode.

```sh
./build.sh install
```

This puts `NewFileMaker.app` in `/Applications`, opens it, deletes the repo's build and the `~/Code/NewFileMaker-run` copy, and unregisters any other copy. Its window lists what to switch on and why. Turn On, for the right-click menu, also adds the button to Finder's toolbar. It all stays through later installs. Opening the app again brings that window back (from Mail, it saves the selected emails). A button you dragged into the toolbar from an older version is swapped for the new one, with the same Finder restart.

macOS asks for these, each when you press Allow or first need it:

- Control of Finder, to find out which folder you're in.
- Control of Mail, the first time you save emails as PDFs.
- Device Control and Data Access (called Accessibility before macOS 27), to press Return on a new file so you can type its name. Without it, the file is selected and you press Return yourself.

It may also ask before making a file on your Desktop, in Documents or Downloads, or on another drive.

## Uninstall

Open New File Maker and click Uninstall… at the bottom of General. It leaves Finder (menu and toolbar button) and your login items, and moves to the Trash. Quit only stops it until you next use it. Your templates and settings stay.

If you trashed it some other way and a blank button is left in Finder's toolbar, choose View > Customize Toolbar and drag it off.
