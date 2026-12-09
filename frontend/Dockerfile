# stage 1: build the React app into static files
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npm run build

# stage 2: serve the files with nginx, running as a non-root user
FROM nginxinc/nginx-unprivileged:mainline-alpine
LABEL org.opencontainers.image.source="https://github.com/dualangalakshan002/devops-task-manager"

# pick up security fixes that are newer than the base image
USER root
RUN apk upgrade --no-cache
USER 101

COPY nginx/00-upstream.conf nginx/01-status.conf nginx/default.conf /etc/nginx/conf.d/
COPY nginx/app.conf /etc/nginx/snippets/app.conf
COPY --from=build /app/dist /usr/share/nginx/html

EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -q --spider http://127.0.0.1:8080/healthz || exit 1