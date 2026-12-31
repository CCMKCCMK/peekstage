# PeekStage

**Your agent is testing an app. Have you got your Mac back yet?**

![Without PeekStage the app under test jumps in front and swallows what you type. With it, the app runs on its own screen, an agent orders coffee there, and you keep writing.](docs/demo.gif)

<sub>A real recording, not sped up: real key presses, and an agent script clicking through Cua Driver. [Video](docs/demo.mp4) · [record it yourself](demo/record.sh)</sub>

Have you ever let an agent test a Mac app while you were working?

- **It pops up.** You fix one line, the agent rebuilds, the window jumps in your face. And again. And again.
- **It takes your keyboard.** Half of your sentence lands in the app under test.
- **It takes your mouse.** Many computer-use tools move the real pointer. You wait, hands off, watching.
- **You can't see what it does.** Hide the app, and you no longer know whether it is working or stuck.

PeekStage gives the agent **a screen of its own**, made only of software: no dongle, no VM. You get **a window onto it**. Look in when you like. Move your mouse into the picture and you are there; move out and you are back.

## Does it work?

A deliberately rude test app opens a window, then a second one, then pushes itself to the front ([try it](Tests/live.sh)):

| | started normally | `peekstage open` |
|---|---|---|
| First window on your screen | the whole time | never |
| Second window on your screen | the whole time | 1 to 2/100 s |
| Takes the front, and your keyboard | yes | no |

Measured on one MacBook with macOS 27.2. If an app is restarted by something other than `peekstage open`, it can flash for up to about 0.25 s.

## Install

Send this to your agent:

> Install PeekStage from https://github.com/CCMKCCMK/peekstage: read the README, run install.sh, then tell me which two switches I have to turn on. From now on, test Mac apps there.

Or do it yourself (macOS 14 or later, with Apple's command line tools; installing is [tested](https://github.com/CCMKCCMK/peekstage/actions/workflows/test.yml) on macOS 15 and 26, daily use on 27):

```bash
curl -fsSL https://raw.githubusercontent.com/CCMKCCMK/peekstage/main/install.sh | bash
```

It builds the app on your Mac in a few seconds and adds the `peekstage` command and a skill for Claude Code, Codex and others. You turn on PeekStage under **Accessibility** (to move windows) and **Screen Recording** (to show you the stage). `install.sh --uninstall` removes everything.

## Use

```bash
peekstage open Calculator     # starts on the stage
peekstage view                # look in; `view close` closes the window
peekstage put "My App"        # move a running app there; its new windows follow
peekstage shot stage.png      # a picture, for any agent
peekstage back                # everything back to your screen
peekstage login on            # start by itself when you sign in
```

Every answer is one line of JSON. `peekstage help` has the rest, and the [skill](skills/peekstage/SKILL.md) tells agents how to behave.

## Works with

PeekStage places windows. Clicking and typing is the job of your computer-use tool.

| Tool | |
|---|---|
| [Cua Driver](https://github.com/trycua/cua) | **Tested.** It works in the background, so your pointer never moves. Our recommendation. |
| Background tools: [OpenSkydive](https://github.com/Mars-CRM-Agent/OpenSkydive), [background-computer-use](https://github.com/actuallyepic/background-computer-use), [mac-cua](https://github.com/hyprcat/mac-cua) | Should work, since they address a window and not a screen. Not tested yet. |
| Skydive-style assistants such as [Opensky](https://github.com/saadkamal/opensky) | You can pick the display they watch. Those that use the real pointer will still take it. Not tested yet. |

Tried one? Please open an issue and tell us.

## Not the only one

- **Cua Driver has its own virtual display**, `agent_display`. It belongs to one agent session and has no window to look in. PeekStage stays until you turn it off, is shared by all your agents, sits where your pointer can't fall into it, and lets you reach in.
- **[Offstage](https://github.com/WUXM5/Offstage)** does much more: recording, parallel desktops, its own MCP server. Take it if you need those. PeekStage is the small one: about 1,200 lines you can read in one sitting, built on your own Mac.
- **[DeskPad](https://github.com/Stengo/DeskPad)** shows a virtual display in a window too, made for screen sharing.
- On Windows, look at **[Anode](https://github.com/skulitom/Anode)**.

## Good to know

- Mac only. It uses an undocumented part of macOS (`CGVirtualDisplay`), so a macOS update can break it.
- It is not a sandbox. Apps on the stage are your apps, with your files and your clipboard.
- Tests that need the real pointer or the front window (XCUITest, for example) still need them. `--allow-focus` lets an app have the front.
- Any program running under your account can use the `peekstage` command, and so take pictures of the stage. It never captures your own screens.
- Full-screen and minimized windows stay where they are.

## Thanks

To [Cua](https://github.com/trycua/cua), whose driver makes background computer use on the Mac practical, and whose issue tracker describes these problems better than we could. To [DeskPad](https://github.com/Stengo/DeskPad) for showing that a virtual display fits in a window. To [Offstage](https://github.com/WUXM5/Offstage) for the warning that a display on a hot corner switches that corner off.

MIT License. Not affiliated with Cua or OpenAI.
