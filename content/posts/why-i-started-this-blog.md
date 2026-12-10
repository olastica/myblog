---
title: "Hello, World: Why I'm Building This Security Blog"
date: 2026-12-09T21:40:00Z
draft: false
description: "A cybersecurity analyst's journey, why this blog exists, how it was built with security in mind, and what to expect from future posts."
categories: ["Career & Learning"]
tags: ["career", "hugo", "hardening"]
series: []
ShowToc: true
comments: true
---

## Introduction

Cybersecurity never stands still. Like much of computer science, it changes every day, and the arrival of AI has sped that change up dramatically. Attackers now use AI to automate reconnaissance, write more convincing phishing messages and adapt their techniques faster than ever. Defenders have access to the same tools, but keeping up takes deliberate, continuous effort.

As a cybersecurity analyst, I see this every day. My work centres on threat intelligence and vulnerability management: tracking what adversaries are doing, understanding which weaknesses matter most, and closing the gaps before they can be exploited. Doing that well means more than knowing today's tools. It means understanding how attacks work, how to detect them, and how to explain risk in terms the business can act on.

Computing has always been my hobby, especially the software side: understanding how programs work, how systems fit together and what happens when they break. I have a natural eye for detail, the kind of attention that notices when something doesn't look quite right. Learning Python gave me a way to turn that curiosity into tools of my own. Security brought it all together: I'd much rather be on the side that protects systems and the people who rely on them than on the side that breaks them.

So I'm investing in my development, both professionally and personally. My long-term goal is to build defensive tools of my own: to gain the depth of knowledge needed to turn what I learn about attackers into practical tools that help protect systems. This blog is part of that journey.

## Why this blog

I set up this blog to document my journey as a cybersecurity professional: what I'm learning, what I'm building, and what I get wrong along the way. Writing things down forces me to understand them properly, and sharing them gives others the chance to learn from my work, or to correct it.

The content will come from three places:

- **Work projects.** Some posts will draw on projects from my day job. These are adapted for publication and shared only with the appropriate permission, with sensitive details removed.
- **Personal projects.** Most of these will be open source, including the tools I build as I work towards my goal of creating defensive tooling.
- **My home lab.** An environment I own and control, where I can safely test attacks, build detections and experiment without putting real systems at risk.

One principle applies throughout: everything published here is sanitised, and any offensive testing is done only on systems I own or am authorised to test.

## How this blog was built

Before writing a single post, I wanted the platform itself to reflect the way I think about security. My requirements were simple: it had to be secure, low-maintenance, low-cost and fully under my control.

The result is a static site built with **Hugo** and the **PaperMod** theme. It's packaged in Docker, served by nginx behind a Traefik reverse proxy, and deployed with Coolify on my own cloud server. Every change goes through Git, and each push rebuilds and redeploys the site automatically.

A few of the security decisions behind it:

- **No database, no admin panel.** A static site removes whole classes of attack.
- **Hardened HTTP security headers**, including a strict Content Security Policy and HSTS, with TLS on every connection.
- **A minimal attack surface on the server**: only the ports that are actually needed are exposed.
- **Privacy by design.** Analytics are self-hosted and cookie-free, and they respect Do Not Track.
- **Resilience.** Off-site backups and a cost alert, so problems get noticed before they become expensive.

I verified the result rather than assuming it: the site scores **A+** on SSL Labs, with TLS 1.3 and post-quantum key exchange supported, and **A** on securityheaders.com, held back from A+ only by one deliberate trade-off in the Content Security Policy that I'll explain in the next post.

The full build, with configurations, design decisions and the lessons I learned along the way, is coming in the next post.

## What to expect

The posts here will follow the work of enterprise security operations, grounded in recognised frameworks: **NIST CSF 2.0** and **ISO/IEC 27001**. Rather than treating them as compliance checklists, I want to show how their principles play out in day-to-day decisions.

Here's what I'll be writing about:

- **Detection and response.** Following security incidents through their whole lifecycle: identification, triage, investigation and closure. That includes using SIEM queries and endpoint telemetry to correlate and validate suspicious activity, and working with engineering teams to improve detections and tooling.
- **Vulnerability and threat management.** Assessing advisories, CVEs and threat intelligence for their real impact on the business, then coordinating patching, tracking remediation and verifying that the fix actually worked.
- **Risk and governance.** Risk assessments of systems, SaaS products, vendors and AI solutions; evaluating third-party security evidence; and access reviews that keep least privilege a reality rather than a slogan.
- **Process and people.** Writing and improving incident-response playbooks, procedures and policies, and running phishing-awareness activities and incident tabletop exercises. Security depends on people as much as on technology.
- **Bringing it together.** An end-to-end investigation that combines all of the above and finishes with a prioritised improvement plan.
- **Home lab and projects.** Purple team exercises, detection engineering and the open-source tools I build along the way.

Some posts will be hands-on technical walkthroughs, others will be practical notes on process and decision-making. Where work isn't drawn from real projects, it's done in a controlled lab environment, often with fictional data.

## Conclusion

This blog is my public notebook: a place to document what I learn, test what I think I know, and work steadily towards building defensive tools of my own. I expect to get things wrong sometimes, and that's part of the point.

If you spot a mistake or know a better approach, I'd genuinely like to hear about it. Every post has a **Suggest a correction** link, you can leave a comment below, and you can find me on [GitHub](https://github.com/olastica) and [LinkedIn](https://www.linkedin.com/in/stephenogidan). To follow along, subscribe via [RSS](/index.xml).

Next up: a detailed walkthrough of how I built and hardened this blog, including the configurations, the trade-offs, and why the security headers score an A rather than an A+.

Thanks for reading.
