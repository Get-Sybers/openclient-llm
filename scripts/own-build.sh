#!/bin/sh
#
# Writes a copy of the project that you can sign with an Apple account of your own.
#
# The identifiers in this repository belong to its author's account, and Xcode
# signs them for nobody else. The copy has yours instead. The repository stays
# as it is, so a pull never runs into a conflict.
#
#   sh scripts/own-build.sh --id com.example.openclient --team ABCDE12345
#   sh scripts/own-build.sh        after a pull: the copy again, with the same answers
#
# --id <identifier>   What your app is called at Apple. Nobody else may use it.
# --team <team>       The ten characters of your team. Without it you choose the team in Xcode,
#                     once for the whole project, and the next copy keeps what you chose.
# --name <name>       The name below the icon, and of the Mac app's file. Default: OpenClient.
# --free              For an account without a paid membership: without iCloud and push.
# --to <folder>       Where the copy goes. Default: openclient-own, beside the repository.
# --help              Shows this.

set -eu

readonly author=com.artcc.openclient-llm
readonly author_team=Q4X55987WE

fail() {
    echo "own-build: $1" >&2
    exit 1
}

# Replaces in place, with the same sed on macOS and Linux.
edit() {
    file=$1
    shift
    sed "$@" "$file" > "$file.new"
    cat "$file.new" > "$file"
    rm "$file.new"
}

# Drops a key of an entitlements file with its value: one line, or an array.
drop_key() {
    edit "$1" -e "/<key>$2<\/key>/{" -e "N" -e "/<array>/{" -e ":more" -e "N" -e "/<\/array>/!b more" -e "}" -e "d" -e "}"
}

root=$(cd "$(dirname "$0")/.." && pwd -P)
id='' team='' name='' free='' to=$(dirname "$root")/openclient-own

while [ $# -gt 0 ]; do
    case $1 in
        --free) free=yes ;;
        --id | --team | --name | --to)
            [ $# -gt 1 ] || fail "$1 needs a value"
            case $1 in
                --id) id=$2 ;;
                --team) team=$2 ;;
                --name) name=$2 ;;
                --to) to=$2 ;;
            esac
            shift
            ;;
        --help) sed -n '3,/^$/s/^# \{0,1\}//p' "$0" && exit 0 ;;
        *) fail "unknown option $1. See sh $0 --help" ;;
    esac
    shift
done

case $to in /*) ;; *) to=$(pwd -P)/$to ;; esac
answers=$to/.own-build
project=$to/openclient-llm.xcodeproj/project.pbxproj

if [ -z "$id" ]; then
    [ -f "$answers" ] || fail "say what your app is called, for example --id com.example.openclient"
    { read -r id && read -r known_team && read -r known_name && read -r known_free; } < "$answers"
    known_team=${known_team:-$(sed -n 's/^.*DEVELOPMENT_TEAM = "*\([A-Z0-9]\{10\}\)"*;$/\1/p' "$project" | head -n 1)}
    team=${team:-$known_team} name=${name:-$known_name} free=${free:-$known_free}
fi
name=${name:-OpenClient}

echo "$id" | grep -Eq '^[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z0-9-]+)+$' || fail "$id is not an identifier like com.example.openclient"
case $id in com.artcc.*) fail "$id belongs to the author's account" ;; esac
[ -z "$team" ] || echo "$team" | grep -Eq '^[A-Z0-9]{10}$' || fail "$team is not a team: it has ten capital letters and digits"
echo "$name" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9 ._-]*$' || fail "the name may have letters, digits, spaces, dots and dashes"

# The copy is a second checkout of this repository. Only what git knows is put back in it.
commit=$(git -C "$root" rev-parse HEAD)
if [ -e "$to" ]; then
    [ -f "$answers" ] || fail "$to is there already, and this script did not make it"
    git -C "$to" checkout --quiet --force --detach "$commit"
else
    git -C "$root" worktree prune
    git -C "$root" worktree add --quiet --detach "$to" "$commit"
fi
printf '%s\n' "$id" "$team" "$name" "$free" > "$answers"
case $to in
    "$root"/*)
        # Git must not take a copy inside the repository for a part of it.
        exclude=$(git -C "$root" rev-parse --path-format=absolute --git-path info/exclude)
        grep -qxF "/${to#"$root"/}/" "$exclude" 2>/dev/null || echo "/${to#"$root"/}/" >> "$exclude"
        ;;
esac

# Without a team the parts of the app name none, so what you choose for the project counts for them all.
if [ -n "$team" ]; then
    team_change="s/DEVELOPMENT_TEAM = $author_team;/DEVELOPMENT_TEAM = $team;/"
else
    team_change="/DEVELOPMENT_TEAM = $author_team;/d"
fi
edit "$project" -e "$team_change" \
    -e "s/PRODUCT_BUNDLE_IDENTIFIER = \"$author/PRODUCT_BUNDLE_IDENTIFIER = \"$id/" \
    -e "s/INFOPLIST_KEY_CFBundleDisplayName = OpenClient;/INFOPLIST_KEY_CFBundleDisplayName = \"$name\";/" \
    -e "s/PRODUCT_NAME = OpenClient;/PRODUCT_NAME = \"$name\";/" \
    -e "s/path = OpenClient\.app;/path = \"$name.app\";/"

# Run installs the app that you will use every day: the fast one, not the one for finding errors.
for scheme in "$to"/openclient-llm.xcodeproj/xcshareddata/xcschemes/*.xcscheme; do
    edit "$scheme" \
        -e '/<LaunchAction/,/<\/LaunchAction>/s/buildConfiguration = "Debug"/buildConfiguration = "Release"/' \
        -e "s/BuildableName = \"OpenClient\.app\"/BuildableName = \"$name.app\"/"
done

git -C "$to" ls-files '*.entitlements' '*AppGroupStore.swift' '*ShareExtensionStore.swift' | while read -r path; do
    edit "$to/$path" -e "s/group\.$author/group.$id/" -e "s/iCloud\.$author/iCloud.$id/"
    if [ -n "$free" ]; then
        for key in aps-environment com.apple.developer.aps-environment com.apple.developer.icloud-container-identifiers \
            com.apple.developer.icloud-services com.apple.developer.ubiquity-container-identifiers \
            com.apple.developer.ubiquity-kvstore-identifier; do
            drop_key "$to/$path" "$key"
        done
    fi
done

# The author may add a target or a group one day.
if git -C "$to" grep -nE "(group|iCloud)\.$author|PRODUCT_BUNDLE_IDENTIFIER = \"?$author|DEVELOPMENT_TEAM = $author_team;" \
    -- '*.pbxproj' '*.entitlements' '*.swift' '*.plist'; then
    fail "the lines above still have an identifier of the author's. This script needs to learn about them"
fi

# Feedback and tips go to the author's services, and are off without these keys.
[ -f "$to/Secrets.xcconfig" ] ||
    printf '%s =\n' VOTICE_API_KEY VOTICE_API_SECRET VOTICE_APP_ID REVENUECAT_API_KEY > "$to/Secrets.xcconfig"

cat <<MESSAGE
Ready: $to/openclient-llm.xcodeproj
Open it in Xcode, choose openclient-llm and your iPhone, or openclient-llm-macOS and My Mac, and press Run.
MESSAGE
[ -n "$team" ] || echo "Before that, choose your team in Xcode, once: step 3 of the first build in OwnBuild.md."
