# Round 4: speed

Another model's speed commit (dc2a7ae, not merged) was measured by an independent review. Only two changes were kept, written by hand.

| What | Before | After |
|---|---|---|
| Work at a background launch (review) | about 131 ms more | Settings and the main menu not built |
| Same, rerun in a macOS 27.0 VM with the review's harness, median of 5 | 117 ms | 0.8 ms |
| Idle wakeups over 10 s, app in the VM, Settings closed | 1 s timer ran and skipped | 0 |

Kept:

- Settings and the main menu are built on first use.
- Settings' one-second timer runs only while its window is open.

Dropped:

- The AppleScript cache: two overlapping scripts can hang the app for good.
- Icon and symbol caches, faster rename polling: under 11 ms saved, for much more code.

Today's code can overlap too (⌃Space while a new file waits to be named), and it is harmless: each call makes its own script on the main thread, and with naming on, the key is held back from the shortcut. Five tries in the VM left five correctly named files and a working menu.
