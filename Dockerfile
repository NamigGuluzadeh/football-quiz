# Multiplayer server image.
#
# The build stage needs the Flutter SDK because this package declares a
# Flutter dependency, even though server.dart itself is pure Dart (it only
# pulls in lib/models.dart and lib/game.dart). The runtime stage carries
# just the compiled executable and the dataset, so the shipped image stays
# around 100 MB rather than the 2 GB of the builder.
FROM ghcr.io/cirruslabs/flutter:stable AS build
WORKDIR /app

# Dependencies first so edits to lib/ or server/ reuse this layer.
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

COPY lib/ lib/
COPY server/ server/
RUN dart compile exe server/server.dart -o /app/football-quiz-server

FROM debian:bookworm-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=build /app/football-quiz-server /app/football-quiz-server
# Served over HTTP to clients and read at startup for answer validation.
COPY assets/data/players.json /app/assets/data/players.json

EXPOSE 8790
CMD ["/app/football-quiz-server", "8790"]
