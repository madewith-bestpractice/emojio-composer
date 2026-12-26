#!/bin/zsh
# Google Play pictures, step 1: captures the raw app screens in a light test lane.
#
#   run_test.sh <raw-dir> <fonts-dir> [test name filter]
#
# <fonts-dir> holds (none of it is committed; all open licences):
#   dl/v2.051.ttf              googlefonts/noto-emoji v2.051, fonts/NotoColorEmoji.ttf
#   NotoColorEmoji-sbix.ttf    noto_sbix.py dl/v2.051.ttf NotoColorEmoji-sbix.ttf
#   DroidSansMono.ttf          Android SDK, platforms/android-29/data/fonts
#   cap/                       Google Fonts: Fredoka.ttf, MPLUSRounded1c-ExtraBold.ttf, Jua-Regular.ttf
# Then: frame.py <raw> <fonts> <out>, sheets.py <out> <live> <sheets>, and
# bp-tools/screenshots/check_shots.py on every folder.
APP=${0:A:h:h:h}
export EMOJIO_PLAY_RAW=$1 EMOJIO_PLAY_FONTS=$2
LANE=${LANE_TEST:-/Volumes/GetawayCar/GitHub/bp-tools/lanes/lane_test.sh}
exec $LANE $APP "Emojio Play art" flutter test -j 1 test/visual/play_art_test.dart ${3:+--name=$3}
