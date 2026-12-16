# shellcheck shell=bash
# Source from the repository root. Match AppLanguage.availableCodes by excluding Base.
if [[ ! -s Sources/Quan/Resources/en.lproj/Localizable.strings ]]; then
  echo "Missing English localization for the bundle development region." >&2
  exit 1
fi
quan_languages=()
for lproj in Sources/Quan/Resources/*.lproj; do
  [[ -d "$lproj" ]] || continue
  language=${lproj##*/}
  [[ "$language" == Base.lproj ]] && continue
  quan_languages+=("${language%.lproj}")
done
