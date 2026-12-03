# Ola Ogidan — Security Notes

Source for my cybersecurity blog: blue team, purple team, home lab write-ups and open-source projects.

🌐 **Live site:** https://blog.localmandev.com

## About

Write-ups on detection engineering, threat hunting and adversary emulation, built and tested in my personal home lab. Views are my own and do not represent my employer.

## Stack

| Component | Choice |
|---|---|
| Static site generator | [Hugo](https://gohugo.io/) (pinned version, see `Dockerfile`) |
| Theme | [PaperMod](https://github.com/adityatelange/hugo-PaperMod) (git submodule) |
| Web server | nginx (Alpine) |
| Hosting | Self-hosted [Coolify](https://coolify.io/) on Oracle Cloud (arm64) |
| Reverse proxy / TLS | Traefik with Let's Encrypt |

## Security

This is a static site: no database, no admin panel, no server-side code.

- Security headers set in `nginx.conf`: HSTS, CSP, X-Frame-Options, X-Content-Type-Options, Referrer-Policy, Permissions-Policy
- `server_tokens off` to hide the nginx version
- Multi-stage Docker build: the final image contains only nginx and static files
- Hugo version pinned for reproducible builds
- [`security.txt`](https://blog.localmandev.com/.well-known/security.txt) for vulnerability reports

Found a security issue? Please follow the contact details in `security.txt` instead of opening a public issue.

## Local development

```bash
git clone --recurse-submodules git@github.com:olastica/myblog.git
cd myblog
hugo server -D        # http://localhost:1313 (includes drafts)
```

Requires Hugo v0.158.0 or newer.

New post:

```bash
hugo new content posts/my-post.md
```

Test the production build:

```bash
hugo --minify --gc
```

Test the container locally:

```bash
docker build -t myblog .
docker run --rm -p 8080:80 myblog    # http://localhost:8080
```

## Deployment

Every push to `main` triggers an automatic build and deploy on Coolify via the GitHub App. Risky changes (theme updates, CSP, Dockerfile) go through a branch and pull request first.

## Repository layout

```
archetypes/           # front matter template for new posts
assets/css/extended/  # custom CSS overrides
content/              # posts and pages
layouts/partials/     # theme overrides (favicons, comments)
static/               # favicons, security.txt
themes/PaperMod/      # theme (submodule)
Dockerfile            # pinned Hugo build + nginx
nginx.conf            # security headers and caching
hugo.yaml             # site configuration
TAXONOMY.md           # category and tag conventions
```

## Corrections

Spotted a mistake? Use the **Suggest a correction** link on any post to propose an edit, or open an issue.

## License

- **Content** (posts in `content/`): © Olasunkanmi Ogidan, licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- **Code** (configuration, CSS, Docker files): [MIT](https://opensource.org/licenses/MIT)
