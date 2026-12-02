# Flutter + Android SDK development image for the mobile/ app.
# Versions match the toolchain the app is built with outside the container.
FROM mcr.microsoft.com/devcontainers/base:ubuntu-24.04

ARG FLUTTER_VERSION=3.50.1
ARG ANDROID_CMDLINE_TOOLS_BUILD=13114758
ARG ANDROID_PLATFORM=android-36
ARG ANDROID_BUILD_TOOLS=36.0.0
ARG ANDROID_NDK=28.2.13676358

ENV ANDROID_HOME=/opt/android-sdk \
    ANDROID_SDK_ROOT=/opt/android-sdk \
    FLUTTER_ROOT=/opt/flutter \
    JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64 \
    PUB_CACHE=/home/vscode/.pub-cache
ENV PATH=${FLUTTER_ROOT}/bin:${PUB_CACHE}/bin:${ANDROID_HOME}/cmdline-tools/latest/bin:${ANDROID_HOME}/platform-tools:${PATH}

# JDK 21 for Gradle/AGP 9, plus what Flutter needs to unpack its SDK and run on Linux.
RUN apt-get update \
    && export DEBIAN_FRONTEND=noninteractive \
    && apt-get install -y --no-install-recommends \
        openjdk-21-jdk-headless \
        curl git unzip xz-utils zip \
        libglu1-mesa usbutils \
    && rm -rf /var/lib/apt/lists/*

# SDK folders and the cache folders mounted as named volumes belong to the dev user,
# so Gradle can download missing SDK parts and new volumes start with the right owner.
RUN mkdir -p ${ANDROID_HOME} ${FLUTTER_ROOT} ${PUB_CACHE} /home/vscode/.gradle /home/vscode/.claude \
    && chown -R vscode:vscode ${ANDROID_HOME} ${FLUTTER_ROOT} ${PUB_CACHE} /home/vscode/.gradle /home/vscode/.claude

USER vscode

# Android SDK: command-line tools, then the packages Flutter's Gradle plugin asks for.
RUN curl -fsSL -o /tmp/cmdline-tools.zip \
        "https://dl.google.com/android/repository/commandlinetools-linux-${ANDROID_CMDLINE_TOOLS_BUILD}_latest.zip" \
    && mkdir -p ${ANDROID_HOME}/cmdline-tools \
    && unzip -q /tmp/cmdline-tools.zip -d ${ANDROID_HOME}/cmdline-tools \
    && mv ${ANDROID_HOME}/cmdline-tools/cmdline-tools ${ANDROID_HOME}/cmdline-tools/latest \
    && rm /tmp/cmdline-tools.zip \
    && yes | sdkmanager --licenses > /dev/null \
    && sdkmanager --install \
        "platform-tools" \
        "platforms;${ANDROID_PLATFORM}" \
        "build-tools;${ANDROID_BUILD_TOOLS}" \
        "ndk;${ANDROID_NDK}" \
    && rm -rf /home/vscode/.android/cache

# Flutter SDK pinned to a release tag; precache only the Android artifacts.
RUN git clone --depth 1 --branch ${FLUTTER_VERSION} https://github.com/flutter/flutter.git ${FLUTTER_ROOT} \
    && flutter config --no-analytics --no-cli-animations \
    && flutter config --no-enable-web --no-enable-linux-desktop --no-enable-macos-desktop --no-enable-windows-desktop --no-enable-ios \
    && dart --disable-analytics \
    && flutter precache --android \
    && flutter config --android-sdk ${ANDROID_HOME} \
    && yes | flutter doctor --android-licenses > /dev/null \
    && flutter --version
