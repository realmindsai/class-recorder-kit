# Class recorder kit

Read [NOTICE.md](NOTICE.md) first. It says what the recorder records and why: it lets Dennis see what you are doing in OpenCode while you work, so Dennis can message you on Discord with help in the moment.

## Windows: one-step install

Get your key first: join a team on the class Discord, then DM the class bot the word `key`. Lost it? DM the bot `new key`. Then do **one** of these:

- **Paste one line.** Press the Windows key, type `PowerShell`, click **Windows PowerShell** (not "Run as administrator"), paste this and press Enter:

  ```
  irm https://raw.githubusercontent.com/realmindsai/class-recorder-kit/main/install.ps1 | iex
  ```

- **Or download.** Download https://github.com/realmindsai/class-recorder-kit/archive/refs/heads/main.zip, right-click it, choose **Extract All**, open the new folder and double-click `install.bat`. If Windows says it protected your PC, click **More info**, then **Run anyway**.

The installer sets up Node.js (if you need it), OpenCode 1.18.31, your key, the class settings (`opencode.json`), the class recorder, a `class` folder with `Start-OpenCode.bat`, and a desktop shortcut. It is safe to run again: it fixes whatever is missing.

**Done when:** you type `hello` in OpenCode, it answers, and Dennis sees your name.

## Manual install (macOS, Linux, or if the installer fails)

### 1. Install OpenCode 1.18.31

This exact version is the one the recorder was tested with. It needs Node.js (https://nodejs.org, the LTS version).

```
npm install -g opencode-ai@1.18.31
opencode --version
```

### 2. Get the kit

Download https://github.com/realmindsai/class-recorder-kit/archive/refs/heads/main.zip and unzip it.

### 3. Install the recorder

Copy **both** `class-recorder.js` and the `class-recorder` folder into your OpenCode plugins folder. Create the folder if it doesn't exist.

- macOS and Linux: `~/.config/opencode/plugins/`
- Windows: `%USERPROFILE%\.config\opencode\plugins\`

Tell git your name, the way you want Dennis to see it:

```
git config --global user.name "Your Name"
```

Copy `opencode.json` into `~/.config/opencode/` (Windows: `%USERPROFILE%\.config\opencode\`) and set your key as the environment variable `OPENROUTER_API_KEY`.

Close OpenCode, open it again from your class folder, and type `hello`. On Windows, put `Start-OpenCode.bat` in your class folder and double-click it: OpenCode then starts in that folder.

**Done when:** Dennis sees your name.

**To remove it:** delete `class-recorder.js` and the `class-recorder` folder from the plugins folder.
