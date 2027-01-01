# syntax=docker/dockerfile:1
# The gdelt-lake image: a static-ish Go binary (DuckDB linked in through cgo) on a minimal runtime image.
#   docker build -t gdelt-lake .                 the runtime image
#   docker build --target test -t gdelt-lake-test .   adds lake-accept, for scripts/accept.sh

FROM golang:1.27.5-trixie@sha256:9e90ede802d84ae4c908cea5ebd9751386bd5c925d94e51c45b38844341e4e50 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=1 go build -trimpath -ldflags="-s -w" -o /out/gdelt-lake ./cmd/gdelt-lake \
 && mkdir -p /out/lake /out/scratch
# The licence (and NOTICE) files of everything compiled into the binary, plus Go's own, shipped with the image.
# go-licenses warns about every package with assembly; keep its output for failures only.
RUN go tool go-licenses save ./cmd/gdelt-lake --save_path /out/licenses 2>/tmp/go-licenses.log \
    || { cat /tmp/go-licenses.log; exit 1; } \
 && mkdir -p /out/licenses/go.dev/go && cp "$(go env GOROOT)/LICENSE" /out/licenses/go.dev/go/LICENSE

# Test tooling for scripts/accept.sh: a fake GDELT and a lake checker. Never shipped.
FROM build AS test
RUN CGO_ENABLED=1 go build -trimpath -o /out/lake-accept ./cmd/lake-accept
ENTRYPOINT ["/out/lake-accept"]

FROM gcr.io/distroless/cc-debian13:nonroot@sha256:147226966a55b5d45e282d5c504872f2b0abcc2ef2a3a7eba44f8e175f872bdd AS runtime
COPY --from=build /out/gdelt-lake /usr/local/bin/gdelt-lake
COPY --from=build /out/licenses /usr/share/licenses/gdelt-lake
# Mount points owned by the non-root user, so empty named volumes take that ownership.
COPY --from=build --chown=65532:65532 /out/lake /lake
COPY --from=build --chown=65532:65532 /out/scratch /scratch
USER 65532:65532
ENV LAKE_STORAGE=local LAKE_LOCAL_ROOT=/lake LAKE_TEMP_DIR=/scratch
# A run-once job (or a loop with --every): there's no server to health-check.
ENTRYPOINT ["/usr/local/bin/gdelt-lake"]
CMD ["run"]
