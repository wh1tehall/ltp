#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Verify that all RISC-V ELF files in given directories were built only for
# the extensions included in MARCH (e.g. rv64imac), using the Tag_RISCV_arch
# ELF attribute, which the linker merges from all input objects.
#
# Usage: MARCH=rv64gc [READELF=riscv64-linux-gnu-readelf] $0 DIR...

set -e

if [ -z "$MARCH" ] || [ $# -eq 0 ]; then
	echo "Usage: MARCH=rv64imac [READELF=...] $0 DIR..." >&2
	exit 1
fi

READELF="${READELF:-readelf}"
xlen=$(echo "$MARCH" | sed -n 's/^rv\(32\|64\).*/\1/p')
letters=$(echo "${MARCH%%_*}" | sed 's/^rv[0-9]*//; s/g/imafd/')

if [ -z "$xlen" ] || [ -z "$letters" ]; then
	echo "Invalid MARCH: '$MARCH'" >&2
	exit 1
fi

# Multi-letter extensions implied by the single-letter ones
allowed_z="zicsr zifencei"
case "$letters" in *m*) allowed_z="$allowed_z zmmul";; esac
case "$letters" in *a*) allowed_z="$allowed_z zaamo zalrsc";; esac
case "$letters" in *c*) allowed_z="$allowed_z zca";; esac
# Explicitly listed multi-letter extensions (e.g. rv64imac_zicond)
for ext in $(echo "$MARCH" | tr '_' ' ' | cut -d' ' -f2-); do
	[ "$ext" = "$MARCH" ] || allowed_z="$allowed_z $ext"
done

echo "Allowed: rv${xlen} [$letters] $allowed_z"

total=0
bad=0
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

find "$@" -type f > "$tmp"

while IFS= read -r f; do
	[ "$(head -c4 "$f" | od -An -c | tr -d ' \n')" = '177ELF' ] || continue
	total=$((total + 1))

	arch=$($READELF -A "$f" 2>/dev/null | sed -n 's/.*Tag_RISCV_arch: "\([^"]*\)".*/\1/p')
	if [ -z "$arch" ]; then
		echo "::error file=$f::missing Tag_RISCV_arch attribute"
		bad=$((bad + 1))
		continue
	fi

	case "$arch" in
	rv${xlen}*) ;;
	*) echo "::error file=$f::wrong XLEN: $arch"; bad=$((bad + 1)); continue;;
	esac

	extra=
	for tok in $(echo "${arch#rv$xlen}" | tr '_' ' '); do
		# strip version suffix, e.g. i2p1 -> i, zicsr2p0 -> zicsr
		ext=$(echo "$tok" | sed 's/[0-9][0-9]*p[0-9][0-9]*$//')
		case "$ext" in
		?)
			case "$letters" in *"$ext"*) continue;; esac
			[ "$ext" = i ] && continue;;
		*)
			case " $allowed_z " in *" $ext "*) continue;; esac;;
		esac
		extra="$extra $ext"
	done

	if [ -n "$extra" ]; then
		echo "::error file=$f::unexpected extensions:$extra ($arch)"
		bad=$((bad + 1))
	fi
done < "$tmp"

echo "Checked $total ELF files, $bad with unexpected ISA"

if [ "$total" -eq 0 ]; then
	echo "No ELF files found!" >&2
	exit 1
fi

[ "$bad" -eq 0 ]
