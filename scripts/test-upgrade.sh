#!/bin/bash
# Upgrades an older package of Qubix OS to a new one, and checks that nothing of the user is lost. It installs, removes and purges
# packages and adds a user, so it is only for the arm64 container of Debian 13 in .github/workflows/build.yml.
#
#     CI=true scripts/test-upgrade.sh <older.deb> <new.deb>
set -euo pipefail

if [ "${CI:-}" != true ] || [ "$(id -u)" != 0 ] || [ $# != 2 ]; then
  echo "Usage, as root in a container that may be thrown away: CI=true scripts/test-upgrade.sh <older.deb> <new.deb>" >&2
  exit 2
fi
home=/home/ada
mine=/root/packages
apt_source=/etc/apt/sources.list.d/qubix-os.sources
sources="$(cd "$(dirname "$0")/.." && pwd)/packaging/apt/qubix-os.sources"
export DEBIAN_FRONTEND=noninteractive

step() { echo "== $1"; }
fail() {
  echo "FAILED: $1" >&2
  exit 1
}
as_ada() { runuser -u ada -- env HOME="$home" "$@"; }
install() { apt-get install -y --no-install-recommends --reinstall --allow-downgrades "$1"; }
version_of() { dpkg-deb -f "$1" Version; }
is_installed() { [ "$(dpkg-query -W -f='${Version}' qubix-os)" = "$(version_of "$1")" ] || fail "$2 didn't install $(version_of "$1")."; }
state_of() { dpkg-query -W -f='${db:Status-Status}' qubix-os 2>/dev/null || true; }
# The checksums of what the user had before the first upgrade. sha256sum names each file that differs or is gone.
user_files_are_whole() { (cd "$home" && sha256sum --check --quiet /root/user-files.sha256) || fail "$1 changed files of the user."; }
# Every file is as in the package. After going back, dpkg still knows the file of the repository, which 0.1.0 doesn't have, and
# qubix-update has put it aside. So with "older" and 0.1.0 exactly that one may be missing, and its copy has to be there. Every later version
# has the file.
package_is_whole() {
  local said
  [ "$(state_of)" = installed ] || fail "$1 left the package in the state '$(state_of)'."
  said=$(dpkg --verify qubix-os 2>&1) || fail "dpkg can't verify the package after this: $1. It says: $said"
  if [ "${2:-}" = older ] && [ "$(version_of "$older")" = 0.1.0 ]; then
    said=$(grep -vxF "missing   c $apt_source" <<<"$said") || true
    [ ! -e $apt_source ] || fail "apt still reads the repository, and the older version has no key for it."
    cmp $apt_source.dpkg-removed "$sources" || fail "The file of the repository wasn't put aside as it was."
  fi
  [ -z "$said" ] || fail "$1 left files that differ from the package: $said"
}
# A field of the JSON on the standard input has this value, also written as JSON.
json_has() { python3 -c 'import json, sys; found = json.load(sys.stdin)[sys.argv[1]]; sys.exit(None if found == json.loads(sys.argv[2]) else f"{sys.argv[1]} is {found!r}")' "$1" "$2"; }

# Both packages with their checksums, as qubix-update wants them. Between two releases the new one still has the number of the released
# one, and that would be no upgrade for dpkg. Then the same files are packed again with a higher number.
mkdir -p "$mine"
older="$mine/$(basename "$1")"
cp "$1" "$older"
if dpkg --compare-versions "$(version_of "$2")" gt "$(version_of "$older")"; then
  new="$mine/$(basename "$2")"
  cp "$2" "$new"
else
  higher="$(version_of "$older" | cut -d. -f1,2).$(($(version_of "$older" | cut -d. -f3) + 1))"
  new="$mine/qubix-os_${higher}_arm64.deb"
  dpkg-deb -R "$2" "$mine/unpacked"
  sed -i "s/^Version: .*/Version: $higher/" "$mine/unpacked/DEBIAN/control"
  dpkg-deb --root-owner-group -b "$mine/unpacked" "$new"
  rm -rf "$mine/unpacked"
fi
for file in "$older" "$new"; do (cd "$mine" && sha256sum "$(basename "$file")" >"$file.sha256"); done
dpkg --compare-versions "$(version_of "$new")" gt "$(version_of "$older")" || fail "The new package isn't newer than the older one."

step "Install $(basename "$older")"
install "$older"
package_is_whole "Installing the older version"
is_installed "$older" "The first installation"

step "Make files as a user of that version has them"
useradd --create-home ada
as_ada mkdir -p "$home/.config/qubix" "$home/.local/state/qubix/editor" "$home/.local/share/qubix/apps/pet" "$home/tracks" "$home/python" "$home/photos" "$home/recordings"
put() { as_ada tee "$home/$1" >/dev/null; }
put .config/qubix/home.conf <<<$'page files, settings, terminal, network, ssh, tailscale\npage keyboard, messages\nhidden gps'
put .config/qubix/settings.conf <<<$'theme orange\nbrightness 60'
put .config/qubix/launcher <<<qubix
put .config/qubix/snake.conf <<<$'# The best scores of Snake.\nbest 420'
put .config/qubix/trace.conf <<<$'level 17'
put .config/qubix/bank-shot.conf <<<$'level 9'
put .local/state/qubix/scores <<<$'tree 12'
put .local/state/qubix/editor/draft <<<'An unsaved line.'
put .local/share/qubix/apps/pet/app.conf <<<$'name = pet\nlanguage = zig'
put notes.md <<<'My notes.'
put tracks/walk.gpx <<<'<gpx/>'
put python/hello.py <<<'print("hello")'
put photos/one.jpg <<<'A picture.'
put recordings/talk.wav <<<'A sound.'
(cd "$home" && find .config .local notes.md tracks python photos recordings -type f -print0 | sort -z | xargs -0 sha256sum) >/root/user-files.sha256
[ "$(wc -l </root/user-files.sha256)" = 14 ] || fail "The files of the user weren't all made."

step "Upgrade to $(basename "$new")"
install "$new"
package_is_whole "The upgrade"
user_files_are_whole "The upgrade"
is_installed "$new" "The upgrade"
[ "$(stat -c '%a %U' /var/cache/qubix-updates)" = "755 root" ] || fail "The folder for updates isn't right."
[ -s /usr/share/keyrings/qubix-os-archive-keyring.gpg ] && [ -f $apt_source ] || fail "The APT repository isn't set up."
# Nobody has fetched the index yet, and apt leaves such a target out unless it is told not to look for its Release file.
apt-get indextargets --no-release-info --format '$(SITE)' | grep -x 'https://apt.qubik65536.top/apt/*' >/dev/null || fail "apt doesn't read the file of the repository."
grep -qx 'Signed-By: /usr/share/keyrings/qubix-os-archive-keyring.gpg' $apt_source || fail "The repository isn't tied to our key."

step "Start the tools"
qubix-update --help
qubix-backup --help
if qubix-update --json >/tmp/said; then fail "qubix-update without a command has to fail."; fi
json_has ok false </tmp/said

step "Save the user's files, lose them and bring them back"
as_ada qubix-backup --export "$home/saved.tar.gz" --include-media --json | tee /tmp/said
json_has entries 14 </tmp/said
[ "$(stat -c '%a %U' "$home/saved.tar.gz")" = "600 ada" ] || fail "Others may read the backup."
as_ada qubix-backup --verify "$home/saved.tar.gz"
rm -rf "$home/.config" "$home/.local" "$home/notes.md" "$home/tracks" "$home/python" "$home/photos" "$home/recordings"
# As root for a user, as over ADB.
qubix-backup --restore "$home/saved.tar.gz" --user ada
user_files_are_whole "The backup"
[ -z "$(find "$home" ! -user ada)" ] || fail "Restored files don't belong to the user."

step "Install with qubix-update, and go back"
# The older version has no qubix-update, so a copy goes on from there.
tool=/root/qubix-update
cp /usr/bin/qubix-update "$tool"
rm "$new.sha256"
if "$tool" --file "$new" --json >/tmp/said; then fail "A package without a checksum has to be refused."; fi
(cd "$mine" && sha256sum "$(basename "$new")" >"$new.sha256")
"$tool" --file "$older" --json | tee /tmp/said
json_has installed_version "\"$(version_of "$older")\"" </tmp/said
is_installed "$older" "qubix-update --file"
package_is_whole "Going back with --file" older

"$tool" --file "$new" --json | tee /tmp/said
json_has installed_version "\"$(version_of "$new")\"" </tmp/said
json_has rollback_version "\"$(version_of "$older")\"" </tmp/said
is_installed "$new" "The second upgrade"
package_is_whole "The second upgrade"
cmp "/var/cache/qubix-updates/packages/$(awk '$1 == "previous" { print $2 }' /var/cache/qubix-updates/kept).deb" "$older" || fail "The package for the rollback isn't the one that was released."
[ -f $apt_source ] || fail "The file of the repository didn't come back."

qubix-update --rollback --json | tee /tmp/said
is_installed "$older" "The rollback"
package_is_whole "The rollback" older
user_files_are_whole "The rollback"
"$tool" --rollback --json | tee /tmp/said
is_installed "$new" "The second rollback"
package_is_whole "The second rollback"
user_files_are_whole "The second rollback"
qubix-update --last-result --json | cmp - /tmp/said || fail "The last result wasn't kept."
# The same package once more must not push the older one out.
qubix-update --file "$new" --json | tee /tmp/said
json_has rollback_version "\"$(version_of "$older")\"" </tmp/said

step "Go back from a version that dpkg can't configure"
dpkg-deb -R "$new" "$mine/unpacked"
sed -i "s/^Version: .*/Version: 99.0.0/" "$mine/unpacked/DEBIAN/control"
printf '#!/bin/sh\nexit 1\n' >"$mine/unpacked/DEBIAN/postinst"
dpkg-deb --root-owner-group -b "$mine/unpacked" "$mine/qubix-os_99.0.0_arm64.deb"
(cd "$mine" && sha256sum qubix-os_99.0.0_arm64.deb >qubix-os_99.0.0_arm64.deb.sha256)
for try in first second; do
  if qubix-update --file "$mine/qubix-os_99.0.0_arm64.deb" --json >/tmp/said; then fail "The $try installation of a broken package has to fail."; fi
  json_has rollback_version "\"$(version_of "$new")\"" </tmp/said
  json_has installation_complete false </tmp/said
done
qubix-update --rollback --json | tee /tmp/said
is_installed "$new" "The rollback from a broken version"
package_is_whole "The rollback from a broken version"
user_files_are_whole "The rollback from a broken version"
[ -z "$(find /var/cache/qubix-updates -name 'staging.*' -o -name '*.new' -o -name 'run.*')" ] || fail "Unfinished work was left behind."
for file in /var/cache/qubix-updates/packages/*; do
  grep -q " $(basename "$file" .deb) " /var/cache/qubix-updates/kept || fail "A package that nobody needs was left behind."
done

step "Install the very file, and not what the repository has"
# Two builds with the same version and the same size. apt takes them for the same package, and would install the one that it knows.
pack() {
  rm -rf "$mine/unpacked"
  dpkg-deb -R "$new" "$mine/unpacked"
  sed -i "s/^Version: .*/Version: 98.0.0/" "$mine/unpacked/DEBIAN/control"
  printf %s "$2" >"$mine/unpacked/usr/share/doc/qubix-os/build"
  printf '%s  usr/share/doc/qubix-os/build\n' "$(printf %s "$2" | md5sum | cut -d ' ' -f 1)" >>"$mine/unpacked/DEBIAN/md5sums"
  dpkg-deb --root-owner-group -Znone -b "$mine/unpacked" "$1"
  (cd "$(dirname "$1")" && sha256sum "$(basename "$1")" >"$1.sha256")
}
# apt reads it as a user of its own, who may not look into /root.
repository=/srv/repository
mkdir -p $repository
pack "$mine/ours.deb" A
pack $repository/theirs.deb B
[ "$(wc -c <"$mine/ours.deb")" = "$(wc -c <$repository/theirs.deb)" ] || fail "The two builds don't have the same size."
(
  cd $repository
  dpkg-deb -f theirs.deb
  echo "Filename: ./theirs.deb"
  echo "Size: $(wc -c <theirs.deb)"
  echo "SHA256: $(cut -d ' ' -f 1 theirs.deb.sha256)"
) >$repository/Packages
echo "deb [trusted=yes] file:$repository ./" >/etc/apt/sources.list.d/test.list
apt-get update -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/test.list -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0
build_is() { [ "$(cat /usr/share/doc/qubix-os/build)" = "$1" ] || fail "$2 installed the build of the repository."; }
qubix-update --file "$mine/ours.deb" --json | tee /tmp/said
json_has rollback_version "\"$(version_of "$new")\"" </tmp/said
build_is A "qubix-update --file"
qubix-update --rollback
qubix-update --rollback
build_is A "The second rollback"
rm /etc/apt/sources.list.d/test.list
qubix-update --rollback
is_installed "$new" "Going back from that build"

step "Go back to a version that has neither the key nor this program, and can't be configured"
if [ "$(version_of "$older")" = 0.1.0 ]; then
  rm -rf "$mine/unpacked"
  dpkg-deb -R "$older" "$mine/unpacked"
  printf '#!/bin/sh\nexit 1\n' >"$mine/unpacked/DEBIAN/postinst"
  chmod 755 "$mine/unpacked/DEBIAN/postinst"
  dpkg-deb --root-owner-group -b "$mine/unpacked" "$mine/broken.deb"
  (cd "$mine" && sha256sum broken.deb >broken.deb.sha256)
  if "$tool" --file "$mine/broken.deb" --json >/tmp/said; then fail "A version that can't be configured has to fail."; fi
  [ ! -e $apt_source ] || fail "apt still reads the repository, and this version has no key for it."
  # The answer says what to type, and that has to help.
  type=$(python3 -c 'import json, re, sys; print(re.search("type sudo (apt install .*[.]deb) for", json.load(sys.stdin)["message"])[1])' </tmp/said)
  $type -y
  is_installed "$new" "What the answer says"
  package_is_whole "What the answer says"
  [ -f $apt_source ] || fail "The file of the repository didn't come back."
fi

step "Keep what the administrator changed"
echo 'Enabled: no' >>$apt_source
install "$new"
grep -q '^Enabled: no$' $apt_source || fail "An update replaced a changed settings file."

step "Remove it, and install it again"
apt-get remove -y qubix-os
[ ! -e $apt_source ] || fail "apt still reads a repository whose key is gone."
[ -d /var/cache/qubix-updates ] || fail "Removing deleted the version from before."
user_files_are_whole "Removing"
install "$new"
grep -q '^Enabled: no$' $apt_source || fail "The changed settings file didn't come back."

step "Purge it"
apt-get purge -y qubix-os
[ -z "$(ls -d $apt_source* /var/cache/qubix-updates 2>/dev/null)" ] || fail "Purging left files of the package."
user_files_are_whole "Purging"
echo "All is well."
