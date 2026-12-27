# Iterate run, started 2026-12-26

N = 6 rounds. Asked for:
- Clean the app up properly.
- Turn the Finder toolbar button on from Settings; it must survive reinstalling.
- Right-clicking shows a clear New File Maker section, with new files and Make Annotatable PDF (now Make PDF for iPad).
- 5 to 6 rounds: UI, one on speed with Gemini, one as a new user who isn't technical.

Test only in a Tart clone, never this Mac's Finder. The first real install is at the end of the run.

## Rounds

1. **Finder menu and toolbar.** The Services became one submenu from a Finder Sync extension, with a toolbar button switched in Settings and `./build.sh install`. See `before/` and `round-1/`.
2. **The three menus.** One order, a line saying where the file goes, named templates on top, an icon per type, and a right-click section that no longer goes missing. See `round-2/`.
3. **Settings and first launch.** General lists what to switch on and why, disks get the menus, and permissions are asked with a reason. See `round-3/`.
4. **Speed.** Settings is built on first use and its timer stops with the window. See `round-4/`.
5. **A complete beginner.** Finder access off says where the switch is, new files are named in place, and there is an Uninstall button. See `round-5/`.
6. **Final fixes.** No ⌃Space press is lost, an upgrade restarts Finder once, the build stops without its certificate, tables stay readable, and plainer wording. See `round-6/`.

All six rounds are done, and N was reached. Installed on the real Mac (macOS 27.3) on 2026-12-27: Finder restarted once, the dragged button was swapped for the new one, and the menu extension is on. The screen was locked, so the menus and permissions there are not yet seen working.

## Declined

- Switches look grey behind an alert: they keep their positions, and macOS draws every inactive window that way.
- ⌘T does nothing while Add to Templates is off: by design.
- Open at login lost on moving to `/Applications`: not reproduced. On and off both carried over, and on survived a restart.
- Footnotes and math in the iPad PDF: out of scope.

## Not yet tried

- The toolbar menu scrolls when its window is low on a small screen; Finder places it.
- In the Finder menus, a grey icon stays dark on a highlighted row: Finder drops the template flag.
- A table too wide even with whole words (about ten columns) shrinks its whole PDF a little.
- Letters typed right after picking a file type from the right-click menu can be lost; 0.6 s later is fine. After ⌃Space none are.

## Unproven until the real Mac

- iCloud Drive and other cloud folders.
- The menus on macOS 27.3 (the VM is 27.0).
- Why New File Here was saved as off.
- The signing check with a locked keychain.
- Uninstall while Finder is busy copying, and a right-clicked folder in list or column view.
