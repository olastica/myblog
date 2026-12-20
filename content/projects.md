---
title: "Projects"
description: "Open-source tools, detection rules and lab builds"
ShowToc: false
ShowReadingTime: false
comments: false
---

Tools, detection content and lab builds I maintain. Contributions and feedback welcome.

### 🩺 Server Health Monitor
An external heartbeat monitor for Linux servers. It alerts by email when security updates stop, the clock drifts, an update job hangs, or the server goes silent, and sends a weekly summary so a failure of the monitor itself is noticed too. Built after a hung update job silently blocked security patches for seven months.
**Stack:** Python · systemd (sandboxed) · PHP · cron
[GitHub](https://github.com/olastica/server-health-monitor) · [How it's built](/posts/building-server-health-monitor/) · [Incident write-up](/posts/time-sync-error-missed-security-updates/)

### 🛡️ Home Lab
Blue/purple team lab with Active Directory, Sysmon, a SIEM and adversary emulation.
**Stack:** Proxmox · Wazuh · Sysmon · Atomic Red Team
[GitHub](https://github.com/olastica/homelab) · [Write-up](/posts/homelab-build/)

### 🔎 Detection Rules
Sigma rules mapped to MITRE ATT&CK, tested against my lab.
**Stack:** Sigma · KQL · SPL
[GitHub](https://github.com/olastica/gcc-professional-services-cti)

### 📝 This Blog
Hardened Hugo site, self-hosted on Coolify with security headers and a strict CSP.
**Stack:** Hugo · PaperMod · Docker · Coolify · Traefik
[GitHub](https://github.com/olastica/myblog)
