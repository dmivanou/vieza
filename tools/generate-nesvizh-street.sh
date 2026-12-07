#!/bin/sh
set -eu
cd "$(dirname "$0")/../App/Resources"

# Two differently filtered passes from the project's synthesized Mir traffic cue.
# Delays leave room for wind and park ambience between the street events.
ffmpeg -nostdin -loglevel error -y -i Mir-ambience-car.m4a \
  -filter_complex '[0:a]asplit=2[near][far];[near]lowpass=f=1200,volume=0.74,adelay=1600[a];[far]lowpass=f=530,volume=0.40,adelay=23900[b];[a][b]amix=inputs=2:normalize=0,apad=whole_dur=39,atrim=duration=39[out]' \
  -map '[out]' -map_metadata -1 -c:a alac -fflags +bitexact Nesvizh.06.street.m4a
