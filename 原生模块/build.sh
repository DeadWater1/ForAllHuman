#!/bin/bash
set -eu
cd "$(dirname "$0")"
root="$PWD"
cpp="${1:?Pass the path to the extracted godot-cpp 10.0.1-stable source}"
cd "$cpp"
python3 -m SCons -j6 platform=macos arch=arm64 api_version=4.8 target=template_release build_profile="$root/profile.json"
dest="$root/../Godot/bin/libsiege.dylib"
clang++ -O3 -std=c++17 -arch arm64 -fvisibility=hidden -dynamiclib -fno-exceptions -DMACOS_ENABLED -DUNIX_ENABLED -Iinclude -Igen/include -Igdextension "$root/siege.cpp" bin/libgodot-cpp.macos.template_release.arm64.a -o "$dest" -Wl,-install_name,@rpath/libsiege.dylib
codesign --force --sign - "$dest"
