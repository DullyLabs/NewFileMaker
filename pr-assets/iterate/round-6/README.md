# Round 6: final fixes

Shots from a macOS 27.0 Tart VM, before on the left.

- 01: ⌃Space, ⌘1, name, Return, 0.5 s apart. Before, every other press was lost.
- 02: a six-column table in the iPad PDF

| Time between files | Before | After |
|---|---|---|
| 0.5 s, names right | 9 of 30 | 30 of 30, 29 of 30 |
| 1 s, names right | 12 of 20 | 19 of 20, 20 of 20 |

After, every press made a file. The two misses stayed `Untitled`: the VM's Finder, taking 1 to 3 s to open a name, never selected the new file.

The shortcut pressed before a name field opens is held, with all typed after it, and typed into the next menu.

After review: a Desktop file behind a window was never named (0 of 45), so that window now goes to the Desktop; an ignored Return is pressed again; a queued ⌃Space keeps ⌘Tab working, and a dismissed menu drops its keys. Fast run in a busier VM: 21–25 of 30, unfixed build 21–22.
