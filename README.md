# T3 Quota Widget

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-555)
![Python 3 standard library](https://img.shields.io/badge/python-3%20stdlib-3776AB?logo=python&logoColor=white)

Native macOS desktop widgets for the Claude, Codex and Antigravity accounts you use in [T3 Code](https://t3.codes). Each widget shows how much quota is left and whether it will last until the next reset. If you also run [ComputAI](https://github.com/Sean-Hawks/computai), the widgets add what your usage would cost at API prices and how your machines are doing.

The background app reads data T3 Code already has. Clicking a widget requests a refresh silently. Account warnings and setup instructions stay on the cards. Only cards that explicitly offer to open T3 Code or the ComputAI download page take you there. There is no menu bar item or status dialog.

![Every widget, rendered from the widget code with synthetic accounts](docs/preview.png)

<sub>Rendered from the shipping SwiftUI views with synthetic accounts and machines, not live data. Regenerate with `python3 scripts/previews.py`.</sub>

## Contents

- [Highlights](#highlights)
- [Widgets](#widgets)
- [Install](#install)
- [Where the numbers come from](#where-the-numbers-come-from)
- [When data goes stale](#when-data-goes-stale)
- [Configuration](#configuration)
- [Privacy](#privacy)
- [Troubleshooting](#troubleshooting)
- [Development](#development)
- [Remove](#remove)
- [License](#license)

## Highlights

- **Every account at a glance.** Shows each account's 5-hour, weekly and model-specific windows, its plan name, the time left until each window resets, and its Codex reset credits.
- **Pace, not just percent.** Limit Pace projects each window from its start and warns you when the current rate would use it up before it resets.
- **Repairs itself.** When T3 stops refreshing, the app asks it to refresh. When T3 can't read an account but a usage hub (such as CLI Proxy) can, the hub fills in. When nothing can refresh an account, the card says why.
- **Costs and machines.** With ComputAI, the widgets add spend and token counts at API prices, a 14-day trend, spend per computer, and live CPU, GPU, memory and power for each machine.
- **Native and private.** The widgets are sandboxed SwiftUI widgets. They read one trimmed snapshot and never see credentials, prompts or project names.
- **Bilingual.** The widgets follow the macOS language: Traditional Chinese or English.

## Widgets

| Widget | Sizes | Source | Shows |
|---|---|---|---|
| **Limit Pace** | medium, large | T3 Code | For each account, whether each window runs out before it resets at the current pace. Medium shows each account's most urgent window, with **+2** when two more also run out early. Large puts the most urgent account first and shows a bar for each quota window, including windows with no forecast. Each account header on the large list shows the local reset date, time and countdown for the most urgent window, or the next scheduled reset if none is at risk. The footer lists reset credits by account, including zero when reported. An account that can't be read stays listed with the reason. |
| **Quota Left** | large | T3 Code | All accounts: plan when T3 reports one, quota left, time to reset, and Codex reset credits. A symbol marks a window that is used up or runs out early. |
| **Claude 1–3, Codex 1–2** | medium, large | T3 Code or a usage hub | One account per widget, in larger type, with pace. Large adds the clock time of each reset. |
| **Antigravity · Gemini** | medium, large | T3 Code | Gemini 5-hour and weekly quotas for up to two pinned Google accounts (see [Configuration](#configuration)). |
| **AI Spend** | small, medium | ComputAI | Total and per-provider costs at API list prices. Small shows today and this month. Medium adds yesterday. |
| **Gateway Usage** | small, medium | ComputAI | Rolling 7-day sky-fast API estimate and sky-quality subscription equivalent, with metered tokens and gateway attempts for each route. |
| **14-Day Spend** | medium | ComputAI | Daily spend by provider. |
| **14-Day Tokens** | small, medium | ComputAI | Daily tokens by provider, including cached input. Medium puts today’s count above the bars and the peak beside the legend. |
| **Spend by Machine** | medium | ComputAI | This month's spend per computer. |
| **Machines** | medium, large | ComputAI | Which machines are online, with CPU, GPU, memory and power. Machines under load come first; when they don't all fit, the rest are counted. |
| **Upstream** | small, medium | ComputAI | Rolling 24-hour completion across monitored clients. First try, recovered after errors, and failed add up to the task count. Medium shows hourly recoveries and failures plus the two most affected sources. |

<table>
  <tr>
    <td width="50%"><img src="docs/previews/limit-pace-large.png" alt="Limit Pace, large"><br><b>Limit Pace</b>: the mark is the share of the window still to come. A bar shorter than its mark is using quota faster than time is passing.</td>
    <td width="50%"><img src="docs/previews/account-quotas-large.png" alt="Quota Left, large"><br><b>Quota Left</b>: every account in one place, with ComputAI's spend along the bottom.</td>
  </tr>
  <tr>
    <td><img src="docs/previews/account-claude-medium.png" alt="Single account, medium"><br><b>Single account</b>: one account in larger type. Use one widget per account.</td>
    <td><img src="docs/previews/ai-spend-medium.png" alt="AI Spend, medium"><br><b>AI Spend</b>: today, yesterday and this month at API list prices.</td>
  </tr>
  <tr>
    <td><img src="docs/previews/spend-14-day-medium.png" alt="14-Day Spend, medium"><br><b>14-Day Spend</b>: daily spend by provider. The highest day carries its value, and today is lighter because the day isn't over yet.</td>
    <td><img src="docs/previews/ai-tokens-medium.png" alt="14-Day Tokens, medium"><br><b>14-Day Tokens</b>: the same chart counting tokens instead of dollars.</td>
  </tr>
  <tr>
    <td><img src="docs/previews/spend-by-computer-medium.png" alt="Spend by Machine, medium"><br><b>Spend by Machine</b>: this month per machine, from ComputAI's device ledger. A clock marks a computer that isn't reporting now.</td>
    <td><img src="docs/previews/machines-large.png" alt="Machines, large"><br><b>Machines</b>: online state and live load for each machine. CPU at 80%, GPU at 95% and memory at 90% or above get a warning.</td>
  </tr>
  <tr>
    <td><img src="docs/previews/sky-fast-medium.png" alt="Gateway usage, medium"><br><b>Gateway</b> shows metered records separately from attempts.</td>
    <td><img src="docs/previews/sky-fast-small.png" alt="Gateway usage, small"><br><b>Gateway</b>, small, with both routes.</td>
  </tr>
  <tr>
    <td><img src="docs/previews/upstream-medium.png" alt="Upstream, medium"><br><b>Upstream</b>: orange shows recoveries and red shows final failures. Each source shows failures divided by total tasks.</td>
    <td><img src="docs/previews/upstream-small.png" alt="Upstream, small"><br><b>Upstream</b>, small: the verdict, success rate and the three counts.</td>
  </tr>
</table>

### How Limit Pace projects

A reset credit lets you reset a quota manually. A credit expiry is separate from the automatic reset shown beside the account. Missing or stale credit counts are omitted.

The large widget lists the most urgent account first. Red means a window is used up, runs out within the hour, or runs out within six hours and then stays out for six more. Amber means it runs out later but still before its reset. A window whose reset has passed stays listed as **waiting** until a new reading arrives, and a projected run-out time that has passed reads **Likely out**.

Each window is treated as a straight line from its start. At the average rate so far, would it reach 0% before it resets? Projections are measured from the last reading and start once 5% of a window has passed. Before that, or when T3 doesn't report how long a window is or when it resets, the widget says **No forecast** instead of calling it on track. A window with 0% left is always shown as used up. Bursty use makes them rough, so read them as a warning, not a forecast.

## Install

Requires an Apple Silicon Mac, macOS 14 or newer, Xcode (for `swiftc`), and the system Python 3. The app is built locally and signed ad hoc, so no Apple developer account is needed.

```sh
git clone https://github.com/skyhong2002/t3-quota-widget.git
cd t3-quota-widget
python3 scripts/build.py --install      # or double-click Install.command
```

Then right-click the desktop, choose **Edit Widgets**, search for **T3**, and drag in the widgets you want. Gallery names are bilingual, for example **用量步調 · Limit Pace**.

The installer copies **T3 帳號額度 Widget.app** (shown as **T3 Quota Widget** when the Mac is in English) to `/Applications` and registers its background launch agent, `tw.skyhong.t3usage`. Running it again upgrades in place. It does not modify T3 Code or stop other apps.

### Optional: ComputAI

The spend and machine widgets need [ComputAI](https://github.com/Sean-Hawks/computai) at `~/.local/bin/computai`.

- **14-Day Spend, 14-Day Tokens, Spend by Machine, Machines, Gateway Usage, Upstream:** these read the ComputAI dashboard's `/api/state` on `127.0.0.1:8765`, so `computai --web` must be running. A launch agent can keep it running.
- **Gateway Usage** keeps the existing ComputAISkyFast widget identifier. It reads the sky-fast and sky-quality entries under `gateway.aliases7` from ComputAI. A dashboard that only supplies monthly totals shows **No 7-day data**. Set `gateway_alias = sky-fast` on both engine entries and run one ai-gateway usage timer on each. Each column covers the current ten-minute interval and the preceding 1,007 intervals (7 days). The sky-fast API estimate uses gpt-6-luna prices. The sky-quality subscription equivalent includes its fallback and uses the configured sky-quality comparison rates. It is never added to the bill or the subscription ledger.
- Metered records can include earlier aggregate usage from a provider or a workload. Successful and failed attempts include retries from the displayed starting date and exclude imported records. The two counts can differ. The live meters only see requests through participating engines. Missing samples trigger a partial status.
- **Upstream** reads ComputAI’s gateway report. Set `gateway_log` per CLIProxyAPI engine. Set `upstream = yes` per computer to include client outcomes. The dashboard combines terminal T3, standalone CLI, Hermes and OpenCode outcomes. First try means no retry was observed. Failed tasks still count if HTTP returned 200. HTTP, ingress, tool and retry counts stay separate. A stale source shows **Partial data**. Older servers with no task report retain the gateway view. See ComputAI’s manual for source settings.
- **AI Spend:** without the dashboard, the app runs the ComputAI CLI instead, at most once every 5 minutes, and keeps the last good result if a run fails. In that mode, AI Spend shows only the monthly breakdown by provider and today's total, and says how to get the rest.

Every Claude home configured in T3, proxy accounts included, is passed to ComputAI, so all accounts on this Mac are counted. Other computers come from ComputAI's own `[machines]` settings.

## Where the numbers come from

```mermaid
flowchart LR
    subgraph sources[Data sources]
        T3["T3 Code<br/>~/.t3/caches/*.json"]
        Hub["Usage hub<br/>e.g. CLI Proxy, via T3"]
        CAI["ComputAI<br/>127.0.0.1:8765/api/state"]
    end
    Host["Background app<br/>reader.py every 30 s"]
    Snap[("/Users/Shared/T3QuotaWidget/<br/>accounts.json")]
    W["WidgetKit widgets<br/>sandboxed, read-only"]

    T3 -->|quotas, plans, reset credits| Host
    Hub -. fallback when T3 can't read an account .-> Host
    CAI -->|spend, tokens, machines| Host
    Host -->|trimmed snapshot| Snap --> W
    Host -. "refresh request when T3 stops refreshing" .-> T3
```

1. **T3 Code checks the quotas.** T3 already polls each provider for its usage limits and caches the result. This app reads those caches and never calls a provider itself.
2. **A usage hub fills the gaps.** If T3 has a usage-limit source enabled, such as a CLI Proxy that holds the same accounts, the app reads it through T3 at most every 4 minutes. A hub entry stands in for an account when it matches both the driver and the email, and only when T3's own check failed or fell more than 10 minutes behind. The card then says **via CLI Proxy** next to the plan. Use a hub only for Claude and Codex logins; never put an Antigravity login in one (see [Antigravity](#antigravity)).
3. **The background app writes one snapshot** to `/Users/Shared/T3QuotaWidget/accounts.json` (folder mode 0700). The widgets are sandboxed and can read only that folder.
4. **WidgetKit decides when to redraw.** The app asks for a redraw only when a quota or spend figure actually changed, at most every 10 minutes for quotas and every 30 minutes for spend.

## When data goes stale

![A card filled in by a usage hub, and a card that cannot refresh and says why](docs/previews/account-states-medium.png)

Every widget says when its data was read, at the bottom right. A quota more than 15 minutes old is greyed out, and the card says how old it is instead of forecasting from it. The app keeps retrying; after an hour the widget names the app to check, T3 Code or ComputAI. The widgets never assume a quota has reset. A window whose reset time has passed shows a dash and **Reset time passed · waiting for data** until a new reading arrives.

The app repairs what it can on its own:

| What happened | What the app does | What you see |
|---|---|---|
| T3 stopped refreshing, for example after the Mac slept | Asks the running T3 to refresh, at most every 10 minutes. It issues a 5-minute token with T3's own CLI, makes the same `server.refreshProviders` call as T3's refresh button, then revokes the token. | Fresh numbers within a few minutes |
| T3 can't read an account, but a usage hub can | Uses the hub's copy of that account | The card names **CLI Proxy** next to the plan |
| T3 reports a sign-out and no matching hub has a fresh reading | Clears the saved quota, plan and credits for that login | **Signed out** and a sign-in prompt |
| A temporary check fails and nothing newer is available | Keeps the last good quota | How old it is, for example **3h old** |

When nothing can refresh an account, the card says what to do instead of a generic warning:

| Card says | Meaning | Fix |
|---|---|---|
| **Signed out** · 已登出 | T3 reports this account as signed out, and no hub has it. | Sign in again for that account, e.g. `CLAUDE_CONFIG_DIR=~/.claude-work claude auth login`. |
| **Account not verified** · 帳號未確認 | The Google login does not match the pinned account or the second login could not be verified. | Sign in to the pinned Google account in T3 Code. |
| **No access** · 無讀取權限 | T3 needs your permission to read this agent's limits. | T3 Code → **Settings → Providers** → the account → turn on **Usage access**. |
| **Check refused** · 查詢被拒 | The hub's last check was refused with HTTP 429. | Nothing. The hub retries on its own. |
| **Turned off** · 已停用 | This account is turned off in T3 Code. This outranks its last reading, however recent. | Nothing, or turn it back on in T3 Code → **Settings → Providers**. |

Accounts with one of these reasons don't trigger the automatic T3 refresh, because a refresh can't fix them.

For refresh requests and hub reads, the widget prefers the desktop launcher at `~/.t3/bin/t3` so the CLI follows T3 Code updates. If that launcher is missing or isn't executable, the widget uses `~/.local/bin/t3`.

## Configuration

### Accounts

The account cards follow the T3 provider instance IDs listed in `SOURCES` at the top of [`scripts/reader.py`](scripts/reader.py). Set them to your own instance IDs from `~/.t3/userdata/settings.json`, then reinstall. A cache is shown only when its driver and signed-in email match that instance's settings, so one account can't appear under another's name.

### Antigravity

Pin the first Google account with `email` and optionally add `secondEmail` for **Antigravity · Gemini 2** in `~/Library/Application Support/T3UsageDesktop/antigravity.json`:

```json
{"email": "you@example.com", "secondEmail": "work@example.com"}
```

Each card reads the T3 Antigravity provider whose display name matches its email. The second card requires T3 to report the matching signed-in email. If both providers share the default CLI login, sign in to the second provider separately in T3 Code. Turn on **Usage access** for that provider in T3 Code → **Settings → Providers**. T3 then reads the limits with Google's own Antigravity CLI.

> [!WARNING]
> **Don't put an Antigravity login behind CLIProxyAPI or any other proxy.** Google's Antigravity terms forbid using an Antigravity login through third-party software, wrappers or proxies, even for personal use. Google suspends accounts that do, and the error is `403 This service has been disabled in this account for violation of Terms of Service`. Once suspended, even Google's own CLI and app stop working for that account. CLIProxyAPI users have reported this many times ([#1637](https://github.com/router-for-me/CLIProxyAPI/issues/1637), [#1814](https://github.com/router-for-me/CLIProxyAPI/issues/1814)), and a reply on Google's developer forum cites the terms against it ([forum](https://discuss.ai.google.dev/t/please-allow-personal-use-of-antigravity-subscriptions-in-third-party-coding-tools/202740)). T3 Code's own Antigravity provider runs Google's official CLI, and a forum answer says it is allowed ([forum answer](https://discuss.ai.google.dev/t/tos-clarification-is-t3-code-official-antigravity-acp-agent-permitted-under-the-antigravity-terms-of-service/192027/2), [t3code#40713](https://github.com/pingdotgg/t3code/issues/40713)). The reader still accepts an Antigravity account from a usage hub if one reports it, but adding one to a hub is not a supported setup.

### Language

Widgets follow the macOS language: Traditional Chinese when it comes first in Language & Region, English otherwise. To pin one:

```sh
defaults write tw.skyhong.t3usage language zh     # or en; delete the key to follow macOS again
```

The background app picks up the change within 30 seconds. WidgetKit decides when the desktop redraws.

## Privacy

- **Credentials:** the app reads and copies none. Refresh requests use a short-lived T3 session that is revoked right after.
- **What the snapshot holds:** quota percentages, reset times, plan names and account labels from T3, plus spend totals and machine names from ComputAI.
- **What it leaves out:** project names, session timelines, prompts, and anything the hub returns beyond ids, emails, plans and quota windows.
- **Where data lives:** the snapshot is in a folder only you can read (mode 0700). The last-good quota and hub cache files are mode 0600.

Don't upload local caches, snapshots, or screenshots that show account emails. Everything in `docs/` uses synthetic accounts.

## Troubleshooting

| Symptom | Try |
|---|---|
| The widgets don't appear in **Edit Widgets** | Double-click `Repair.command`. It re-registers this app's widget extension only and restarts the background app. |
| A card shows an age such as **3h old** | See [When data goes stale](#when-data-goes-stale). Check that T3 Code is running and the account is signed in there. |
| The spend or machine widgets are empty | Make sure `computai --web` is running and `curl 127.0.0.1:8765/api/state` answers. |
| Anything else | Double-click `Diagnose.command`. It saves WidgetKit's last 15 minutes of logs to `widget-diagnostic.txt`, which git ignores. |

The background app logs to `~/Library/Application Support/T3UsageDesktop/widget.log` and `widget-error.log`.

## Development

```sh
python3 -m unittest discover -s tests     # reader tests (stdlib only)
python3 scripts/previews.py               # re-render docs/preview.png and docs/previews/*.png
python3 scripts/states.py build/states    # render every widget in every state, language and appearance
python3 scripts/build.py                  # build into build/ without installing
```

`previews.py` compiles the widget views together with a small renderer and feeds them a synthetic snapshot, so the previews always match the shipping layout.

```
Sources/Widget.swift          account widgets, shared layout helpers, snapshot model
Sources/LedgerWidgets.swift   Limit Pace and the ComputAI widgets
Sources/Logos.swift           the providers' official logos, and where each came from
Sources/Host.swift            background app: runs the reader, writes the snapshot, asks WidgetKit to redraw
scripts/reader.py             reads T3, the usage hub and ComputAI and builds the snapshot (Python 3 stdlib)
scripts/build.py              compiles, signs ad hoc, and with --install installs and registers the app
scripts/previews.py           renders README images from the real views
scripts/states.py             renders every state for checking a layout change; --ref compares with another commit
tests/test_reader.py          reader tests
```

## Remove

1. Unload `tw.skyhong.t3usage` with `launchctl bootout gui/$(id -u)/tw.skyhong.t3usage`.
2. Delete `~/Library/LaunchAgents/tw.skyhong.t3usage.plist`.
3. Move **T3 帳號額度 Widget.app** to the Trash.
4. Remove the widgets from the desktop with **Edit Widgets**.
5. Delete `/Users/Shared/T3QuotaWidget` and `~/Library/Application Support/T3UsageDesktop`.

## License

[MIT](LICENSE) © 2026 skyhong2002

The Claude, OpenAI, Gemini and Antigravity logos are trademarks of Anthropic, OpenAI and Google. They only show which service an account belongs to and are not covered by the MIT license. This project is not affiliated with those companies.
