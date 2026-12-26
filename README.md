# New File Maker

Makes new files in Finder without touching the mouse. Press ⌃Space in Finder, press ⌘1, type a name, press Return.

![Menu](screenshot.png)

Every menu says where the file will go, under New in “Folder”: the folder open in the front Finder window, or inside the selected folder, or beside the selected file. It lands there with its name ready to type over. If `Untitled.txt` already exists you get `Untitled 2.txt`, and so on. Shell scripts start with a `#!/bin/zsh` line and are already executable. Pages files are blank documents.

Or right-click in Finder and choose New File Maker: on a file, a folder, several files, or the empty space of a window or the Desktop. On a folder, new files go inside it; on a file, beside it. The Finder toolbar button shows the same list for what is selected, plus Settings. Recents and searches have no folder: there, right-click a file, or use ⌃Space, which offers the Desktop. Where the button can't tell the folder, as in Recents, it shows New File…, which opens the ⌃Space menu.

External drives work like any folder; Finder shows the app's icon beside them in its sidebar. Finder hides the right-click menu in iCloud Drive and other cloud folders. There, press ⌃Space.

## Shortcuts

| Where | Press | What it does |
|---|---|---|
| Finder | ⌃Space | Opens the menu, or closes it |
| Mail | ⌃Space | Saves each selected email as a PDF in the folder open in Finder |
| Menu | ⌘1 to ⌘9, ⌘0 | Makes the first ten file types, in the order set in Settings. Arrow keys and Return reach the rest |
| Menu | ⌥⌘1 to ⌥⌘9, ⌥⌘0 | Makes a copy of one of your first ten templates, listed above the types by name |
| Menu | ⌘C, ⌘N, ⌘T | Copies the selected files' full paths or names, or adds them to your templates |
| Menu | ⌘P | Makes an annotatable PDF of each selected Markdown file, next to it |
| Menu | ⌘S | Saves the emails selected in Mail as PDFs, while Mail is open |
| Menu | ⌘O, ⌘, | Opens the templates folder, or Settings |
| Settings | ⌘1 to ⌘4 | Switches tabs |
| Settings | ↑ ↓, Space, Esc | Moves between rows, changes one, closes the window |
| Settings | ⌘Q | Quits |

## Annotatable PDFs

Right-click a Markdown file and choose New File Maker > Make Annotatable PDF (or select it, press ⌃Space, then ⌘P) to get a PDF with a wide right margin and loose lines, for writing on with Apple Pencil. Pages are the size of an 11-inch iPad screen. Doing it again makes `Notes 2.pdf`, so handwriting is never overwritten. The code is in `CustomFileTypes/AnnotatablePDF.swift`.

## Settings

- General: switch on what the app needs, add or remove the Finder toolbar button (this restarts Finder, unless it is busy copying), change ⌃Space, stop naming files right away, stop opening at login, or quit.
- File Types: switch types on or off, and put them in the order you want ⌘1, ⌘2 and so on. CSS, JavaScript, TypeScript, SQL, XML and YAML start switched off.
- Right-Click Menu: choose which of Copy Full Path, Copy Name, Add to Templates and Make Annotatable PDF appear.
- Templates: add your own files, and the menu makes copies of them. A removed one goes to the Trash; ⌘Z brings it back, numbered if the name has been taken since. `Invoice.numbers` gives `Invoice.numbers`, then `Invoice 2.numbers`. They are kept in `~/Library/Application Support/NewFileMaker/Templates`.

## Install

You need Xcode.

```sh
./build.sh install
```

This puts `NewFileMaker.app` in `/Applications`, opens it and removes other copies. Its window lists what to switch on and why. It all stays through later installs. Opening the app again brings that window back (from Mail, it saves the selected emails). A button you dragged into the toolbar from an older version is swapped for the new one by itself.

macOS asks for these, each when you press Allow or first need it:

- Control of Finder, to find out which folder you're in.
- Control of Mail, the first time you save emails as PDFs.
- Device Control and Data Access (called Accessibility before macOS 27), to press Return on a new file so you can type its name. Without it, the file is selected and you press Return yourself.

It may also ask before making a file on your Desktop, in Documents or Downloads, or on another drive.
