# Phase 9.3 device pass - results (Moto G45, 2026-12-08)

Debug build on `feat/offline-cache`. Screenshots in this folder show Iris only.

| Step | Result |
| --- | --- |
| 1. Sync now, "Last synced" | Passed (`02-settings.png`, `03-syncing-label.png`) |
| 2. Airplane mode, saved copy with the offline line | Passed for the default profile's chat list, an old long chat, Scheduled and Settings (`05`, `07`, `08`). Second profile: the list shows the wrong chats (finding 8). Not checked: a chat with images (saved files were 0 B), Displays, Tasks. |
| 3. Offline writes, force-stop, reconnect | Passed after three fixes: new-chat bar (`cfca980`), retry counts as offline (`6d1955d`), list refresh after the queue flushes (`015aa96`). Queue empty within a minute; A renamed, B created with its message and auto-title, C deleted. The Hermes web UI order check was not done before B was deleted. |
| 4. Server stopped mid-reply | Passed: "Server Offline" marker within 30 s, reply continued after the restart, both markers still there after a cold start and reopen (`09-server-offline-marker.png`). The server's own restart loop afterwards is not an Iris fault. |

Fixes made during the pass: `b775ae0`, `cfca980`, `6d1955d`, `015aa96` (plus the earlier finding 1 and 3 fixes).

Open findings, all for CB7: 4 cold-start "unauthenticated" flash; 5 saved chats about 463.5 MB against a file-only 500 MB cap; 6 header says "Ready" offline and Scheduled toggles look enabled; 7 search results still list a deleted chat until the search is run again; 8 offline profile switch to "ananta" shows the default profile's list and count (836) instead of its own 27; 9 with saved searches present, home shows them instead of the chat list.
