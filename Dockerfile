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
