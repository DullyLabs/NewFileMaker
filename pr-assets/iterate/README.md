# Iterate run, started 2026-12-26

N = 6 rounds. Asked for:
- Clean the app up properly.
- Turn the Finder toolbar button on from Settings; it must survive reinstalling.
- Right-clicking shows a clear New File Maker section, with new files and Make Annotatable PDF.
- 5 to 6 rounds: UI, one on speed with Gemini, one as a new user who isn't technical.

Test only in a Tart clone, never this Mac's Finder. The first real install is at the end of the run.

## Rounds

1. **Finder menu and toolbar.** The Services became one submenu from a Finder Sync extension, with a toolbar button switched in Settings and `./build.sh install`. See `before/` and `round-1/`.

## Not yet tried

- The first new file isn't named, because the permission prompt hides behind Finder and gives no reason.
- The menu gets cut off on small screens.
- The menu doesn't say which folder the file goes into.
- First launch is bare: a menu in the corner, then prompts.
- External drives have no right-click section.
- Letters typed right after picking a file type can be lost; 0.6 s later is fine.

## Unproven until the real Mac

- iCloud Drive and other cloud folders.
- macOS 27.3 (the VM is 27.0).
- Why New File Here was saved as off.
