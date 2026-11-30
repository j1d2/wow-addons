# shellcheck shell=bash
# Shared by the release scripts (package_addon.sh, store_upload.sh) and addon_checks.sh, so they
# read a release's notes and an addon's icon the same way. Source it; it defines functions only.

#######################################
# Print the image file a .toc names as the addon's icon in the game's AddOn List
# ("## IconTexture: Interface\AddOns\<Name>\Media\Icon"), relative to the addon folder:
# Media/Icon.tga, or .blp. The game leaves out the extension, so .tga then .blp is tried.
# Arguments:
#   Path to the .toc file.
#   The addon's folder name.
# Outputs:
#   Writes the file's path to stdout, or nothing when the .toc has no IconTexture line or names
#   a game texture outside the addon (such as Interface\Icons\...).
# Returns:
#   0 when there is no icon or its file exists; 1 when the named file is missing, leaves the
#   addon folder, or is in another addon's folder (a misspelled name would ship no icon); the
#   path, without an extension if none was given, is still written.
#######################################
toc_icon() {
    local value prefix rel dir
    dir="$(dirname "$1")"
    value="$(sed -n -E 's/\r$//; s/^## IconTexture:[[:space:]]*(.*[^[:space:]])[[:space:]]*$/\1/p' "$1" | head -n 1)"
    [[ -n "$value" ]] || return 0
    value="${value//\\//}"
    prefix="interface/addons/${2,,}/"
    if [[ "${value,,}" != "$prefix"* ]]; then
        [[ "${value,,}" == interface/addons/* ]] || return 0
        printf '%s\n' "$value"
        return 1
    fi
    rel="${value:${#prefix}}"
    if [[ -z "$rel" || "$rel" == /* || "$rel" == *..* ]]; then
        printf '%s\n' "$rel"
        return 1
    fi
    case "${rel,,}" in
        *.tga | *.blp)
            printf '%s\n' "$rel"
            [[ -f "$dir/$rel" ]]
            return
            ;;
    esac
    local ext
    for ext in tga blp; do
        if [[ -f "$dir/$rel.$ext" ]]; then
            printf '%s\n' "$rel.$ext"
            return 0
        fi
    done
    printf '%s\n' "$rel"
    return 1
}

#######################################
# Print one version's section of a changelog: the lines under its "## [X.Y.Z]" heading, up to
# the next "## [" heading, without blank lines at either end.
# Arguments:
#   Path to the CHANGELOG.md.
#   Version, such as 1.2.3.
# Outputs:
#   Writes the section to stdout.
# Returns:
#   0 if the heading exists, 1 if not.
#######################################
changelog_section() {
    awk -v head="## [$2]" '
        index($0, "## [") == 1 {
            if (found) { done = 1; exit }
            found = ($0 == head || index($0, head " ") == 1)
            next
        }
        found { lines[++count] = $0 }
        END {
            if (!found) exit 1
            first = 1
            while (first <= count && lines[first] ~ /^[[:space:]]*$/) first++
            last = count
            while (last >= first && lines[last] ~ /^[[:space:]]*$/) last--
            for (i = first; i <= last; i++) print lines[i]
        }
    ' "$1"
}
