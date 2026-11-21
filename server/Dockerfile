# Build: docker build -t securechat-server .   (from the server/ folder)
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

# Restore first so the package layer is cached until a .csproj changes.
COPY src/SecureChat.Protocol/SecureChat.Protocol.csproj src/SecureChat.Protocol/
COPY src/SecureChat.Server/SecureChat.Server.csproj src/SecureChat.Server/
RUN dotnet restore src/SecureChat.Server/SecureChat.Server.csproj

COPY src/ src/
RUN dotnet publish src/SecureChat.Server/SecureChat.Server.csproj -c Release -o /app --no-restore

FROM mcr.microsoft.com/dotnet/runtime:10.0
# The image already has TLS, ICU, tzdata and the non-root "app" user. Only GSSAPI is missing:
# the networking stack loads libgssapi-krb5 at startup and logs an error without it.
RUN apt-get update \
    && apt-get install -y --no-install-recommends libgssapi-krb5-2 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=build /app .

# CA key and ca.crt live here. Mount a volume on it.
RUN mkdir -p /app/data && chown app:app /app/data
USER app

EXPOSE 9000
ENTRYPOINT ["dotnet", "SecureChat.Server.dll"]
