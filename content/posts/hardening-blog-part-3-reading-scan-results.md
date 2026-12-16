---
title: "Hardening a Self-Hosted Blog, Part 3: Reading the Scan Results"
date: 2026-12-16T22:30:00Z
draft: false
description: "A line-by-line look at what SSL Labs and securityheaders.com actually report, what my results mean, and which findings are worth acting on."
categories: ["Home Lab"]
tags: ["hardening", "tls", "http-headers"]
series: ["Hardening a Self-Hosted Blog"]
ShowToc: true
comments: true
---

## Introduction

In [Part 2](/posts/hardening-blog-part-2-hardening-verification/), I summarised the results in two grades: **A+** on SSL Labs and **A** on securityheaders.com. Grades are useful for a quick check, but they hide most of what the scanners actually test. A site can earn a good grade and still have something worth fixing, and a lower grade can be a deliberate, reasonable trade-off.

This post goes through both reports section by section, using this blog's own results: what each part measures, what my results mean, and which findings are worth acting on.

If you've ever run one of these scans and wondered what half the report was telling you, this is for you.

## securityheaders.com explained

[securityheaders.com](https://securityheaders.com) requests a page, much as a browser would, and inspects the HTTP response headers that come back. It doesn't look at the page content at all. It only checks which security instructions the server sends.

### How the grade works

![securityheaders.com summary: grade A with all six security headers present](/images/securityheaders-summary.png)

The grade mostly reflects **which important headers are present**. Each missing one pulls the grade down. Headers that are present but configured in a risky way produce a **warning**, and a warning stops a site reaching the top grade, even with every header in place. That's exactly what happened here:

| Part of the report | My result |
|---|---|
| Headers found | All six: CSP, Permissions-Policy, Referrer-Policy, HSTS, X-Content-Type-Options, X-Frame-Options |
| Warnings | One: `'unsafe-inline'` in the CSP's `script-src` |
| Grade | **A**, capped by that warning |

I explained the reason for `'unsafe-inline'` in Part 2: the theme's light/dark toggle uses an inline script. The warning is accurate. It's a deliberate trade-off, not an oversight, but it's still a weakness until I replace it with a hash.

### Raw headers: more than security

The **Raw Headers** section lists every header the server sent, not just the security ones. The others are worth understanding too:

- **`HTTP/2 200`:** the page loaded successfully over HTTP/2.
- **`alt-svc: h3=":443"`:** the server advertises **HTTP/3**, which runs over UDP. My cloud firewall only allows TCP on port 443, so browsers try HTTP/3, fail quietly and fall back to HTTP/2. It works, but the advertisement and the firewall disagree, which is a small tidy-up for later.
- **`content-encoding: gzip`:** the page is compressed in transit.
- **`etag`** and **`last-modified`:** let browsers check whether their cached copy is still current. The `last-modified` date matches my most recent deployment.
- **`server: nginx`:** the software name, but without a version number, because `server_tokens off` hides it. The report flags it anyway; removing the name entirely needs an extra nginx module, and hiding "nginx" adds little once the version is gone.

### Upcoming headers

The report lists three newer headers I don't use yet:

- **Cross-Origin-Opener-Policy (COOP)** stops other sites that open this one in a new window from keeping a handle on it. That helps prevent some cross-window attacks and data leaks.
- **Cross-Origin-Resource-Policy (CORP)** lets a site say which other sites may load its files, such as images.
- **Cross-Origin-Embedder-Policy (COEP)** requires every resource a page loads to explicitly allow it.

The first two would be cheap to add to a static blog. COEP is a different matter: it would block the Giscus comment frame and the analytics script unless both services sent matching headers, so it's not worth it here. "Upcoming" doesn't mean "required". Each header has to make sense for the site.

### Additional information

The last section links to an explanation of each header and to tools such as CSP reporting. Reporting is worth knowing about: a CSP can tell the browser to **report violations** to an address you choose, so you find out when the policy blocks something. That's how I'd have spotted the Giscus stylesheet problem without needing to open the browser console.

## SSL Labs explained

[SSL Labs](https://www.ssllabs.com/ssltest/) tests how a server handles encrypted connections. It connects many times, trying different protocol versions, cipher suites and attack techniques, and then summarises what it found.

### The overall grade

![SSL Labs summary for blog.localmandev.com: overall rating A+](/images/ssllabs-summary.png)

The report shows four scores out of 100, which together produce the letter grade:

| Category | Score | Why |
|---|---|---|
| Certificate | 100 | Valid, trusted, and correctly chained |
| Protocol Support | 100 | Only TLS 1.2 and 1.3 are enabled |
| Key Exchange | 90 | The key exchanges are strong (equivalent to 3072-bit RSA or more), but SSL Labs reserves 100 for the equivalent of 4096-bit RSA or stronger |
| Cipher Strength | 90 | The score averages the strongest and weakest cipher on offer: 256-bit ciphers score 100, 128-bit ones score 80 |

Neither 90 is a weakness. 128-bit AES is still considered secure, and removing it would gain a point on paper while making connections slower for no real benefit.

An **A+** needs an A with no significant issues, *plus* HSTS with a long duration. This blog's HSTS header covers a full year, which is what lifts it from A to A+.

### Certificate

| Item | Result | What it means |
|---|---|---|
| Key | RSA 4096 bits | Strong. 2048 bits is the usual minimum |
| Signature | SHA256withRSA | Modern. Older SHA-1 signatures are no longer trusted |
| Issuer | Let's Encrypt (intermediate "YR1") | Free, automated, and trusted everywhere |
| Validity | 3 Dec 2026 – 3 Mar 2027 | 90 days. Traefik renews it automatically |
| Trusted | Mozilla, Apple, Android, Java, Windows | Every major browser and platform accepts it |
| Chain issues | None | The server sends the full chain clients need |
| Certificate Transparency | Yes | The certificate is in public logs, so a fraudulent one for my domain would be visible |
| Revocation | CRL, status Good | Browsers can check it hasn't been revoked |
| DNS CAA | No → **Yes** | Fixed after this scan, see below |

**CAA** (Certification Authority Authorization) is a DNS record that lists which certificate authorities may issue certificates for a domain. Without one, any trusted CA could issue a certificate for my domain if tricked into it. Before adding it, I checked that every subdomain, including staging sites, already used Let's Encrypt, and that none relied on wildcard certificates. I then added three records: Let's Encrypt only for normal and wildcard certificates, plus an address for reporting refused requests:

```text
0 issue "letsencrypt.org"
0 issuewild "letsencrypt.org"
0 iodef "mailto:security@localmandev.com"
```

A fresh scan confirmed the change:

![SSL Labs DNS CAA result: Yes, with the issue, issuewild and iodef records listed](/images/ssllabs-caa.png)

The report also shows a second certificate, marked **"No SNI"**. That's the default certificate Traefik presents to clients that don't say which site they want. Every modern browser does say, so readers never see it.

### Protocols

TLS 1.3 and 1.2 are enabled. TLS 1.1, 1.0 and SSL 2 and 3 are all disabled. The older versions rely on outdated cryptography and have known attacks against them, and no browser in current use needs them.

### Cipher suites

A cipher suite is the combination of algorithms used to protect a connection. The server offers three for **TLS 1.3**, all strong and all modern. For **TLS 1.2** it offers five:

- **Three are strong:** AES-GCM and ChaCha20, both "authenticated encryption" designs that protect confidentiality and integrity together.
- **Two are marked WEAK:** AES in **CBC mode** with SHA-1. They aren't broken, but CBC has a long history of padding-oracle attacks, and these suites lack the built-in integrity protection of the newer designs.

Every suite uses **ECDHE**, so all of them provide **forward secrecy**: a fresh key for each session, which means stolen server keys can't decrypt past traffic.

So why keep the weak two? The handshake simulation (below) shows who needs them: **Internet Explorer 11 on Windows 7 and 8.1** and **Safari 6 to 8**. Removing them would cut off those clients completely. That's a reasonable trade for a technical blog, and it's on my improvement list.

The report also notes the server **prefers ChaCha20 for clients without hardware AES support**, such as many older Android phones. ChaCha20 is faster than AES in software, so those devices get a quicker connection at the same strength.

### Post-quantum key exchange

The most forward-looking line in the report is **X25519MLKEM768**. It's a *hybrid* key exchange that combines the well-established X25519 with **ML-KEM**, a newer algorithm standardised by NIST to resist attacks from future quantum computers.

It protects against **"harvest now, decrypt later"**: an attacker recording encrypted traffic today and storing it until quantum computers can break the classical part. Because the key exchange is hybrid, an attacker would have to break **both** algorithms. In the simulation, current versions of Chrome, Firefox, Edge and Opera all negotiate it. I didn't configure this myself; it comes from Traefik's defaults.

### Handshake simulation

SSL Labs replays the connection attempt of about fifty real clients, from old Android versions and IE 11 to current browsers and search engine crawlers, and records what each would negotiate. Every client listed connects successfully, and **every one gets forward secrecy**. Modern browsers use TLS 1.3; older ones fall back to TLS 1.2. Clients marked **(R)** are reference browsers, with which SSL Labs expects better effective security.

### Protocol details

This section is mostly a list of known attacks and risky features, each with a result. Mine:

- **Known vulnerabilities:** Heartbleed, POODLE (in all its variants), ROBOT, Ticketbleed and the OpenSSL CCS and padding-oracle bugs. All **No**.
- **Downgrade protection:** supported, so an attacker can't force a connection onto an older protocol.
- **Compression and RC4:** both off. TLS compression enabled the CRIME attack, and RC4 is broken.
- **0-RTT:** disabled. TLS 1.3's "zero round-trip" mode speeds up repeat connections, but the early data can be replayed by an attacker.
- **HTTP/2:** supported through ALPN.

Two results look like failures but aren't:

- **OCSP stapling: No.** Stapling only applies to certificates that support OCSP, and Let's Encrypt has moved to publishing revocation lists (CRLs) instead. There's nothing to staple.
- **HSTS preloading: not in any browser's list.** HSTS protects a reader only after their first visit. The **preload list** is built into browsers and covers the first visit too. Joining it means adding a `preload` flag and committing **every subdomain** of the main domain to HTTPS, which is easy to request and slow to undo. It's worth doing once I'm sure everything on the domain is HTTPS-only, but it isn't a decision to rush.

Finally, **HPKP** (public key pinning) shows **No**. That's correct: browsers have abandoned it because a mistake could lock visitors out of a site permanently.

## What I'll improve next

Both reports point to the same short list. Here it is, roughly in the order I plan to tackle it:

| Improvement | Effort | Trade-off |
|---|---|---|
| ~~Add a DNS CAA record~~ **Done** | Low: three DNS records | None for this site |
| **Replace `'unsafe-inline'` with a script hash** | Medium | The hash must be updated whenever the theme's inline script changes |
| **Add COOP and CORP headers** | Low: two lines of nginx config | None expected for a static blog, but worth testing with comments and analytics |
| **Align HTTP/3** | Low | Either open UDP 443 in the cloud firewall, or stop advertising HTTP/3 |
| **Restrict TLS 1.2 to GCM and ChaCha20 suites** | Low to medium | Drops support for IE 11 on older Windows and Safari 6 to 8 |
| **Add CSP violation reporting** | Medium | Needs somewhere to receive and review the reports |
| **Join the HSTS preload list** | Low to request, slow to undo | Commits every subdomain of the main domain to HTTPS permanently |

The **CSP hash** matters most for the score, since it's the only thing between this site and an A+ on securityheaders.com. It also needs the most care, because a theme update that changes the inline script would silently break the hash, and the toggle with it. That's another reason to check the site after every theme update.

**HSTS preloading** comes last deliberately. It's easy to request, but removing a domain from the list takes months, so I'd rather wait until I'm certain everything under the domain will always be HTTPS-only.

As each item is done, I'll re-run both scans and update this post with the new results.

## Wrap-up

Security scanners are useful, but the grade is the least interesting part of the report. The detail is where the value is: an A on securityheaders.com turned out to be one deliberate trade-off, an A+ on SSL Labs still had two weaker cipher suites, and a single "No" in the certificate section led to a real improvement, the CAA records, made while writing this post.

My advice is to run these scans regularly, read past the letter, and treat every finding as a question: *is this a risk for my site, and what would fixing it cost?*

That brings the *Hardening a Self-Hosted Blog* series to a close. Next, I'll turn from the blog to my **home lab**, where the real blue and purple team work begins.
