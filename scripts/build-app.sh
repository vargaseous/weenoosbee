#!/bin/sh
set -eu

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$project_dir"

swift build -c release --product Weenoosbee

app_dir="$project_dir/dist/Weenoosbee.app"
mkdir -p "$app_dir/Contents/MacOS"
cp "$project_dir/.build/release/Weenoosbee" "$app_dir/Contents/MacOS/Weenoosbee"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"

printf 'Built %s\n' "$app_dir"
