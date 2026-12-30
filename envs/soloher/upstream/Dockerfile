# SoloHer's own site (github.com/keephopealive/soloher, Vite app in client/) as a static nginx container.
# Build context = a fresh clone's client/ folder, into which deploy.sh first copies this folder's files
# under _lp/ (plus .dockerignore). Nothing here is committed to SoloHer's repo.
FROM node:20-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY . .
# Their Cloudflare build: site at /, selling version, www.soloherbox.com link previews (.env.cloudflare).
# The recordings are proxied to soloher.pages.dev (their on/off switch lives there), so drop the local copies,
# along with the Cloudflare-only _redirects/_headers files (nginx.conf does the same job).
RUN npm run build:cloudflare \
 && rm -rf dist/audio dist/_redirects dist/_headers

FROM nginx:1.27-alpine
# Fills `resolver` in the template from /etc/resolv.conf (Fargate: VPC DNS) so proxied hosts re-resolve
ENV NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1
RUN rm /etc/nginx/conf.d/default.conf
COPY _lp/nginx.conf.template /etc/nginx/templates/default.conf.template
COPY _lp/pages-proxy.inc /etc/nginx/conf.d/pages-proxy.inc
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 3000
