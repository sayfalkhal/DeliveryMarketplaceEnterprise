FROM dart:3.14.3 AS build

WORKDIR /app

COPY pubspec.yaml pubspec.lock ./
RUN dart pub get

COPY bin/ ./bin/
COPY lib/ ./lib/
RUN dart compile exe bin/server.dart -o /app/server

FROM dart:3.14.3

WORKDIR /app
COPY --from=build --chown=65532:65532 /app/server /app/server

USER 65532:65532
EXPOSE 8080

ENTRYPOINT ["/app/server"]
