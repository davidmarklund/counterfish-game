# Spelservern för Counterfish: Godot utan grafik som kör projektet med
# --server. Byggs för både vanliga datorer (amd64) och ARM (arm64, t.ex.
# Oracle Clouds gratisservrar).
#
#   docker build -t counterfish-server .
#   docker run -p 27015:27015 counterfish-server

FROM debian:bookworm-slim AS godot
ARG GODOT_VERSION=4.7.2
ARG TARGETARCH
RUN apt-get update \
	&& apt-get install -y --no-install-recommends ca-certificates wget unzip \
	&& rm -rf /var/lib/apt/lists/*
RUN case "$TARGETARCH" in \
		arm64) ARCH=arm64 ;; \
		*) ARCH=x86_64 ;; \
	esac \
	&& wget -q -O /tmp/godot.zip \
		"https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.${ARCH}.zip" \
	&& unzip -q /tmp/godot.zip -d /tmp/godot \
	&& mv /tmp/godot/Godot_v${GODOT_VERSION}-stable_linux.${ARCH} /usr/local/bin/godot \
	&& chmod +x /usr/local/bin/godot

FROM debian:bookworm-slim
RUN apt-get update \
	&& apt-get install -y --no-install-recommends ca-certificates libfontconfig1 \
	&& rm -rf /var/lib/apt/lists/* \
	&& useradd --create-home spel
COPY --from=godot /usr/local/bin/godot /usr/local/bin/godot
WORKDIR /spel
COPY --chown=spel:spel . .
USER spel
# Godot importerar projektets resurser en gång, när avbildningen byggs
RUN godot --headless --path /spel --import || true
ENV PORT=27015
EXPOSE 27015/tcp
CMD ["sh", "-c", "exec godot --headless --path /spel -- --server --port=${PORT}"]
