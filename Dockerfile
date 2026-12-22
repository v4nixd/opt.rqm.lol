FROM mcr.microsoft.com/powershell:latest AS build
WORKDIR /src
COPY . .
RUN pwsh -NoProfile -File build.ps1

FROM caddy:2-alpine
COPY Caddyfile /etc/caddy/Caddyfile
COPY --from=build /src/dist /srv
