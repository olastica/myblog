---
title: "Hardening a Self-Hosted Blog, Part 2: Hardening and Verification"
date: 2026-12-15T19:30:00Z
draft: false
description: "Security headers, the Content Security Policy, TLS, firewall rules, privacy-friendly analytics, backups, and the lessons learned hardening this blog."
categories: ["Home Lab"]
tags: ["hardening", "nginx", "traefik", "oracle-cloud"]
series: ["Hardening a Self-Hosted Blog"]
ShowToc: true
comments: true
---

## Introduction

In [Part 1](/posts/hardening-blog-part-1-build-deploy/), I covered how this blog is built: a static Hugo site, packaged by a pinned and checksum-verified Docker build, served by nginx behind Traefik, and deployed automatically from Git.

A clean build reduces what can go wrong, but it doesn't protect the site on its own. This post covers the layers around it:

- **What the browser is told to enforce:** security headers and the Content Security Policy.
- **How traffic is protected in transit:** TLS.
- **What the server exposes:** firewall rules, open ports and SSH.
- **What data is collected, and what happens if things break:** privacy-friendly analytics, backups and cost alerts.

Along the way, I'll share the mistakes I made, including the time my own security policy quietly broke a feature, and how I checked each change rather than assuming it worked.

## Security headers and the Content Security Policy

Security headers are instructions the server sends with every page, telling the browser what it should and shouldn't allow. They cost almost nothing to add and block common attacks entirely. Mine are set in the nginx configuration inside the container:

```nginx
server_tokens off;

add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
add_header X-Content-Type-Options "nosniff" always;
add_header X-Frame-Options "DENY" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
add_header Permissions-Policy "camera=(), microphone=(), geolocation=()" always;
add_header Content-Security-Policy "..." always;
```

| Header | What it does |
|---|---|
| `Strict-Transport-Security` | Tells browsers to use HTTPS only for the next year, blocking downgrade attacks |
| `X-Content-Type-Options` | Stops browsers guessing file types, so a file can't be treated as a script when it isn't one |
| `X-Frame-Options` | Stops other sites embedding this one in a frame, which prevents clickjacking |
| `Referrer-Policy` | Limits how much of the page address is shared when a reader follows a link elsewhere |
| `Permissions-Policy` | Turns off browser features the site never needs: camera, microphone and location |

`server_tokens off` also removes the nginx version number from responses. It's a small thing, but there's no reason to tell anyone exactly which version to look up vulnerabilities for.

### The Content Security Policy

The CSP is the most powerful header, and the most work to get right. It lists exactly where each type of content may come from:

```text
default-src     'self'
script-src      'self' 'unsafe-inline' https://giscus.app https://analytics.localmandev.com
connect-src     'self' https://analytics.localmandev.com
style-src       'self' 'unsafe-inline'
img-src         'self' data:
frame-src       https://giscus.app
frame-ancestors 'none'
```

By default, everything must come from this site (`'self'`). Each exception is deliberate: Giscus for comments and my own analytics server for page counts. If an attacker managed to inject a script tag pointing anywhere else, the browser would refuse to load it.

### Why A and not A+

securityheaders.com caps the grade at A because of `'unsafe-inline'` in `script-src`. PaperMod uses a small inline script to switch between light and dark mode, and without this exception the theme toggle stops working.

`'unsafe-inline'` weakens the CSP's protection against cross-site scripting, so it isn't free. The risk is lower here than on most sites, because a static site with no forms, logins or user-generated pages gives an attacker very few places to inject anything. Even so, it's a trade-off rather than a fix. The proper solution is to allow that one script by its **hash** instead of allowing all inline scripts, and that's on my list.

### Case study: when my own policy broke a feature

After adding Giscus comments, the comment box looked fine locally but appeared on the live site as a narrow box with a border. The browser console explained why:

```text
Loading the stylesheet 'https://giscus.app/default.css' violates the following
Content Security Policy directive: "style-src 'self' 'unsafe-inline'".
```

The local preview server doesn't send my nginx headers, so the CSP only applied in production. There, the browser blocked Giscus's external stylesheet, exactly as it was told to.

I had two options: allow `https://giscus.app` in `style-src`, or recreate the few rules that stylesheet provided. I chose the second, and added a handful of lines to my own CSS:

```css
.giscus,
.giscus-frame { width: 100%; }
.giscus-frame { border: none; }
```

The comments now display correctly, and the CSP is no looser than before. The general lesson: **when a security control blocks something, fix what's being blocked before weakening the control.**

## TLS

Every connection to the blog is encrypted with TLS, handled entirely by **Traefik**. When I added the domain in Coolify, Traefik requested a certificate from **Let's Encrypt**, and it renews it automatically before it expires. Having renewed certificates by hand in the past, I can say this alone is worth it: manual renewals are tedious, easy to forget, and an expired certificate takes a site offline for every visitor until it's fixed.

I didn't write a custom TLS configuration. Traefik's defaults are already strong:

- **TLS 1.3 and 1.2 only.** The outdated TLS 1.0 and 1.1 are disabled.
- **Forward secrecy** with all modern browsers, so recorded traffic can't be decrypted later even if the server's key were ever stolen.
- **Post-quantum key exchange** (X25519MLKEM768) with browsers that support it, protecting against attackers who record traffic today hoping to decrypt it with future quantum computers.
- **HSTS**, set by nginx, so browsers never fall back to plain HTTP.

Good defaults aren't perfect, though. TLS 1.2 still allows two older CBC-based cipher suites, kept for compatibility with very old clients. They aren't broken, but they're weaker than the alternatives, and restricting them is on my improvement list. Part 3 goes through the full SSL Labs report line by line.

## Reducing the attack surface

Every open port is a door someone can knock on. The goal was simple: expose only what readers need (HTTP and HTTPS) plus SSH for administration, and close everything else.

### Two firewalls, and why one of them didn't count

The server sits behind two layers of filtering:

- the **cloud firewall** (Oracle Cloud's Security List), which filters traffic before it reaches the server, and
- the **host firewall** (iptables) on the server itself.

It's tempting to rely on the host firewall, but **Docker bypasses it**. When Docker publishes a container's port, it adds its own iptables rules that come before the host's normal ones. A port can look blocked in the host firewall and still be reachable from the internet. For anything running in Docker, the cloud firewall is the control that actually matters.

### Before and after

Reviewing the cloud firewall turned up several rules left over from initial setup, each open to the entire internet. I checked each port from **outside** the server before removing anything:

| Port | Purpose | Before | After |
|---|---|---|---|
| 22 | SSH | open | open |
| 80 / 443 | HTTP / HTTPS | open | open |
| 8000 | Coolify dashboard (direct) | **open** | filtered |
| 6001–6002 | Coolify realtime and terminal | **open** | filtered |
| 3000, 8333, 8443 | Unused leftovers | allowed | filtered |

Coolify's dashboard and services now go through Traefik over HTTPS on their own domain, so their direct ports weren't needed. The final scan:

```text
$ nmap -Pn -p 22,80,443,3000,6001,6002,8000,8080,8333,8443 <server-ip>
PORT     STATE    SERVICE
22/tcp   open     ssh
80/tcp   open     http
443/tcp  open     https
3000/tcp filtered ppp
6001/tcp filtered X11:1
6002/tcp filtered X11:2
8000/tcp filtered http-alt
8080/tcp filtered http-proxy
8333/tcp filtered bitcoin
8443/tcp filtered https-alt
```

(nmap guesses service names from port numbers. 6001 and 6002 are Coolify's services, not X11.)

One detail matters here: **scan from outside**. My first attempt was from an SSH session on the server itself, and that would have bypassed the cloud firewall completely, making every port look open.

### SSH

SSH is key-only: password and keyboard-interactive logins are disabled, so there's nothing to brute-force. Root login is limited to keys, because Coolify manages the server over SSH as root. Disabling it entirely would break deployments, so key-only root access is the secure middle ground.

## Privacy by design

I wanted to know roughly how many people read the blog without tracking them to do it.

### Self-hosted analytics

Page views are counted by **Umami**, running on my own server rather than a third-party service. It sets no cookies, collects no personal data, and shares nothing with anyone else. Because nothing identifies individual visitors, there's no need for a cookie banner.

The tracking script is configured to be as restrained as possible:

```html
<script defer
  src="https://analytics.localmandev.com/script.js"
  data-website-id="..."
  data-domains="blog.localmandev.com"
  data-do-not-track="true"></script>
```

- `data-do-not-track` means visitors whose browser sends **Do Not Track** aren't counted at all.
- `data-domains` limits counting to the live site, so local previews never pollute the numbers.
- The script is only included in production builds, so it never runs on my own machine during development.

Getting it working needed two CSP changes: `script-src` to load the script, and `connect-src` to let it send page views back to the analytics server. Without the second, the script loads but nothing is recorded, and nothing obvious tells you why.

The Do Not Track setting also produced a slightly embarrassing debugging session. After setup, my own visits never appeared. The script loaded fine, and the CSP was correct, but there was no page view request at all. The cause was my own browser, which sends Do Not Track. The setup was working exactly as designed.

### Comments

Comments use **giscus**, which stores them in GitHub Discussions on the blog's repository. Commenting requires a GitHub account, so readers who comment are subject to GitHub's privacy policy. The comment widget loads lazily, only when a reader scrolls down to it, and it never runs on pages where comments are turned off.

## Resilience

Security isn't only about keeping attackers out. It's also about recovering when something goes wrong.

### Backups

The blog itself needs no backup. All of its content and configuration lives in Git, so if the server disappeared, I could rebuild the site anywhere from the repository.

The analytics database is different, because its data exists only on the server. It's backed up **daily** and copied **off-site** to Oracle Cloud Object Storage, so losing the server doesn't mean losing the backups with it. Backups are kept for seven days on the server and thirty days off-site. At the time of writing, the job has run 13 times with a 100% success rate.

Coolify's own configuration database, which holds every app setting and domain, is backed up the same way. The encryption key needed to restore it is stored separately, offline from the backups themselves.

The credentials used for those uploads follow **least privilege**. Rather than generating a storage key for my own administrator account, I created a dedicated user whose only permissions are to read and write objects in that one bucket:

```text
Allow group 'Default'/'coolify-backup-writers' to read buckets in tenancy
  where target.bucket.name='coolify-backups'
Allow group 'Default'/'coolify-backup-writers' to manage objects in tenancy
  where target.bucket.name='coolify-backups'
```

If that key ever leaked, the damage would be limited to one bucket of backups.

There's one honest gap: **I haven't yet tested a full restore.** A backup that has never been restored is a hope rather than a guarantee, so a restore test is next on my list.

### Cost alerts

The setup fits within Oracle Cloud's free allowances, but a budget alert emails me if any spending appears. Unexpected charges can be the first sign of a misconfiguration, or of someone else using your account.

## Lessons learned

Most of what I learned came from things that didn't work the first time.

### 1. A security header that silently disappears

After the site was live, I checked the headers on an image rather than a page:

```bash
curl -sI https://blog.localmandev.com/images/serving-a-page.svg | grep -iE 'strict|content-security|frame'
```

Nothing came back. The cause was an nginx behaviour that's easy to miss: **if a `location` block contains any `add_header` directive, it drops every `add_header` inherited from the `server` block.** My block for static files added its own caching headers, so CSS, JavaScript, images and SVGs were served without HSTS, the CSP or X-Frame-Options.

The fix was to set caching with `expires` instead, which doesn't count as `add_header`:

```nginx
location ~* \.(css|js|png|jpg|svg|ico|webp|woff2)$ {
    expires 30d;
}
```

After that, the same `curl` command returned every header. The pages had been fine all along, which is exactly why this went unnoticed. **Check more than the home page.**

### 2. Verify from the attacker's point of view

My first port scan ran from an SSH session on the server itself, which bypasses the cloud firewall and makes every port look open. Scanning from outside showed the real picture, including three ports I thought were closed.

### 3. Your own controls will block things

Twice, the CSP did exactly its job and broke something: the Giscus stylesheet, and analytics that loaded but couldn't send data until `connect-src` allowed it. In both cases, the browser console explained the problem. **Read the console before changing the policy.**

### 4. Save, reload, check

Coolify's settings pages have several **Save** buttons, one per section. I clicked the wrong one, and my backup settings quietly reverted on the next reload. Now I reload and check after every change.

### 5. Know what a control actually protects

The build verifies Hugo's download against its checksum, but the checksum file comes from the same release. It protects against corrupted or tampered downloads in transit, not against a compromised release. It's still worth having; it's just worth being precise about what it guarantees.

## Results at a glance

| Check | Result |
|---|---|
| SSL Labs | **A+**: TLS 1.3, forward secrecy, post-quantum key exchange |
| securityheaders.com | **A**: all six headers present, capped by `'unsafe-inline'` |
| Exposed ports | **3**: SSH, HTTP and HTTPS only |
| Security headers on static files | Fixed, and verified with `curl` |
| Backups | Daily, off-site, 100% success rate so far |

Scores are only part of the story. A grade tells you something passed, not what was checked or what still needs attention. In [Part 3](/posts/hardening-blog-part-3-reading-scan-results/), I'll go through both reports line by line: what each section means, why the grade is what it is, and what's worth acting on.

### What's next

There's still work to do, and I'd rather list it than pretend otherwise:

- **Replace `'unsafe-inline'`** in the CSP with a hash for the theme script, to earn the A+ on headers.
- **Restrict TLS 1.2** to the stronger cipher suites.
- ~~Add a DNS CAA record~~ **Done**, see [Part 3](/posts/hardening-blog-part-3-reading-scan-results/), so only Let's Encrypt can issue certificates for the domain.
- **Test a full restore** from backup.

When each is done, I'll update this post. If you spot something I've missed, use the **Suggest a correction** link or leave a comment below.
