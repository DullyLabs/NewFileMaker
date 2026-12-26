# Iterate run, started 2026-12-26

N = 6 rounds. Asked for:
- Clean the app up properly.
- Turn the Finder toolbar button on from Settings; it must survive reinstalling.
- Right-clicking shows a clear New File Maker section, with new files and Make Annotatable PDF.
- 5 to 6 rounds: UI, one on speed with Gemini, one as a new user who isn't technical.

Test only in a Tart clone, never this Mac's Finder. The first real install is at the end of the run.

## Rounds

1. **Finder menu and toolbar.** The Services became one submenu from a Finder Sync extension, with a toolbar button switched in Settings and `./build.sh install`. See `before/` and `round-1/`.
2. **The three menus.** One order, a line saying where the file goes, named templates on top, an icon per type, and a right-click section that no longer goes missing. See `round-2/`.
3. **Settings and first launch.** General lists what to switch on and why, disks get the menus, and permissions are asked with a reason. See `round-3/`.

## Not yet tried

- The toolbar menu scrolls when its window is low on a small screen; Finder places it.
- In the Finder menus, a grey icon stays dark on a highlighted row: Finder drops the template flag.
- Letters typed right after picking a file type can be lost; 0.6 s later is fine.

## Unproven until the real Mac

- iCloud Drive and other cloud folders.
- macOS 27.3 (the VM is 27.0).
- Why New File Here was saved as off.
