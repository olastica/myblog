---
title: "Hardening a Self-Hosted Blog, Part 1: Build & Deploy"
date: 2026-12-14T22:45:00Z
draft: false
description: "The design choices, architecture and reproducible Docker build behind this self-hosted Hugo blog."
categories: ["Home Lab"]
tags: ["hugo", "docker", "coolify", "traefik"]
series: ["Hardening a Self-Hosted Blog"]
ShowToc: true
comments: true
---

## Introduction

In my [first post](/posts/why-i-started-this-blog/), I promised a closer look at how this blog was built, and why its security headers score an A rather than an A+. This series keeps that promise.

I wanted the platform itself to reflect how I think about security: deliberate choices, a small attack surface, and results I can verify instead of assume. Over three posts, I'll walk through the whole process:

- **Part 1: Build & Deploy** (this post). The design choices, the architecture, and a reproducible build pipeline.
- **Part 2: Hardening & Verification.** Security headers, TLS, firewall rules, privacy and backups, plus the lessons I learned along the way.
- **Part 3: Reading the Scan Results.** A line-by-line look at what SSL Labs and securityheaders.com actually report.

If you're thinking of self-hosting a blog, or just want to see how small decisions add up to a more secure site, this series is for you.

## Requirements and design choices

Before choosing any tools, I wrote down what the blog needed to be:

- **Secure:** as small an attack surface as possible.
- **Low-maintenance:** I want to spend time writing, not patching.
- **Low-cost:** no recurring fees beyond what I already pay for.
- **Under my control:** my domain, my server, my configuration.

### Static site or CMS?

A content management system such as WordPress or Ghost is convenient, but it brings a database, an admin login, plugins and server-side code, and each of those needs securing and updating. A **static site** turns the whole blog into plain HTML, CSS and JavaScript at build time. There's no database to inject into, no login page to brute-force, and no plugins to exploit. For a blog, that removes whole classes of attack at once.

### Why Hugo and PaperMod

**Hugo** is a fast static site generator distributed as a single binary. Posts are Markdown files kept in Git, so every change is versioned and reviewable. **PaperMod** is a clean, lightweight theme with the features a technical blog needs: code highlighting with copy buttons, tables of contents, search and dark mode.

### Why self-host?

Free platforms like GitHub Pages would have worked, but GitHub Pages doesn't let you set custom HTTP security headers, and I wanted full control over those. I also already had a cloud server running Coolify, so self-hosting added little cost. The trade-off is responsibility: if something is misconfigured, it's on me. For a security blog, being able to show that work is part of the point.

## Architecture

The setup has two flows: how a reader's request reaches a page, and how a new post reaches the site.

### Serving a page

![How a page is served: browser to cloud firewall to Traefik to nginx](/images/serving-a-page.svg)

Traefik is the only component that faces the internet. It handles HTTPS and forwards each request to the nginx container over Docker's internal network. The container itself is never exposed directly.

### Publishing a post

![How a post is published: Markdown to GitHub to Coolify to live site](/images/publishing-a-post.svg)

I write posts locally and preview them with `hugo server`. When I push to GitHub, Coolify receives a webhook, builds a fresh Docker image and swaps it in for the running container. There's nothing to upload by hand and nothing to edit on the server.

## The build: reproducible by design

The site is built and served by a single Dockerfile with two stages:

```dockerfile
# Stage 1: build the site with a pinned Hugo version
FROM alpine:3 AS build
ARG HUGO_VERSION=0.171.0
ARG TARGETARCH
WORKDIR /tmp/hugo
RUN apk add --no-cache curl ca-certificates \
 && base="https://github.com/gohugoio/hugo/releases/download/v${HUGO_VERSION}" \
 && file="hugo_${HUGO_VERSION}_linux-${TARGETARCH}.tar.gz" \
 && curl -fsSLO "${base}/${file}" \
 && curl -fsSL "${base}/hugo_${HUGO_VERSION}_checksums.txt" | grep " ${file}\$" | sha256sum -c - \
 && tar -xzf "${file}" -C /usr/local/bin hugo \
 && hugo version
WORKDIR /src
COPY . .
RUN hugo --minify --gc

# Stage 2: serve only the generated files
FROM nginx:alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /src/public /usr/share/nginx/html
EXPOSE 80
```

**Stage 1** downloads a specific Hugo release, checks it against the official checksum, and builds the site. **Stage 2** starts from a clean nginx image and copies in only the generated HTML. Hugo, curl and the source files never reach the final image, so there's less in production to attack or patch.

### Why pin the version?

My first deployment used a popular community Hugo image tagged `latest`. The site built fine on my PC, where I had a recent Hugo installed, but the server build failed with:

```text
ERROR => hugo v0.158.0 or greater is required for hugo-PaperMod to build
```

The server runs on **arm64**, and the arm64 build of that image was several versions behind the x86 one. Same tag, different contents, depending on the CPU.

Pinning `HUGO_VERSION` fixed it. My PC and the server now build with exactly the same Hugo, and `TARGETARCH` (set automatically by Docker) picks the right download for each CPU. A version only changes when I change it.

## Wrap-up

The blog now has a solid foundation. It's a static site with no database or admin panel, built by a pinned, checksum-verified pipeline, and deployed automatically on every push. The final container holds nothing but nginx and HTML.

A good build is only half the job, though. In [Part 2: Hardening & Verification](/posts/hardening-blog-part-2-hardening-verification/), I'll cover what sits around it: security headers and the Content Security Policy, TLS, closing unnecessary ports on the server, privacy-friendly analytics, backups, and the mistakes I made along the way.
