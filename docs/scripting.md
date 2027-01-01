# Scripting

[Back to the README](../README.md)

The running app accepts commands, so a script, a shortcut or another tool can drive it:

```bash
/Applications/Lappet.app/Contents/MacOS/Lappet --send open:notes
```

| Command | Effect |
| --- | --- |
| `open` | Opens the panel on Home. |
| `open:home`, `open:tray`, `open:clipboard`, `open:notes`, `open:timer`, `open:sessions`, `open:health`, `open:mac` | Opens that workspace (the last three only while they are on in Settings). |
| `close` | Closes the panel. |
| `toggle` | Opens or closes it. |
| `timer:10` | Starts a 10 minute timer. |
| `timer:10:Tea` | The same, named Tea. |
| `awake`, `awake:on`, `awake:off` | Switches, starts or ends keeping the Mac awake. |
| `connect:calendar`, `connect:reminders` | Starts the matching permission request. |
| `preview:headphones`, `preview:charging` | Shows that live indicator for a few seconds, to see how it looks. |
| `preview:session` | In demo mode, shows the indicator of a waiting Claude Code session. |
| `preview:break` | Shows the break reminder beside the notch. |
| `preview:timer` | Starts a real five second timer, so you see the countdown and then the panel that opens with a sound when it ends. |
| `quit` | Quits Lappet. |

Under the hood `--send` posts a distributed notification named `lappet.command` with the command
as its object. Any program running as you on this Mac can send one.
