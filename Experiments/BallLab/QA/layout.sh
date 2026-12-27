# Source after changing to the project root. A new version never overwrites
# a previous signed stage, its isolated proof or its build products.
pkg="$PWD/Experiments/BallLab"
version="$(plutil -extract CFBundleShortVersionString raw "$pkg/Info.plist")"
build="$(plutil -extract CFBundleVersion raw "$pkg/Info.plist")"
scratch="$PWD/.build/ball-lab-$version-$build"
qa="$PWD/.qa/ball-lab-$version-$build"
