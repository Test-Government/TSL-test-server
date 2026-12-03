# TSL-test-server: creates, signs and serves trust lists for tests.
#
#   docker build -t tsl-test-server .
#   docker run --rm -p 8080:8080 \
#     -e SPRING_CONFIG_ADDITIONAL_LOCATION=file:examples/v5-vs-v6.yml tsl-test-server
#
# The jar has no trust list of its own: without a configuration the server stops at start.
# examples/ is in the image at /app/examples, and /app is the working directory, so the example
# configurations run as they are written. One's own configuration, templates and keystores are
# mounted and named with SPRING_CONFIG_ADDITIONAL_LOCATION (README.md, "Running the container").

# --- build: on the builder's own platform. The jar is the same for every architecture, so it is
# built once and each architecture's runtime stage copies it.
FROM --platform=$BUILDPLATFORM eclipse-temurin:21.0.13.1_2-jdk@sha256:c861c938f5ca89b5f2c22ac53d1dc270a1b029bace4fbccb6aa7966d569656d0 AS build
WORKDIR /src
# The wrapper and the build file first, in a layer of their own: a change of sources alone does
# not download Maven, its plugins and the dependencies again.
COPY --chmod=0755 mvnw ./
COPY .mvn ./.mvn
COPY pom.xml ./
# The wrapper's jar (wrapperUrl in .mvn/wrapper/maven-wrapper.properties) is fetched here and not
# by mvnw, which asks once, quietly, and goes on without it: several attempts, the server's
# answer in the build's output when they fail, and the bytes checked.
ARG MAVEN_WRAPPER_JAR_SHA256=e63a53cfb9c4d291ebe3c2b0edacb7622bbc480326beaa5a0456e412f52f066a
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
RUN url=$(sed -n 's/^wrapperUrl=//p' .mvn/wrapper/maven-wrapper.properties) \
    && for attempt in 1 2 3 4 5; do \
           if wget --no-verbose --server-response --timeout=30 --output-document=.mvn/wrapper/maven-wrapper.jar "$url"; then break; fi; \
           rm -f .mvn/wrapper/maven-wrapper.jar; \
           echo "attempt $attempt to fetch $url failed" >&2; \
           sleep $((attempt * 10)); \
       done \
    && echo "$MAVEN_WRAPPER_JAR_SHA256  .mvn/wrapper/maven-wrapper.jar" | sha256sum --check -
RUN ./mvnw --batch-mode --no-transfer-progress dependency:go-offline
COPY src ./src
RUN ./mvnw --batch-mode --no-transfer-progress package \
    && cp target/tsl-test-server-*.jar /tsl-test-server.jar

# --- runtime: a JRE, the jar and the examples. The entry point is the JVM itself.
FROM eclipse-temurin:21.0.13.1_2-jre-alpine@sha256:5d7689f47d670aca766b9503a70bccc2d73b4eb9221ae8f714ae958313c4ce70
COPY --from=build /tsl-test-server.jar /app/tsl-test-server.jar
COPY examples /app/examples
# The heap follows the container's memory limit. Set the variable to size it differently.
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75.0"
# A numeric user, so that "not root" can be checked without looking into the image. The server
# writes no file of its own; its embedded Tomcat wants a writable /tmp, so the root file system
# can be read-only when /tmp is a volume.
USER 65532:65532
WORKDIR /app
EXPOSE 8080
# Spring Boot's readiness address, on the default port: a configuration that sets another
# `server.port` makes this check fail, and whoever runs it that way overrides the check.
HEALTHCHECK --interval=30s --timeout=3s --start-period=60s --start-interval=2s \
  CMD wget -qO- http://127.0.0.1:8080/actuator/health/readiness >/dev/null || exit 1
# The JVM is process 1 and gets the stop signal itself. It ends on an OutOfMemoryError and does
# not limp on. That flag is here and not in JAVA_TOOL_OPTIONS, so that setting the variable does
# not drop it.
ENTRYPOINT ["java", "-XX:+ExitOnOutOfMemoryError", "-jar", "/app/tsl-test-server.jar"]
