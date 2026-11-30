# MenuTasks
 
A tiny macOS menu bar task list that nags you about pending tasks after 6 PM, so you don't forget what you were told.
 
## Features
 
- Menu bar icon (checklist) with a pending-task count, visible on every desktop/Space
- Click to add, complete, delete, and clear tasks
- Checked tasks stay in the list until **Clear completed**, which moves them to History
- **History** (button at the bottom) opens a separate page of cleared tasks, kept for 30 days
- Subtasks: click **+** on a task to add one, and the chevron to expand or collapse. Progress shows as `2/3`
- Checking a task checks all its subtasks, and checking the last subtask completes the task
- Count turns **red** after 6 PM while tasks are pending
- After 6 PM:
  - Notification every 15 minutes while tasks are pending
  - Notification when you lock the screen or the Mac sleeps
  - Task list pops open when you unlock or wake the Mac
  - A dialog listing pending tasks on shutdown, restart, or log out
- Tasks are saved locally and survive restarts
## Limitations
 
macOS does not let apps block lid close or screen lock, so those events get a notification rather than a hard block. Shutdown, restart, and logout can be delayed only by the dialog the app shows.
 
## Requirements
 
- macOS 13 or later
- Xcode Command Line Tools: `xcode-select --install`
## Build and run
 
```bash
chmod +x build.sh
./build.sh
open MenuTasks.app
```
 
No restart is needed. The icon appears in the menu bar right away. If your menu bar is crowded, the icon may be hidden behind other icons.
 
## Start at login
 
System Settings → General → Login Items → add `MenuTasks.app`.
 
## Notifications
 
Allow notifications for MenuTasks when macOS asks, or enable them in System Settings → Notifications → MenuTasks.
 
## Configuration
 
In `main.swift`:
 
| Setting | Default | Meaning |
|---|---|---|
| `lateHour` | `18` | Hour (24h) after which reminders start |
| Nag interval | every 15 min | The `m % 15 == 0` check in the timer |
| `historyRetentionDays` | `30` | How long cleared tasks stay in History |
 
Rebuild with `./build.sh` after changing anything.
 
## Testing
 
Set `lateHour` to `0`, rebuild, add a task, then lock with Ctrl+Cmd+Q. You should get a notification, and the task list should open when you unlock. Set it back to `18` when done.
 
## Data location
 
```
~/Library/Application Support/MenuTasks/tasks.json
~/Library/Application Support/MenuTasks/history.json
```

Delete these files to reset tasks and history. Entries older than 30 days are removed when the app starts, and while it stays open.
 
## Troubleshooting
 
- **No icon:** check Activity Monitor for "MenuTasks", or run `./MenuTasks.app/Contents/MacOS/MenuTasks` in Terminal to see errors.
- **Blocked by macOS:** System Settings → Privacy & Security → Open Anyway.
- **No notifications:** check the Notifications settings above, and remember reminders only fire after `lateHour`.
## Uninstall
 
Quit from the menu bar popover, delete `MenuTasks.app`, and remove the data folder above.
 
