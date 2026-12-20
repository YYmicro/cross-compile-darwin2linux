#!/bin/bash
# Run from macOS. The container only downloads Debian packages.
set -euo pipefail
cd "$(dirname "$0")"
root="$PWD/x86_64_sysroot"
if [[ -e "$root" || -L "$root" ]]; then
    echo "Refusing to overwrite $root" >&2
    exit 1
fi
work=$(mktemp -d "$PWD/.bullseye.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mirror=${MIRROR:-http://deb.debian.org/debian}

container run --rm --arch arm64 -v "$work:/out" debian:11 sh -eu -c '
    sed -i "s/deb.debian.org/mirrors.ustc.edu.cn/g" /etc/apt/sources.list
    sed -i "s|deb http://mirrors.ustc.edu.cn/debian-security|# deb http://mirrors.ustc.edu.cn/debian-security|g" /etc/apt/sources.list
    dpkg --add-architecture amd64
    apt-get update
    cd /out
    apt-get download libc6:amd64 libc6-dev:amd64 libgcc-10-dev:amd64 libgcc-s1:amd64 linux-libc-dev:amd64
' sh "$mirror"

sdk="$work/sysroot"
mkdir "$sdk"
for name in libc6 libc6-dev libgcc-10-dev libgcc-s1 linux-libc-dev; do
    packages=("$work"/"${name}"_*_amd64.deb)
    if [[ ${#packages[@]} -ne 1 || ! -f "${packages[0]}" ]]; then
        printf 'Expected one amd64 package for %s\n' "$name" >&2
        exit 1
    fi
    # A .deb is an ar archive. Only its data member contains installed files.
    ar -p "${packages[0]}" data.tar.xz | tar -xf - -C "$sdk"
done

# Convert absolute Linux symlinks to paths relative to their location.
find "$sdk" -type l -exec /usr/bin/perl -MFile::Spec -MFile::Basename -e '
    my $root = shift;
    for my $link (@ARGV) {
        my $target = readlink($link) // die "readlink $link: $!\n";
        next unless File::Spec->file_name_is_absolute($target);
        my $relative = File::Spec->abs2rel("$root$target", dirname($link));
        unlink($link) or die "unlink $link: $!\n";
        symlink($relative, $link) or die "symlink $link: $!\n";
    }
' "$sdk" {} +

test -f "$sdk/usr/include/stdio.h"
test -f "$sdk/lib/x86_64-linux-gnu/libc-2.31.so"
test -f "$sdk/lib64/ld-linux-x86-64.so.2"
mv "$sdk" "$root"
printf 'Sysroot ready: %s\n' "$root"
