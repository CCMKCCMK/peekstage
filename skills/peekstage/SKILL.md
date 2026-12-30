---
name: peekstage
description: Run and test Mac apps on a separate virtual screen, so no window pops up in front of the user. Use before opening, clicking through, screenshotting or UI-testing any Mac app or simulator on a Mac somebody is using, and whenever the user says that windows keep popping up or their mouse or keyboard is taken.
---

# PeekStage

A second screen that exists only in software. Apps you test go there, and the user can watch in a window. PeekStage places windows; you click and type with your own computer-use tool (Cua Driver works well).

## Do this

1. `peekstage status`. If the command is missing, tell the user how to install it: https://github.com/CCMKCCMK/peekstage
2. If `missing_permissions` is not empty: `peekstage setup`, then ask the user to turn on PeekStage in System Settings. Never click those switches yourself. Then `peekstage off; peekstage on`.
3. `peekstage open <app> [files] [-- arguments]`. The app starts hidden, moves and only then shows itself. The answer has its `pid` and windows.
4. Work on it by `pid` and window with your tool, in background mode. For a look without another tool: `peekstage shot /tmp/stage.png`. One pixel is one point; add the `x` and `y` of the answer to get screen coordinates.
5. When done: quit what you started, or `peekstage back <app>`. Leave the stage on; the next task can use it.

Every answer is one line of JSON. `"ok": false` comes with an `error` that says what to do.

## Rules

- `open` for apps you start. `put` moves an app that already runs, together with the user's windows in it: ask first, or take one window with `--title`.
- Windows the app opens later follow by themselves, also after it is started again. Your build script can start the app as often as it likes once `peekstage open` was called for it.
- An app on the stage that jumps to the front loses the keyboard again at once. If a test needs the app in front, use `--allow-focus` and tell the user.
- Do not move the real pointer to the stage. If your tool can only use the real pointer, ask the user first.
- Browsers: start a separate profile, for example `peekstage open "Google Chrome" -- --user-data-dir=/tmp/test-profile`. This only works while Chrome is not running; otherwise use your browser tool's own isolated profile and `put` its pid.
- Full screen and minimized windows cannot be moved.

## With Cua Driver

Use `launch_app` only for apps already on the stage. After `peekstage open`, call `get_window_state` with the returned `pid`, then `click`, `type_text` and so on as usual; coordinates inside a window do not change. PeekStage replaces `agent_display` here: do not create a second display.
