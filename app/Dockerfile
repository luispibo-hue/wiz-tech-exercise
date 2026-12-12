# Tasky todo app (MIT, github.com/jeffthorne/tasky), rebuilt for the Wiz technical exercise.
# Base images are kept as upstream (Go 1.19, Alpine 3.17), both out of support on purpose.
# The pipeline's Trivy scan reports the resulting CVEs.

# ---- Build stage: compile a static Go binary ----
FROM golang:1.19 AS build
WORKDIR /go/src/tasky
COPY . .
RUN go mod download
RUN CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o /go/src/tasky/tasky

# ---- Runtime stage: small Alpine image with only the binary and web assets ----
FROM alpine:3.17.0 AS release
WORKDIR /app
COPY --from=build /go/src/tasky/tasky .
COPY --from=build /go/src/tasky/assets ./assets

# Exercise requirement: the image must contain wizexercise.txt with my name.
# Validated in CI (docker run ... cat) and in the cluster (kubectl exec ... cat).
COPY wizexercise.txt /app/wizexercise.txt

EXPOSE 8080
ENTRYPOINT ["/app/tasky"]
