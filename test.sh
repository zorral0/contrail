#!/bin/sh
# Runs the tests. Without Xcode, Swift needs to be told where its Testing framework is.
cd "$(dirname "$0")" || exit 1
D=/Library/Developer/CommandLineTools/Library/Developer
case "$(xcode-select -p)" in
*CommandLineTools*) exec swift test --scratch-path .build/tests -Xswiftc -F -Xswiftc "$D/Frameworks" -Xlinker -F -Xlinker "$D/Frameworks" -Xlinker -rpath -Xlinker "$D/Frameworks" -Xlinker -rpath -Xlinker "$D/usr/lib" "$@" ;;
*) exec swift test "$@" ;;
esac
