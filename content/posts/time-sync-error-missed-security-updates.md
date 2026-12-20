---
title: "How a Time-Sync Error Uncovered Seven Months of Missed Security Updates"
date: 2026-12-18T17:00:00Z
draft: false
description: "A post-incident review: a deployment error about the server clock led to a hung update job that had silently blocked security patches since May."
categories: ["Home Lab"]
tags: ["linux", "vulnerability-management", "incident-response", "oracle-cloud", "coolify"]
ShowToc: true
comments: true
---

## Summary

In December, deployments to this blog started failing with an error saying the server's clock was out of sync with GitHub. Retrying sometimes worked, which made the problem easy to dismiss.

Investigating it led somewhere unexpected. Ubuntu's daily automatic update job had **hung on 20 May** and was still holding the package manager's lock seven months later, so **no automatic security updates had been installed since**. Nothing had reported a problem.

- **Impact:** about seven months without automatic security patches on an internet-facing server. Exposure was limited by the server's small attack surface: only SSH (key-only), HTTP and HTTPS are reachable. A review of active connections found nothing unexpected.
- **Resolution:** the hung job was stopped, the backlog of updates was installed and the server rebooted onto a patched kernel. Time sync was moved to a more reliable service, and new safeguards now detect this kind of silent failure.

## Timeline

All times are UTC.

| Date and time | Event |
|---|---|
| **20 May** | Ubuntu's daily update job starts `apt-get update`, which hangs and keeps holding the package manager's lock. Nothing reports it. |
| **15 Dec, 19:36** | A blog deployment fails: *"System time is out of sync with GitHub API time"*, a difference of 167 seconds. |
| 15 Dec, 19:41 | The server reports its clock as synchronised. After two retries, the deployment succeeds. |
| **16 Dec, 22:47** | The same error returns on the next deployment. Investigation starts. |
| 22:48 | The time service is identified as `systemd-timesyncd`. The plan: switch to chrony. |
| 22:50 | Installing chrony fails: the package manager's lock is held by an `apt-get` process. |
| 22:51 | The process's start time shows **20 May**. Its parent is `apt.systemd.daily`, the automatic update job. |
| 22:53 | The hung process is stopped. `apt update` completes normally. |
| 22:54 | With the lock free, `unattended-upgrades` starts at once and installs the seven-month backlog. |
| 23:35 | Upgrades finish and chrony is installed. A new kernel is pending. |
| 23:36 | Active SSH sessions are reviewed before rebooting. All are accounted for. |
| 23:40 | chrony is set to use Oracle's internal time server. Offset: 17 microseconds. |
| 23:45 | The server reboots onto the patched kernel. |
| 23:50 | Verification: services running, clock offset 23 microseconds, update timers scheduled. |
| **17 Dec** | Safeguards added: a time limit on the update job, and an external monitor with email alerts. |

## Detection: a misleading symptom

Nothing was monitoring the update job, so the problem wasn't detected directly. It surfaced through an unrelated tool, and the symptom pointed the wrong way.

The error was clear and specific: the server's clock disagreed with GitHub's by almost three minutes. But when I checked, the server reported its clock as synchronised and correct. And when I retried the deployment, it worked.

That combination is how deeper problems stay hidden. An error that clears on retry feels like a glitch, and the natural response is to move on. If the error hadn't come back the next day, I probably would have.

What changed my approach was treating the repeat as a signal: an error that happens twice has a cause, even if the obvious explanation (the clock) looks fine. The fix I planned for the clock, replacing the time service, is what led me to the real problem.

## Investigation

### Checking the time service

The first step was to see how the server kept time:

```bash
$ systemctl is-active chrony systemd-timesyncd
inactive
active
```

It was using `systemd-timesyncd`, a lightweight client that only checks the time occasionally. On a virtual machine, the clock can drift between checks. Replacing it with **chrony**, which keeps the clock continuously corrected, seemed like the obvious fix.

### The lock that wouldn't release

Installing chrony failed immediately:

```text
E: Could not get lock /var/lib/apt/lists/lock. It is held by process 3934763 (apt-get)
```

That's normally harmless: another update is running, so you wait. But it's worth checking *what* is holding the lock before assuming:

```bash
$ ps -fp 3934763
UID   PID      PPID     C STIME TTY  TIME     CMD
root  3934763  3934715  0 May20 ?    00:24:43 apt-get -qq -y update
```

The **STIME** column was the key detail. This process had started on **20 May**, seven months earlier. Its parent was the daily automatic update job:

```bash
$ ps -fp 3934715
... /bin/sh /usr/lib/apt/apt.systemd.daily lock_is_held update
```

While it held the lock, every later update run, including every automatic security update, quietly failed to start.

### Knowing what's safe to stop

Stopping a package manager process isn't always safe. This one was: `apt-get update` only downloads package lists and doesn't change installed software, so stopping it can't leave the system half-updated.

Moments later, the automatic updater (`unattended-upgrade`) started and began installing the backlog. That process **was not** safe to stop, because interrupting an installation can leave packages broken. I let it run for about 40 minutes until it finished.

### Checking before rebooting

The updates included a new kernel, so a reboot was needed. Before rebooting a server that had gone unpatched for months, I checked who was connected:

```bash
$ sudo ss -tnp state established '( sport = :22 )'
```

There were 25 SSH connections: 23 from an internal Docker address (Coolify, which manages the server over SSH) and 2 from my own IP address, which I confirmed separately. Nothing unexpected.

## Root cause

It helps to separate what triggered the problem from what let it last seven months.

**The trigger:** on 20 May, the daily `apt-get update` hung. **Why it hung, I don't know.** The most common cause is a network connection to a package mirror that stalls without ever timing out, but by December the logs from that day had long been rotated away. I'd rather say that plainly than guess.

**Why it lasted seven months** matters more, because it's the part I could fix:

1. **No time limit.** The systemd service that runs the daily update job had no timeout, so a hung run could hold the lock indefinitely.
2. **A silent failure mode.** Each later update attempt found the lock held and simply gave up, without logging anything I would ever see.
3. **No monitoring.** Nothing checked whether updates were actually succeeding. A missing update doesn't fail loudly; it just doesn't happen.

**The clock drift** was a separate issue: a lightweight time client on a virtual machine, letting the clock drift between infrequent checks. It may not have been connected to the hung update at all. It just happened to be the symptom that led me to it.

## Remediation

**1. Cleared the hung job and patched the server.** I stopped the stuck `apt-get update`, let `unattended-upgrades` install the backlog, and rebooted onto the patched kernel.

**2. Replaced the time service.** I installed **chrony** and pointed it at Oracle Cloud's internal time server, which every instance can reach without leaving Oracle's network:

```bash
echo "server 169.254.169.254 iburst prefer" | sudo tee /etc/chrony/sources.d/oci.sources
sudo systemctl restart chrony
```

**3. Verified everything**, rather than assuming the reboot had sorted it out:

```bash
$ systemctl is-active chrony docker
active
active

$ chronyc tracking | grep 'System time'
System time     : 0.000023496 seconds slow of NTP time

$ systemctl list-timers 'apt-daily*'
NEXT                         LEFT  UNIT
Thu 2026-12-17 06:06:56 UTC  6h    apt-daily-upgrade.timer
Thu 2026-12-17 08:04:26 UTC  8h    apt-daily.timer
```

The clock was now accurate to within **23 microseconds**, and both update timers were scheduled. The next morning, the update stamp files confirmed both jobs had run successfully by themselves. The deployments that followed went through first time.

## Lessons learned

**1. No alerts doesn't mean everything is healthy.** For seven months, nothing told me updates had stopped, because nothing was checking. A process that fails by *not happening* produces no error to notice. If something matters, something should confirm it's actually working.

**2. A repeated error is a signal, even when the obvious explanation checks out.** The clock looked fine and retrying worked. Treating the second occurrence as worth investigating is what uncovered the real problem.

**3. Small details carry the evidence.** The whole investigation turned on one column in `ps` output: a start date of 20 May. Reading the full output, rather than just the process name, was the difference between waiting for "another update" and finding a seven-month-old hang.

**4. Know what's safe to stop.** Stopping a hung `apt-get update` was safe; stopping the `unattended-upgrade` run that followed would not have been. Understanding what a process does matters more than the instinct to kill whatever is in the way.

**5. Verify before and after.** I checked who was connected before rebooting, and checked services, time and update timers afterwards. A reboot that "seems fine" isn't the same as one you've confirmed.

**6. "I don't know" belongs in a root cause analysis.** I can't say why the job hung in May. It would be tempting to fill that gap with a likely-sounding reason, but a guess presented as fact would make the whole review less trustworthy. Being clear about what I couldn't determine makes the rest more credible.

In NIST CSF 2.0 terms, this was a gap in **Protect** (keeping software maintained) that went unnoticed because of a gap in **Detect** (continuous monitoring). Fixing the first problem without the second would just reset the clock until the next silent failure.

## Action items

| # | Action | Status |
|---|---|---|
| 1 | Add a time limit to the daily update job | ✅ Done |
| 2 | Monitor update and time-sync health externally, with email alerts | ✅ Done |
| 3 | Replace the time service with chrony | ✅ Done (see Remediation) |
| 4 | Do a fuller check for signs of compromise from the unpatched period | 🔲 Planned |

### 1. A time limit on the update job

The service that downloads package lists now has a 30-minute limit, added as a systemd override:

```ini
# /etc/systemd/system/apt-daily.service.d/override.conf
[Service]
TimeoutStartSec=30min
```

A normal run takes seconds. If it ever hangs again, systemd stops it after 30 minutes, the lock is released, and the next day's run works as usual. I deliberately didn't add a limit to the job that *installs* updates, because stopping that one mid-install could leave packages broken. The monitor covers it instead.

### 2. An external health monitor

I built a small monitor that runs hourly on the server and checks how long it's been since the last successful update, whether an update process has been running too long, the clock offset, and whether a reboot is pending. It sends the results to a separate hosting provider, which emails me if something is wrong, **or if the reports stop arriving at all**. It also sends a summary every Monday, so if the monitor itself breaks, the silence is noticeable.

Building it, including a false alarm it raised on its first run, is the subject of [the next post](/posts/building-server-health-monitor/).

### 4. A fuller compromise check

The connection review before rebooting was a quick sanity check, not a full assessment. Seven months unpatched justifies a more thorough look: reviewing authentication logs, user accounts, scheduled tasks and recently changed system files. I'll write up what I find.

---

Seven months of missed updates, found because a deployment complained about the time. The fix took an evening. Making sure it can't happen silently again took a little longer, and that's the part worth doing.
