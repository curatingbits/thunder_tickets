# MADR Tickets automation

Scheduled jobs that run on Duggan's workstation and send results to
madrtickets.com. The pricing research is a Claude Code skill launched by a
systemd user timer, the same pattern as the fantasy-football skills. The Venmo
sync is a plain script on a timer, with a skill for asking about it. Everything here is
**read-only toward outside accounts**: no job signs in anywhere, changes a
Ticketmaster listing, or moves money.

| Job | What it does | Proposed schedule | Status |
|---|---|---|---|
| `/ticketmaster-pricing` | Reads resale listings in sections 101, 102 and 120 for every upcoming home game (logged out, "MADR Research" profile) and posts them; the app prices our seats and records whether our own Row DD seats are listed, and at what price | Mondays and Wednesdays 4am Central | **Enabled** |
| `/ticketmaster-pricing soon` | Rescans only the next seven days' games | By hand only | — |
| **Update prices** (Pricing page) | Duggan or Mark presses it and picks the next 4 unsold games (the first four on the Pricing board, about 10 minutes) or all games. `bin/research-requests` checks the app for a request, claims it, and runs the same research as `/ticketmaster-pricing request <n>`, with its Claude window and the research browser hidden on the `special:madr` workspace. The page shows the progress and reloads when it's done. Limits: one at a time, two a day, none for a day after a Ticketmaster block, and a request this computer doesn't pick up within an hour lapses | Checks every 2 minutes (`madr-research-requests.timer`) | **Enabled** |
| Venmo settlement sync (`venmo-sync`, `/venmo-settlement`) | Reads Mark's posted Venmo payments from financial.dar.haus (read-only) and posts them; the app matches them to sold games. The timer runs the script directly (no browser, no AI); the skill runs it on request and explains anything to review | Daily 7:30am Central | **Enabled** |

## Install

```bash
automation/install.sh
```

The script links each skill into `~/.claude/skills/` and installs the units in
`~/.config/systemd/user/`. It never enables a timer. One-time setup for each
skill (browser profile, token file) is in its `SKILL.md` under **Setup**.

## Run by hand

- **From a Claude Code session in this repo:** type `/ticketmaster-pricing`.
- **Exactly as the timer would:** `systemctl --user start madr-ticketmaster-pricing.service`. That opens the research browser (hidden on the `special:madr` workspace) and a Claude window.
- **Watch the research browser:** `hyprctl dispatch 'hl.dsp.workspace.toggle_special("madr")'` shows or hides it, along with an Update prices run's Claude window. Its tab keeps being drawn while hidden.
- **Update prices requests:** `journalctl --user -u madr-research-requests` shows each request this computer started. `bin/research-requests` closes a request's Claude window ten minutes after its run ends.
- **Venmo sync:** `~/.claude/skills/venmo-settlement/bin/venmo-sync` (or `/venmo-settlement` in Claude Code, which also explains the review queue). Running it twice is harmless: the same transactions on the same day replay instead of importing again.
- **Rehearsal against a local server:** `MADR_API_BASE=http://localhost:3000 MADR_API_HEADER=<dev header file>` before running the skill.

## Review the results

- **Pricing tab** (https://madrtickets.com/pricing): market value, recommended list prices, and what needs action.
- **Money tab** (https://madrtickets.com/money): what Mark owes, game by game, and payments waiting for review. The Venmo sync prints the same summary and sends a Telegram message only when something needs review.
- **Research runs** (https://madrtickets.com/import_runs): each run's status, games scanned and any errors.
- **Vault:** `10 Projects/madrtickets/MADR Pricing Research.md` gets a dated Log line per run.
- **Desktop:** a `notify-send` summary when a run finishes.

## When something fails

| What happened | What you'll see | What to do |
|---|---|---|
| Ticketmaster shows a CAPTCHA, block page or queue | Run marked **blocked**; critical desktop notification + Telegram; "research was blocked" first on Home. Partial results are kept. | Let it be. Run again later, or add a game's listings by hand from its page. Never bypass the block. |
| A game has no event or no listings | Noted in the run's errors; the game is skipped | Usually a TBD date (NBA Cup knockout). Nothing to do. |
| The skill crashes or the window is closed mid-run | Run stays **running** until its 20-minute lease lapses | Run it again: same week's key, so it resumes and skips games already saved. |
| The unit can't start (Chromium missing, env file missing) | Telegram: "MADR automation … failed to start" | `journalctl --user -u madr-ticketmaster-pricing` |
| Token revoked or missing | The skill stops at its first API call and says so | Create a new one (skill Setup, step 3) |
| Data goes stale (no run for 8+ days) | "Market data is over 8 days old" on Home | Run it by hand |
| Our seats show "not listed" but Mark did list them | Check the run's report for that game. A listing that only sells all three together is read on the second look at 3 tickets, so this should only happen if that look failed (`unconfirmed`) or Ticketmaster changed its page | Record the listing on the game's page, and tell Claude which game |
| The run reports `unclear` or `unconfirmed` for a game | Our seats at two prices, a Row DD listing whose seat numbers couldn't be read, or the look at our seat count couldn't be done. Nothing changed | Check that game on Ticketmaster and record our listing on its page |
| The run stops because the research tab "isn't being drawn" | Chromium draws only the tab in front in each window, and Ticketmaster's list loads more listings only while it's drawn. The run's tab was behind another one (both 81-listing stops, on 2026-11-16 and the 4am run on 2026-11-18, were this). Run marked **partial**, not blocked; Telegram alert | Run `/ticketmaster-pricing` again. `bin/research-window` keeps the run's tab in front, in a window hidden on the `special:madr` workspace |
| The run stops with the list "stalled" | The page was drawn, but Ticketmaster stopped loading listings partway. Treated like a block: partial results kept, Telegram alert | Let it be; the next run usually works |
| Update prices says "Waiting for Duggan's computer", then the request lapses | This computer didn't check in for an hour: it's off or logged out, or the timer is off | `systemctl --user status madr-research-requests.timer`, then `journalctl --user -u madr-research-requests` |
| "The last update couldn't start" on Pricing | The research unit failed to launch (the browser or Hyprland); Telegram says so too | `journalctl --user -u 'madr-ticketmaster-pricing-request@*'` |
| Update prices is missing, with "paused until …" or "2 updates have already run today" | The limits: a day's pause after Ticketmaster blocks a run, and two requested runs a day | Wait, or run `/ticketmaster-pricing again` by hand if it can't |
| A Venmo payment doesn't clearly fit one game | "N Venmo payments to review" on Home, plus Telegram | Open it on the Money tab: apply the suggestion, apply it yourself, or ignore it with a note |
| The Venmo sync fails with a 401 | Telegram: "MADR automation madr-venmo-settlement.service failed" | The finance or MADR token was rotated or revoked; see `/venmo-settlement` Setup |
| A transaction changes or disappears in the finance app | The payment goes to review ("changed") or is marked "no longer in the finance app"; nothing is deleted | Check it on the Money tab |

## Change or disable

```bash
systemctl --user list-timers 'madr-*'                         # what's scheduled
systemctl --user edit madr-ticketmaster-pricing.timer          # change OnCalendar
systemctl --user disable --now madr-ticketmaster-pricing.timer # stop it
systemctl --user disable --now madr-venmo-settlement.timer
systemctl --user disable --now madr-research-requests.timer    # Update prices: requests lapse unstarted
```

To revoke a job's access to the app, go to Settings → Workstation access →
**Revoke**.
