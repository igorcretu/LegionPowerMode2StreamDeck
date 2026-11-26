<p align="center">
  <img src="docs/logo.png" width="128" alt="LegionPowerMode2StreamDeck logo" />
</p>

<h1 align="center">LegionPowerMode2StreamDeck</h1>

<p align="center">
  <b>Cycle your Lenovo Legion's power mode with one key press.</b><br/>
  Quiet → Balance → Performance, straight from your dock. No Lenovo Vantage. No Legion Toolkit. Not even installed.
</p>

<p align="center">
  <img alt="Windows 10/11" src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6?logo=windows&logoColor=white" />
  <img alt="StreamDock" src="https://img.shields.io/badge/StreamDock-Ajazz%20%2F%20Mirabox-8b5cf6" />
  <img alt="Lenovo Legion" src="https://img.shields.io/badge/Lenovo-Legion-e11d48" />
  <img alt="One-time setup" src="https://img.shields.io/badge/setup-one%20UAC%20prompt%2C%20once-f59e0b" />
</p>

<p align="center">
  <img src="docs/hero.png" width="640" alt="One key cycling through Quiet, Balance and Performance, plus the Connecting, Setup needed and Error states" />
</p>

---

## ✨ Features

- ⚡ **One key, three modes.** Press to jump to the next power mode. The key changes instantly, then confirms (or reverts with an alert) once the hardware answers.
- 🔄 **Always tells the truth.** It polls quietly in the background, so if you change the mode some other way (Fn+Q, Vantage), the key catches up on its own.
- 🧩 **No third-party apps.** Talks to the same firmware interface Lenovo's own apps use. Nothing else needs to be installed or running.
- 🔐 **One UAC prompt, ever.** An elevated helper is set up once and reused silently forever after.
- ♻️ **Self-healing.** If the helper is not running when you press the key, the plugin relaunches it and retries, without another prompt.
- 🧭 **Obvious when something is off.** A dedicated icon tells you whether it is still connecting, needs the one-time setup, or hit a real error.

---

## 🤔 Why this exists

Every Lenovo power-mode tool (Vantage, Legion Toolkit, the Fn+Q on-screen display) is ultimately a thin wrapper around one WMI class Lenovo ships in firmware: `LENOVO_GAMEZONE_DATA`. This plugin calls that interface itself instead of shelling out to another app's CLI, which means:

- **Zero dependency on Lenovo Legion Toolkit.** Do not want it installed, running in the background, or its CLI integration toggled on? You need none of it.
- **No polling a foreign process.** The old approach spawned an external executable on every check. This one talks to a tiny purpose-built helper over a local named pipe: lighter, and one less moving part to break when someone else's app updates.
- **Self-healing.** If the helper is not running when a request comes in, the plugin quietly relaunches it and retries.

---

## 🎛️ What the key shows

| State | Icon | Meaning |
|---|---|---|
| 🔵 **Quiet** | blue bolt, 1 bar | Fans low, thermals relaxed |
| 🟢 **Balance** | green bolt, 2 bars | The everyday middle ground |
| 🟠 **Performance** | orange bolt, 3 bars | Full send |
| ⚪ **Connecting** | slate ring | Polling the laptop right after the key appears |
| 🟡 **Setup needed** | amber gear | The one-time helper install has not run yet (see below) |
| 🔴 **Error** | red triangle | Something is actually wrong, check the helper task |

---

## 🚀 Installation

**Requirements**

- A Lenovo Legion laptop (or any Lenovo model exposing `LENOVO_GAMEZONE_DATA`, which most Legion / IdeaPad Gaming / LOQ models do)
- Windows, with your account in the local **Administrators** group (needed once, for setup)
- The [Ajazz / Mirabox StreamDock](https://www.hotspottek.com/) software

**Steps**

1. Download or clone this repo.
2. Copy the `com.igorcretu.legion.powermode.sdPlugin` folder into your StreamDock plugins directory:

   ```text
   %APPDATA%\HotSpot\StreamDock\plugins\
   ```

3. **Run the one-time setup** (below). This is the only manual step.
4. Restart StreamDock.
5. The **Legion Power Mode** action appears in the action list.

### 🔐 One-time setup (about 10 seconds, one UAC prompt)

Reading and writing `LENOVO_GAMEZONE_DATA` needs administrator privileges, whether Lenovo's own apps do it or this plugin does. Rather than asking Windows for permission on every press, the plugin sets up a tiny **elevated helper** once and reuses it silently from then on.

Right-click `helper/install-task.ps1` → **Run with PowerShell as Administrator** (or run it from an elevated prompt). It will:

1. Register a Windows Scheduled Task that runs `helper.ps1` with the **Run with highest privileges** flag
2. Start it immediately

That is the only elevated step, ever. From then on:

- The helper sits listening on a local named pipe (`\\.\pipe\igorcretu-legion-powermode`)
- The (non-elevated) StreamDock plugin talks to it over that pipe for every get and set
- If the helper is not running for any reason, the plugin silently re-triggers the scheduled task. Because it is registered with highest privileges, Windows launches it elevated **without another prompt**

If you skip this step the key shows the amber gear instead of failing mysteriously, so it is obvious what to do.

---

## 🧠 How it works

```mermaid
flowchart LR
    SD["StreamDock<br/>(unprivileged)"] -- WebSocket --> P["plugin/index.js<br/>Node 20"]
    P -- "named pipe<br/>GET / SET 1-3" --> H["helper/helper.ps1<br/>(elevated, Scheduled Task)"]
    H -- WMI --> F["LENOVO_GAMEZONE_DATA<br/>root\WMI, firmware"]
```

- `plugin/index.js` is a small Node process (StreamDock's bundled Node 20 runtime). It speaks the StreamDock WebSocket protocol and forwards `GET` / `SET <mode>` over the pipe.
- `helper/helper.ps1` is the only piece that touches WMI. It calls `GetSmartFanMode` / `SetSmartFanMode` on `LENOVO_GAMEZONE_DATA`, the exact calls Lenovo's own software makes, and answers over a named pipe whose ACL lets your normal, non-elevated session connect.
- Mode values follow Lenovo's own convention: `1 = Quiet`, `2 = Balance`, `3 = Performance`.

### 🛡️ What the helper will and will not do

- It only understands `GET` and `SET 1`, `SET 2`, `SET 3`. Anything else is answered with an error and ignored.
- It serves one client at a time and gives up on a silent client after 2 seconds, so a stuck connection cannot lock it up.
- It keeps a single pipe instance open for its whole life, so quick back-to-back requests never find a gap with no pipe.
- The pipe is open to authenticated users on your PC (that is what lets your non-elevated session reach it), the same approach Lenovo Legion Toolkit uses for its own pipe. The most any client can do is read or change the power mode.

---

## 🩺 Troubleshooting

<details>
<summary><b>Stuck on the amber gear</b></summary>

The scheduled task is not installed. Run `helper/install-task.ps1` as Administrator.
</details>

<details>
<summary><b>Stuck on the red triangle</b></summary>

The task exists but something keeps failing. Open Task Scheduler, find `IgorCretu-LegionPowerModeHelper`, and check its last run result. Also confirm your laptop really exposes `LENOVO_GAMEZONE_DATA`. This command from an elevated PowerShell should return data, not an error:

```powershell
Get-CimInstance -Namespace root\WMI -ClassName LENOVO_GAMEZONE_DATA
```

The red triangle also appears if the laptop is in **Custom** mode (a Legion-specific mode outside Quiet, Balance and Performance). Switch to one of the three and the key recovers.
</details>

<details>
<summary><b>I moved the plugin folder</b></summary>

Run `install-task.ps1` again. The task's action points at the folder it was installed from.
</details>

<details>
<summary><b>Uninstalling</b></summary>

Delete the plugin folder and remove the scheduled task from an elevated PowerShell:

```powershell
Unregister-ScheduledTask -TaskName "IgorCretu-LegionPowerModeHelper" -Confirm:$false
```
</details>

---

## 🙏 Credits

Uses the firmware interface Lenovo exposes as `LENOVO_GAMEZONE_DATA`, and the same named-pipe ACL approach as [Lenovo Legion Toolkit](https://github.com/BartoszCichecki/LenovoLegionToolkit). Part of a small family of StreamDock plugins by the same author:
[Device Battery](https://github.com/igorcretu/DeviceBattery2StreamDeck-) and
[Sonar2StreamDeck](https://github.com/igorcretu/Sonar2StreamDeck).

## License

MIT
