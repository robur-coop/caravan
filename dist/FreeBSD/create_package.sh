#!/bin/sh -e

# only execute anything if either
# - running under orb with package = caravan
# - not running under opam at all
if [ "$ORB_BUILDING_PACKAGE" != "caravan" -a "$OPAM_PACKAGE_NAME" != "" ]; then
    exit 0;
fi

basedir=$(realpath "$(dirname "$0")"/../..)
pdir=$basedir/dist/FreeBSD
bdir=$basedir/_build/install/default/bin
tmpd=$basedir/_build/stage
manifest=$tmpd/+MANIFEST
rootdir=$tmpd/rootdir
bindir=$rootdir/usr/local/bin

trap 'rm -rf $tmpd' 0 INT EXIT

mkdir -p "$bindir"

# stage client binary
install -U "$bdir/caravan" "$bindir/caravan"

# create +MANIFEST
flatsize=$(find "$rootdir" -type f -exec stat -f %z {} + |
               awk 'BEGIN {s=0} {s+=$1} END {print s}')

# "-" is not allowed in the version of a FreeBSD package
sed -e "s:%%FLATSIZE%%:${flatsize}:" -e "/^[Vv]ersion:/s/-/./g" "$pdir/MANIFEST" > "$manifest"

{
    printf '\nfiles {\n'
    find "$rootdir" -type f -exec sha256 -r {} + | sort |
        awk '{print "    " $2 ": \"" $1 "\"," }'
    printf '}\n'
} | sed -e "s:${rootdir}::" >> "$manifest"

# pkg records mtimes, use the date of the last commit to be reproducible
export SOURCE_DATE_EPOCH=$(git -C "$basedir" log -1 --pretty=format:%ct)
pkg create -t "$SOURCE_DATE_EPOCH" -r "$rootdir" -M "$manifest" -o "$basedir/"
mv "$basedir"/caravan-*.pkg "$basedir/caravan.pkg"
echo 'bin: [ "caravan.pkg" ]' > "$basedir/caravan.install"
echo 'doc: [ "README.md" ]' >> "$basedir/caravan.install"
