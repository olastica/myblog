---
title: "From Incident to Tool: Building a Server Health Monitor"
date: 2026-12-20T00:00:00Z
draft: false
description: "How I built an external dead man's switch that alerts me when security updates stop, the clock drifts, or my server goes silent."
categories: ["Projects"]
tags: ["python", "systemd", "monitoring", "vulnerability-management", "hardening"]
ShowToc: true
comments: true
---

## Introduction

In my [last post](/posts/time-sync-error-missed-security-updates/), I described how a hung update job silently blocked security patches on this blog's server for seven months. Nothing reported it. I only found out because an unrelated deployment error made me look.

Fixing the server took an evening. The harder question was how to make sure I'd never be the last to know again. Rather than adding another hosted service, I decided to build a small monitor myself: one that checks the things that went wrong, alerts me when they do, and, just as importantly, alerts me when it stops hearing from the server at all.

This post walks through how it works, the security decisions behind it, and the false alarm it raised on its very first run. The code is on [GitHub](https://github.com/olastica/server-health-monitor).

## Requirements

I started from what went wrong in the incident and worked backwards. The monitor had to detect:

- **Stale updates:** the last *successful* package update being too old, not just the last attempt.
- **Stuck update jobs:** an apt or dpkg process running far longer than it should, which is exactly what happened in May.
- **Clock drift:** the symptom that eventually led me to the problem.
- **Pending reboots:** patches installed but not yet active, such as a new kernel waiting for a restart.

Two less obvious requirements turned out to matter most:

- **Silence must be an alert.** If the server goes down, the network breaks or the monitor itself stops running, I need to hear about it. A monitor that only speaks up when it detects a problem fails in exactly the way the update job did: quietly.
- **It mustn't add risk to the server it protects.** No new services listening for connections, no extra open ports, and no more privileges than it needs.

Finally, it had to be **cheap and low-maintenance**. I'm one person running a blog, not a security operations team.

## Design: a dead man's switch

The core idea comes from trains: a **dead man's switch** stops the train if the driver *stops* pressing it. The monitor works the same way. The server sends a regular "I'm fine" message, a **heartbeat**, and the alarm goes off when the heartbeats stop, not only when one reports a problem.

![Server health monitor architecture: the agent on the monitored server sends an hourly heartbeat to a separate host, which emails alerts](/images/server-health-monitor.svg)

### Why the monitor lives somewhere else

A monitor on the same server would go down with it, so it can't report the most serious failure of all. The receiver therefore runs on a **separate host, with a different provider**.

### Why push, not pull

The receiver could log in to the server and check it, but that would mean the server accepting another incoming connection. Instead, the server **pushes** its heartbeat out over HTTPS. Nothing new listens on the server, and no extra ports are opened.

### Options I considered

| Option | Why not (or why) |
|---|---|
| A hosted heartbeat service | Simple and reliable, but I wanted to build and understand it myself |
| Self-hosting on the same server | Goes down with the server, which defeats the purpose |
| My home PC | Has to be on all the time; home outages cause false alarms; accepting heartbeats would mean exposing my home network |
| **A shared hosting account with a different provider** | Always on, already paid for, independent of the server, and supports everything needed: PHP, cron and email |

The shared hosting account won. It's not glamorous, but it's independent, reliable enough, and costs nothing extra.

## The agent: what it checks

The agent is a single Python script with no third-party dependencies. Every hour, a systemd timer runs it, it performs five checks, and it sends the results.

| Check | How it works | Fails when | Status |
|---|---|---|---|
| **Package lists** | Age of `update-success-stamp`, which apt touches only after a *successful* update | Older than 72 hours | fail |
| **Upgrades** | Age of the unattended-upgrades stamp file | Older than 7 days | warn |
| **Stuck apt jobs** | Running apt, dpkg and unattended-upgrade processes, and how long each has been running | Any running over 2 hours | fail |
| **Clock** | chrony's sync status and offset | Not synchronised, or offset over 1 second | fail |
| **Reboot** | Whether `/run/reboot-required` exists | A reboot is pending | warn |

Each check returns **ok**, **warn** or **fail**, and the overall status is the **worst** of them. A single failing check is enough to alert, because a problem in one area isn't cancelled out by everything else being fine.

The checks deliberately use the system's own evidence rather than trying to repeat its work. For example, the clock check simply asks chrony:

```python
def check_clock():
    out = subprocess.run(["chronyc", "-n", "tracking"],
                         capture_output=True, text=True, timeout=10, check=True).stdout
    leap = re.search(r"^Leap status\s*:\s*(.+)$", out, re.M)
    offset = re.search(r"^System time\s*:\s*([\d.]+) seconds (slow|fast)", out, re.M)
    if leap.group(1).strip() != "Normal":
        return result("clock", "fail", f"chrony leap status: {leap.group(1).strip()}")
    seconds = float(offset.group(1))
    status = "ok" if seconds <= MAX_OFFSET_S else "fail"
    return result("clock", status, f"offset {seconds * 1000:.3f} ms {offset.group(2)}")
```

A dry run shows what the agent sees, without sending anything:

```text
$ sudo python3 server-health.py --dry-run
[OK  ] package_lists: last successful apt update 12.9h ago (limit 72h)
[OK  ] upgrades: last unattended-upgrades run 14.8h ago (limit 168h)
[OK  ] stuck_apt: no long-running apt/dpkg processes
[OK  ] clock: offset 0.001 ms slow (limit 1.0s)
[OK  ] reboot: no reboot pending
overall: ok
```

All thresholds can be changed in a config file. The full source is [on GitHub](https://github.com/olastica/server-health-monitor/blob/main/agent/server-health.py).

## Securing the agent

A monitoring tool runs on every server it watches, so it shouldn't become a weakness itself. The agent only needs to read a few files, ask chrony for the time and make one outbound HTTPS request, so that's all it's allowed to do.

### A sandboxed, throwaway user

The systemd service runs the script as a **`DynamicUser`**: a temporary, unprivileged account created for each run and removed afterwards. On top of that, systemd locks down what the process can touch:

```ini
[Service]
DynamicUser=yes
NoNewPrivileges=yes
CapabilityBoundingSet=
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
MemoryDenyWriteExecute=yes
```

In plain terms, the agent can't gain extra privileges, has no special capabilities, sees the whole filesystem as read-only, can't see users' home directories, and can only use normal network connections. If the script were ever compromised, there would be very little it could do.

systemd can measure this itself. `systemd-analyze security` rates the service's exposure at **3.0 out of 10 ("OK")**, where lower is better. Many services that ship with a default configuration score above 9.

### Keeping the token secret

The heartbeat is authenticated with a random 256-bit token. It's stored in a root-only file (`chmod 600`), and the service receives it through systemd's **`LoadCredential`**, which makes it available to that one run of the service, not to ordinary users or other processes.

The agent also refuses to send the token anywhere except an `https://` address, so a configuration mistake can't leak it in plain text.

## The receiver

The receiver is two small PHP scripts on the separate host: one that **accepts** heartbeats, and one that **decides** whether to alert.

### Accepting heartbeats: `ping.php`

This is the only part exposed to the internet, so it trusts nothing it receives:

```php
$token = $_SERVER['HTTP_X_HEARTBEAT_TOKEN'] ?? '';
if (!is_string($token) || $token === ''
    || !hash_equals($config['token_sha256'], hash('sha256', $token))) {
    respond(403, 'forbidden');
}
```

- **Only the token's hash is stored.** If the receiver's files were ever exposed, an attacker would get a SHA-256 hash, not a token they could use to send fake "all is well" heartbeats.
- **`hash_equals` compares in constant time**, so response timing can't reveal how much of a guessed token was correct.
- **Everything is validated:** only POST is accepted, the body is capped at 16 KB, the status must be `ok`, `warn` or `fail`, and text fields are length-limited and stripped of control characters before being stored.
- **State lives outside the web root**, in a private folder that's also blocked by `.htaccess` as a second layer, and it's written atomically, so a half-written file is never read.

### Deciding when to alert: `check.php`

A cron job runs this every 15 minutes. It can only be run from the command line, not over the web. Its rules are designed to be useful without being noisy:

| Situation | Email |
|---|---|
| Everything OK | None |
| A new problem (FAIL, WARN, or no heartbeat for over 2 hours 15 minutes) | Straight away |
| The same problem continues | A reminder every 24 hours |
| Back to OK after a problem | One **RECOVERED** email |

If sending an email fails, the alert state isn't updated, so it simply tries again on the next run.

### Monitoring the monitor

Silence normally means "healthy", but it would also be the result if the cron job stopped or email delivery broke. So every Monday, `check.php` sends a **weekly summary** with the current state and the week's alerts. If that email ever fails to arrive, the monitor itself needs attention.

## Testing and tuning

### Testing before deploying

Before uploading anything, I ran the receiver locally and tested it the way an attacker or a broken client might:

| Test | Expected | Result |
|---|---|---|
| A GET request | 405 Method Not Allowed | ✅ |
| POST with a wrong token | 403 Forbidden | ✅ |
| POST with a correct token but an invalid body | 400 Bad Request | ✅ |
| A real heartbeat from the agent | 200, state saved | ✅ |

Then I tested the alert logic by feeding it different situations: a failing check sent an alert, a second run with the same problem stayed quiet, a healthy heartbeat sent a recovery email, and an old heartbeat triggered a STALE alert.

### An alert before the agent existed

The first real alert arrived before I'd even installed the agent. Once the receiver was uploaded, its cron job ran, found no heartbeat at all and emailed me: **"STALE: No heartbeat has ever been received."** Then it stayed quiet until the first heartbeat arrived and sent **RECOVERED**. It was an accidental end-to-end test, but a convincing one: the dead man's switch was working before there was anything to watch.

### The first false positive

The first dry run on the server reported a failure:

```text
[FAIL] stuck_apt: unattended-upgr (pid 1051, running 21.0h)
```

Given the incident, that looked alarming. But PID 1051 wasn't a stuck update. Its full command line showed it was **`unattended-upgrade-shutdown --wait-for-signal`**, a helper that starts at boot and runs permanently, waiting to finish any upgrade cleanly if the server shuts down. The server had rebooted 21 hours earlier. Linux truncates process names to 15 characters, so it shared the name `unattended-upgr` with the real upgrade job.

The tempting fix was to raise the two-hour limit until the alert went away. That would have hidden the very problem the check exists to catch. Instead, the check now ignores that specific helper by its full command line:

```python
if "unattended-upgrade-shutdown" in args:
    continue  # long-running by design: waits to finish upgrades at shutdown
```

I tested the fix against a sample process list: the shutdown helper was ignored, and a 25-hour `apt-get update`, like the one from May, was still flagged. **Tuning a detection means understanding what it found, not quietening it.**

## Limitations and next steps

It's a small tool built for one server, and it has limits worth being clear about:

- **One server, one channel.** It watches a single server and alerts only by email. If the receiver's email delivery fails, alerts go nowhere, and the weekly summary is the only safeguard.
- **It trusts the agent's report.** A heartbeat proves the agent ran and what it saw. It doesn't independently verify the server, so a fully compromised server could report whatever it liked.
- **No replay protection beyond HTTPS.** The receiver doesn't check the timestamp inside each heartbeat. HTTPS prevents anyone capturing a request in transit, but checking timestamps would be a cheap extra layer.
- **The receiver is shared hosting.** It's independent of the server, which is the point, but it's a host I control less tightly.

Things I'd like to add:

- **Tighter sandboxing:** a system call filter and an IP allow-list, to bring the 3.0 exposure score down further.
- **More checks:** disk space, failed systemd services, and certificate expiry dates.
- **Timestamp checks** on incoming heartbeats.
- **Multiple servers**, once the home lab is running, possibly moving the whole monitor into the lab itself.

---

It started with seven months of silent failures. Now, if updates stop, the clock drifts or the server goes quiet, I'll know within hours. It's also the first defensive tool on this blog, and the code is [on GitHub](https://github.com/olastica/server-health-monitor) for anyone who wants to use it or improve it.
