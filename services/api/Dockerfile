FROM dart:3.14.3 AS build

WORKDIR /app

COPY pubspec.yaml pubspec.lock ./
RUN dart pub get

COPY bin/ ./bin/
COPY lib/ ./lib/
RUN dart compile exe bin/server.dart -o /app/server

FROM dart:3.14.3

WORKDIR /app

# ApiServerTlsConfig validates certificate dates and key pairing with OpenSSL
# before binding. Keep OpenSSL in the runtime stage for the compiled server.
RUN apt-get update \
  && apt-get install -y --no-install-recommends openssl ca-certificates \
  && rm -rf /var/lib/apt/lists/*

COPY --from=build --chown=65532:65532 /app/server /app/server

USER 65532:65532
EXPOSE 8080

ENTRYPOINT ["/app/server"]
