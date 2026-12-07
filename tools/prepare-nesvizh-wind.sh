#!/bin/sh
set -eu
recording=${1:?Expected the public Freesound preview for TRP 573823}
resources="$(dirname "$0")/../App/Resources"

# TRP, Freesound 573823, public HQ preview, CC0. Toronto, Ontario.
# Filter the midsection and crossfade its last and first 1.6 seconds.
ffmpeg -nostdin -loglevel error -y -i "$recording" \
  -filter_complex '[0:a]atrim=start=8:end=44,asetpts=PTS-STARTPTS,highpass=f=100,lowpass=f=1700,volume=11dB,asplit=3[body][end][start];[body]atrim=start=1.6:end=34.4,asetpts=PTS-STARTPTS[middle];[end]atrim=start=34.4,asetpts=PTS-STARTPTS[tail];[start]atrim=end=1.6,asetpts=PTS-STARTPTS[head];[tail][head]acrossfade=d=1.6:c1=tri:c2=tri[join];[middle][join]concat=n=2:v=0:a=1[out]' \
  -map '[out]' -map_metadata -1 -ar 24000 -c:a alac -fflags +bitexact "$resources/Nesvizh.06.wind.m4a"
